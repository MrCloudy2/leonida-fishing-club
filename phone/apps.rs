// Local two-slot phone display API. No browser, network or app code on the game thread.
// P02: registration, focus, suspend, refresh and acknowledged writes come from the P01 SDK
// (phone/sdk/lib.rs, copied next to this file as phone_sdk.rs by build.sh).
use crate::phone_screen::{self as screen, PhoneApp, PhoneInput};
use fontdue::{Font, FontSettings};
use std::{
    ffi::{CStr, CString},
    io::Read,
    path::{Path, PathBuf},
    sync::OnceLock,
    time::Duration,
};
#[path = "phone_sdk.rs"]
#[allow(dead_code)]
mod sdk;
use sdk::host::{Event, Host};
use sdk::nav::Nav;
use sdk::registry::{self, Legacy, Registry};
use sdk::view::{self, Card, Tab};
use sdk::{Input, Key};

/// Host policy compiled into the DLL. Only these bindings can grant actions in a
/// folder, so no registry line can make another app write Club/action.txt.
const LEGACY: Legacy = Legacy {
    slots: ["Fishing Club|Club|phone.txt", "Catch Log|Club|logbook.txt"],
    ids: ["club", "catch_log"],
    bindings: &[("club", "Club/phone.txt")],
};
const EMPTY_TITLE: &str = "No app";
const EMPTY_VIEW: &str = "No app is registered for this tile";
const WAITING: &str = "Waiting for app data";

fn mods_root() -> PathBuf {
    std::env::var_os("LARP_MODS_DIR")
        .filter(|p| !p.is_empty())
        .map(PathBuf::from)
        .unwrap_or_else(|| crate::home().join("mods"))
}

/// The registry as read once at start, with its log lines.
struct Loaded {
    registry: Registry,
    titles: [CString; 2],
    notes: Vec<String>,
}
fn load(root: &Path) -> Loaded {
    let mut notes = Vec::new();
    let path = root.join("phone-apps.txt");
    let bytes = match std::fs::File::open(&path) {
        Ok(f) => {
            let mut b = Vec::new();
            // One byte over the limit is enough for the SDK to refuse the file.
            match f.take(registry::MAX_BYTES as u64 + 1).read_to_end(&mut b) {
                Ok(_) => Some(b),
                Err(e) => {
                    notes.push(format!("phone-apps.txt unreadable ({:?}), host defaults used", e.kind()));
                    None
                }
            }
        }
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => None,
        Err(e) => {
            notes.push(format!("phone-apps.txt unreadable ({:?}), host defaults used", e.kind()));
            None
        }
    };
    let registry = registry::parse(bytes.as_deref(), &LEGACY);
    let tiles: Vec<String> = (0..registry::SLOTS)
        .map(|i| match registry.tile(i) {
            Some(a) => format!("{} {}{}", i + 1, a.id, if a.actions { " (actions)" } else { "" }),
            None => format!("{} empty", i + 1),
        })
        .collect();
    notes.push(format!(
        "phone apps: format {}{}, tiles {}",
        registry.version,
        if bytes.is_none() { " (no phone-apps.txt)" } else { "" },
        tiles.join(", ")
    ));
    for d in &registry.diagnostics {
        notes.push(format!("phone-apps.txt line {}: {:?}", d.line, d.problem));
    }
    let titles = std::array::from_fn(|i| {
        CString::new(registry.tile(i).map_or(EMPTY_TITLE, |a| a.title.as_str())).unwrap_or_default()
    });
    Loaded { registry, titles, notes }
}
fn loaded() -> &'static Loaded {
    static DATA: OnceLock<Loaded> = OnceLock::new();
    DATA.get_or_init(|| load(&mods_root()))
}
pub fn title(i: usize) -> &'static CStr {
    &loaded().titles[i]
}
pub fn icon(i: usize) -> Box<[u8]> {
    let pixels = if i == 0 {
        include_bytes!("../../club.rgba")
    } else {
        include_bytes!("../../log.rgba")
    };
    pixels.to_vec().into_boxed_slice()
}
const SORT: [&str; 4] = [
    "Alphabetical",
    "Latest caught",
    "Biggest caught",
    "Most caught",
];
fn sorted(tab: &Tab, sort: usize) -> Vec<usize> {
    let mut ix: Vec<_> = (0..tab.entries.len()).collect();
    ix.sort_by_key(|&i| {
        let mut words = tab.entries[i].0.split('|');
        let name = words.next().unwrap_or("");
        let value = if sort == 0 {
            0
        } else {
            words
                .nth(sort - 1)
                .and_then(|s| s.parse::<u64>().ok())
                .unwrap_or(0)
        };
        (name == "~", std::cmp::Reverse(value), name)
    });
    ix
}
/// The view as displayed: every list in the current sort order with locked rows last,
/// as at 0.3. Focus keys then follow what the player sees.
fn display(body: &str, sort: usize) -> Vec<Tab<'_>> {
    let mut tabs = view::parse(body);
    for t in &mut tabs {
        let order = sorted(t, sort);
        // A list that pairs one button with each entry (the trial Catalogue) keeps that pairing:
        // the buttons follow the entries into display order.
        if !t.buttons.is_empty() && t.buttons.len() == t.entries.len() {
            let buttons = std::mem::take(&mut t.buttons);
            t.buttons = order.iter().map(|&i| buttons[i]).collect();
        }
        let mut entries: Vec<_> = std::mem::take(&mut t.entries).into_iter().map(Some).collect();
        t.entries = order.iter().filter_map(|&i| entries[i].take()).collect();
    }
    tabs
}

/// Phone input reduced to what the host uses. Built from PhoneInput in start().
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Raw {
    Key(u16, bool),
    Click(bool),
    Back,
    Search,
    Step(i32),
}
#[derive(Debug, PartialEq, Eq)]
enum Step {
    /// No app open.
    Idle,
    /// Draw the open tile if its state changed.
    Draw,
    /// B at the top level: give the phone back.
    Close,
}
/// Pseudo key code for the pad's A button, outside the Windows virtual-key range.
const PAD_A: u16 = 0x100;

/// Host state for both tiles. All file I/O for the apps happens here, off the game thread.
struct Runtime {
    scripts: PathBuf,
    host: Host,
    titles: [String; 2],
    bodies: [String; 2],
    sorts: [usize; 2],
    open: Option<usize>,
    /// Accept and Alt keys held down, so an auto-repeat is never a fresh press.
    held: Vec<u16>,
    /// Lines for club-phone.log.
    notes: Vec<String>,
}
impl Runtime {
    fn new(root: &Path, registry: Registry) -> Self {
        let titles = std::array::from_fn(|i| registry.tile(i).map_or(EMPTY_TITLE, |a| a.title.as_str()).to_string());
        if let Some(a) = registry.tile(0) {
            cards::portraits(root.join("scripts").join(&a.dir).join("portraits"));
        }
        Runtime {
            scripts: root.join("scripts"),
            host: Host::new(registry),
            titles,
            bodies: Default::default(),
            sorts: [0; 2],
            open: None,
            held: Vec::new(),
            notes: Vec::new(),
        }
    }
    fn tiled(&self, i: usize) -> bool {
        self.host.registry.tile(i).is_some()
    }
    /// Read a tile's view, at most 16 KiB of UTF-8, as at 0.3.
    fn read(&self, i: usize) -> String {
        let Some(app) = self.host.registry.tile(i) else { return EMPTY_VIEW.into() };
        // UI01: Club/theme.txt (the first tile's folder) holds "Leonida" or "Classic"; missing or
        // unreadable means Classic. Every tile shares the card renderer, so each read applies it.
        if let Some(club) = self.host.registry.tile(0) {
            let theme = std::fs::read_to_string(self.scripts.join(&club.dir).join("theme.txt")).unwrap_or_default();
            cards::set_theme(&theme);
        }
        let mut body = String::new();
        match std::fs::File::open(self.scripts.join(&app.dir).join(&app.view))
            .and_then(|f| f.take(view::MAX_BYTES as u64).read_to_string(&mut body))
        {
            Ok(_) => body,
            Err(_) => WAITING.into(),
        }
    }
    fn map(&mut self, raw: Raw) -> Option<Input> {
        let (key, code) = match raw {
            Raw::Key(vk, false) => {
                self.held.retain(|&h| h != vk);
                return None;
            }
            Raw::Click(false) => {
                self.held.retain(|&h| h != PAD_A);
                return None;
            }
            Raw::Click(true) => (Key::Accept, Some(PAD_A)),
            Raw::Back => (Key::Back, None),
            Raw::Search => (Key::Alt, None),
            Raw::Step(d) => (if d > 0 { Key::Down } else { Key::Up }, None),
            Raw::Key(vk, true) => (
                match vk {
                    37 => Key::Left,
                    38 => Key::Up,
                    39 => Key::Right,
                    40 => Key::Down,
                    13 => Key::Accept,
                    27 => Key::Back,
                    88 => Key::Alt,
                    _ => return None,
                },
                matches!(vk, 13 | 88).then_some(vk),
            ),
        };
        let repeat = code.is_some_and(|c| {
            let held = self.held.contains(&c);
            if !held {
                self.held.push(c)
            }
            held
        });
        Some(Input { key, repeat })
    }
    /// One poll. `app` is the tile the phone shows. `reread` asks for a fresh view read.
    fn step(&mut self, app: Option<usize>, inputs: &[Raw], reread: bool) -> Step {
        if app != self.open {
            // App switch or phone put away: stop capturing. A confirmation never survives.
            if self.open.take().is_some() {
                self.host.suspend();
            }
            let Some(i) = app else { return Step::Idle };
            self.held.clear();
            let body = self.read(i);
            if self.tiled(i) {
                let sort = self.sorts[i];
                let old = std::mem::take(&mut self.bodies[i]);
                if !old.is_empty() && old != body {
                    self.host.refresh_tabs(i, &display(&body, sort), &display(&old, sort));
                }
                self.host.open_tabs(i, &display(&body, sort), false, None);
            }
            self.bodies[i] = body;
            self.open = Some(i);
            // The press that opened the tile is not an app input, but its key state counts.
            for &raw in inputs {
                self.map(raw);
            }
            return Step::Draw;
        }
        let Some(i) = app else { return Step::Idle };
        if reread {
            let body = self.read(i);
            if body != self.bodies[i] {
                if self.tiled(i) {
                    let sort = self.sorts[i];
                    self.host.refresh_tabs(i, &display(&body, sort), &display(&self.bodies[i], sort));
                }
                self.bodies[i] = body;
            }
        }
        for &raw in inputs {
            let Some(input) = self.map(raw) else { continue };
            if !self.tiled(i) {
                if input.key == Key::Back {
                    self.open = None;
                    return Step::Close;
                }
                continue;
            }
            let sort = self.sorts[i];
            let tabs = display(&self.bodies[i], sort);
            if input.key == Key::Alt {
                // X cycles the Species sort outside a detail, as at 0.3.
                let nav = self.host.nav_mut(i);
                let tab = &tabs[nav.tab.min(tabs.len() - 1)];
                if !input.repeat && tab.name == "Species" && tab.cards.is_empty() && !nav.detail {
                    self.sorts[i] = (sort + 1) % SORT.len();
                    nav.item = 0;
                    continue;
                }
            }
            let id = self.host.registry.tile(i).map(|a| a.id.clone()).unwrap_or_default();
            match self.host.input_tabs(i, &tabs, input) {
                Event::Closed => {
                    self.open = None;
                    return Step::Close;
                }
                Event::Write { path, data } => {
                    let result = write_action(&self.scripts, &path, &data);
                    self.host.written(i, result.is_ok());
                    self.notes.push(match result {
                        Ok(()) => format!("{id}: request written to {path}"),
                        Err(e) => format!("{id}: request to {path} failed ({:?})", e.kind()),
                    });
                }
                Event::Refused(r) => self.notes.push(format!("{id}: request refused ({r:?})")),
                Event::Handled | Event::PassThrough => (),
            }
        }
        Step::Draw
    }
    /// What render() needs for the open tile.
    fn screen(&self, i: usize) -> (Vec<Tab<'_>>, Nav, usize, String) {
        if !self.tiled(i) {
            return (view::parse(&self.bodies[i]), Nav::default(), 0, String::new());
        }
        let tabs = display(&self.bodies[i], self.sorts[i]);
        (tabs, self.host.nav(i).clone(), self.sorts[i], self.host.message(i).to_string())
    }
}
/// Write a request the SDK approved. The path is `<dir>/action.txt` under mods/scripts;
/// check its shape again so no other file can be reached from here.
fn write_action(scripts: &Path, path: &str, data: &str) -> std::io::Result<()> {
    match path.split_once('/') {
        Some((dir, "action.txt")) if registry::valid_name(dir) && view::valid_action(data) => {
            std::fs::write(scripts.join(dir).join("action.txt"), data)
        }
        _ => Err(std::io::ErrorKind::InvalidInput.into()),
    }
}
// Card views (format 3): compact header, colour-coded cards that open into their own page,
// actions inside the page. Software drawing into the 432 x 768 BGRA frame.
mod cards {
    use super::{Card, Nav, Tab};
    use std::sync::atomic::{AtomicBool, Ordering};
    use fontdue::Font;

    pub const W: usize = 432;
    pub const H: usize = 768;
    pub const TOP: i32 = 108;
    pub const BOTTOM: i32 = 726;
    // UI01 themes. Classic is the LOOP2 palette unchanged; Leonida is the sunset look. The host
    // sets the theme from Club/theme.txt each time it reads the view (Runtime::read).
    static LEONIDA: AtomicBool = AtomicBool::new(false);
    pub fn set_theme(name: &str) {
        LEONIDA.store(name.split_whitespace().next() == Some("Leonida"), Ordering::Relaxed);
    }
    pub fn leonida() -> bool {
        LEONIDA.load(Ordering::Relaxed)
    }
    fn pick(classic: [u8; 3], leonida: [u8; 3]) -> [u8; 3] {
        if self::leonida() { leonida } else { classic }
    }
    #[allow(non_snake_case)]
    fn BG() -> [u8; 3] { pick([10, 24, 32], [13, 15, 30]) }
    #[allow(non_snake_case)]
    fn PAPER() -> [u8; 3] { pick([248, 249, 245], [244, 241, 234]) }
    #[allow(non_snake_case)]
    fn DIM() -> [u8; 3] { pick([161, 192, 198], [169, 167, 190]) }
    #[allow(non_snake_case)]
    fn FAINT() -> [u8; 3] { pick([102, 122, 130], [112, 110, 138]) }
    #[allow(non_snake_case)]
    fn MINT() -> [u8; 3] { pick([107, 235, 203], [54, 226, 196]) }
    #[allow(non_snake_case)]
    fn AMBER() -> [u8; 3] { pick([255, 196, 123], [255, 181, 71]) }
    /// Leonida only: the sunset stripe and the cash colour.
    const SUNSET: [[u8; 3]; 3] = [[255, 62, 138], [255, 138, 76], [255, 198, 92]];
    const CASH: [u8; 3] = [111, 227, 138];
    /// Leonida headings: horizontal squeeze and slant (pixels per pixel of height).
    const NARROW: f32 = 0.84;
    const SLANT: f32 = 0.2;
    /// Leonida card surface and its raised (focused) shade.
    const CARD: [u8; 3] = [21, 24, 41];
    const CARD_ON: [u8; 3] = [30, 34, 60];
    /// Longest text drawn on one line; longer text is cut, wide text shrinks to fit.
    pub const MAX_CHARS: usize = 56;

    pub fn accent(style: &str) -> [u8; 3] {
        if leonida() {
            return match style {
                "club" => [54, 226, 196],
                "market" => [255, 92, 147],
                "danger" => [255, 138, 76],
                "gold" => [255, 198, 92],
                "warn" => [255, 158, 92],
                "lock" => [98, 100, 124],
                "t1" => [201, 209, 224],
                "t2" => [123, 224, 143],
                "t3" => [125, 184, 255],
                "t4" => [197, 155, 255],
                "t5" => [255, 198, 92],
                "pass1" => [54, 226, 196],
                "pass2" => [125, 184, 255],
                "pass3" => [255, 181, 71],
                _ => [125, 184, 255],
            };
        }
        match style {
            "club" => [107, 235, 203],
            "market" => [240, 82, 112],
            "danger" => [255, 128, 40],
            "gold" => [255, 196, 123],
            "warn" => [255, 158, 92],
            "lock" => [96, 112, 120],
            "t1" => [176, 192, 196],
            "t2" => [112, 226, 142],
            "t3" => [92, 172, 255],
            "t4" => [192, 132, 255],
            "t5" => [255, 202, 92],
            "pass1" => [118, 206, 190],
            "pass2" => [84, 168, 255],
            "pass3" => [255, 190, 100],
            _ => [132, 184, 214],
        }
    }
    fn mix(a: [u8; 3], b: [u8; 3], t: f32) -> [u8; 3] {
        std::array::from_fn(|i| (a[i] as f32 + (b[i] as f32 - a[i] as f32) * t).round() as u8)
    }
    fn tint(style: &str, t: f32) -> [u8; 3] {
        mix(BG(), accent(style), t)
    }

    pub struct Canvas<'f> {
        pub buf: Vec<u8>,
        font: &'f Font,
        clip: (i32, i32),
    }
    impl<'f> Canvas<'f> {
        pub fn new(font: &'f Font) -> Self {
            let mut buf = Vec::with_capacity(W * H * 4);
            for _ in 0..W * H {
                buf.extend_from_slice(&[BG()[2], BG()[1], BG()[0], 255]);
            }
            Canvas { buf, font, clip: (0, H as i32) }
        }
        fn put(&mut self, x: i32, y: i32, c: [u8; 3], a: f32) {
            if x < 0 || x >= W as i32 || y < self.clip.0 || y >= self.clip.1 || a <= 0.0 {
                return;
            }
            let p = 4 * (y as usize * W + x as usize);
            for k in 0..3 {
                let old = self.buf[p + k] as f32;
                self.buf[p + k] = (old + (c[2 - k] as f32 - old) * a.min(1.0)).round() as u8;
            }
        }
        pub fn rect(&mut self, x: i32, y: i32, w: i32, h: i32, c: [u8; 3], a: f32) {
            for j in y..y + h {
                for i in x..x + w {
                    self.put(i, j, c, a)
                }
            }
        }
        /// Rectangle with corners cut to radius r (anti-aliased).
        pub fn round(&mut self, x: i32, y: i32, w: i32, h: i32, r: i32, c: [u8; 3], a: f32) {
            let rf = r as f32;
            for j in y..y + h {
                for i in x..x + w {
                    let dx = if i < x + r { (x + r - i) as f32 - 0.5 } else if i >= x + w - r { (i - (x + w - r)) as f32 + 0.5 } else { 0.0 };
                    let dy = if j < y + r { (y + r - j) as f32 - 0.5 } else if j >= y + h - r { (j - (y + h - r)) as f32 + 0.5 } else { 0.0 };
                    let cover = if dx > 0.0 && dy > 0.0 { (rf - (dx * dx + dy * dy).sqrt() + 0.5).clamp(0.0, 1.0) } else { 1.0 };
                    self.put(i, j, c, a * cover)
                }
            }
        }
        pub fn outline(&mut self, x: i32, y: i32, w: i32, h: i32, r: i32, t: i32, c: [u8; 3]) {
            // Ring = outer rounded rect minus inner one, drawn pixel by pixel.
            for j in y..y + h {
                for i in x..x + w {
                    let inside = |x0: i32, y0: i32, w0: i32, h0: i32, r0: i32| {
                        let r0 = r0.min((w0 - 1) / 2).min((h0 - 1) / 2).max(0);
                        let cx = i.clamp(x0 + r0, (x0 + w0 - r0 - 1).max(x0 + r0));
                        let cy = j.clamp(y0 + r0, (y0 + h0 - r0 - 1).max(y0 + r0));
                        let d = (((i - cx).pow(2) + (j - cy).pow(2)) as f32).sqrt();
                        i >= x0 && i < x0 + w0 && j >= y0 && j < y0 + h0 && d <= r0 as f32
                    };
                    if inside(x, y, w, h, r) && !inside(x + t, y + t, w - 2 * t, h - 2 * t, (r - t).max(0)) {
                        self.put(i, j, c, 1.0)
                    }
                }
            }
        }
        pub fn disc(&mut self, cx: f32, cy: f32, r: f32, c: [u8; 3], a: f32) {
            for j in (cy - r - 1.0) as i32..=(cy + r + 1.0) as i32 {
                for i in (cx - r - 1.0) as i32..=(cx + r + 1.0) as i32 {
                    let d = ((i as f32 + 0.5 - cx).powi(2) + (j as f32 + 0.5 - cy).powi(2)).sqrt();
                    self.put(i, j, c, a * (r - d + 0.5).clamp(0.0, 1.0))
                }
            }
        }
        /// Filled triangle, 2x supersampled edges.
        pub fn tri(&mut self, p: [(f32, f32); 3], c: [u8; 3], a: f32) {
            let (x0, x1) = (p.iter().map(|q| q.0).fold(f32::MAX, f32::min), p.iter().map(|q| q.0).fold(f32::MIN, f32::max));
            let (y0, y1) = (p.iter().map(|q| q.1).fold(f32::MAX, f32::min), p.iter().map(|q| q.1).fold(f32::MIN, f32::max));
            let edge = |a: (f32, f32), b: (f32, f32), x: f32, y: f32| (b.0 - a.0) * (y - a.1) - (b.1 - a.1) * (x - a.0);
            let area = edge(p[0], p[1], p[2].0, p[2].1);
            for j in y0.floor() as i32..=y1.ceil() as i32 {
                for i in x0.floor() as i32..=x1.ceil() as i32 {
                    let mut hit = 0;
                    for (sx, sy) in [(0.25, 0.25), (0.75, 0.25), (0.25, 0.75), (0.75, 0.75)] {
                        let (x, y) = (i as f32 + sx, j as f32 + sy);
                        let w0 = edge(p[1], p[2], x, y) * area.signum();
                        let w1 = edge(p[2], p[0], x, y) * area.signum();
                        let w2 = edge(p[0], p[1], x, y) * area.signum();
                        if w0 >= 0.0 && w1 >= 0.0 && w2 >= 0.0 {
                            hit += 1
                        }
                    }
                    self.put(i, j, c, a * hit as f32 / 4.0)
                }
            }
        }
        pub fn width(&self, s: &str, size: f32) -> f32 {
            s.chars().map(|c| self.font.metrics(c, size).advance_width).sum()
        }
        /// Draw one line of text with its baseline at y. Returns the width drawn.
        pub fn text(&mut self, s: &str, x: i32, y: i32, size: f32, limit: f32, c: [u8; 3]) -> f32 {
            let text: String = s.chars().filter(|c| !c.is_control()).take(MAX_CHARS).collect();
            let mut size = size;
            let w = self.width(&text, size);
            if w > limit {
                size *= limit / w
            }
            let mut pen = x as f32;
            for ch in text.chars() {
                let (m, b) = self.font.rasterize(ch, size);
                for (p, a) in b.iter().enumerate() {
                    let xx = pen as i32 + m.xmin + (p % m.width.max(1)) as i32;
                    let yy = y - m.ymin - m.height as i32 + (p / m.width.max(1)) as i32;
                    self.put(xx, yy, c, *a as f32 / 255.0)
                }
                pen += m.advance_width;
            }
            pen - x as f32
        }
        pub fn text_right(&mut self, s: &str, right: i32, y: i32, size: f32, limit: f32, c: [u8; 3]) -> f32 {
            let text: String = s.chars().take(MAX_CHARS).collect();
            let w = self.width(&text, size).min(limit);
            self.text(&text, right - w.ceil() as i32, y, size, limit, c)
        }
        /// Leonida headings: uppercase, narrowed and slanted, like the canvas's condensed heavy
        /// italic, drawn from the one phone font. Classic draws plain text.
        pub fn display(&mut self, s: &str, x: i32, y: i32, size: f32, limit: f32, c: [u8; 3]) -> f32 {
            if !leonida() {
                return self.text(s, x, y, size, limit, c);
            }
            let text: String = s.chars().filter(|c| !c.is_control()).take(MAX_CHARS).flat_map(|c| c.to_uppercase()).collect();
            let mut size = size;
            let w = self.display_width(&text, size);
            if w > limit {
                size *= limit / w
            }
            let mut pen = x as f32;
            for ch in text.chars() {
                let (m, b) = self.font.rasterize(ch, size);
                let mw = m.width.max(1);
                for (p, a) in b.iter().enumerate() {
                    if *a == 0 {
                        continue;
                    }
                    let yy = y - m.ymin - m.height as i32 + (p / mw) as i32;
                    let xx = pen + (m.xmin as f32 + (p % mw) as f32) * NARROW + (y - yy) as f32 * SLANT;
                    let (xi, fr) = (xx.floor(), xx - xx.floor());
                    let al = *a as f32 / 255.0;
                    self.put(xi as i32, yy, c, al * (1.0 - fr));
                    self.put(xi as i32 + 1, yy, c, al * fr);
                }
                pen += m.advance_width * NARROW;
            }
            pen - x as f32
        }
        pub fn display_width(&self, s: &str, size: f32) -> f32 {
            if !leonida() {
                return self.width(s, size);
            }
            s.chars().flat_map(|c| c.to_uppercase()).map(|c| self.font.metrics(c, size).advance_width * NARROW).sum::<f32>()
                + size * SLANT * 0.7
        }
        pub fn display_right(&mut self, s: &str, right: i32, y: i32, size: f32, limit: f32, c: [u8; 3]) -> f32 {
            let w = self.display_width(s, size).min(limit);
            self.display(s, right - w.ceil() as i32, y, size, limit, c)
        }
        fn lock(&mut self, x: i32, y: i32, c: [u8; 3]) {
            // Padlock 14 x 17 with its top-left at (x, y).
            self.outline(x + 2, y, 10, 11, 5, 2, c);
            self.round(x, y + 7, 14, 10, 2, c, 1.0);
            self.rect(x + 6, y + 10, 2, 4, BG(), 0.8);
        }
    }

    /// A two-column row `label|value`, or plain text.
    fn split(s: &str) -> (&str, Option<&str>) {
        match s.split_once('|') {
            Some((a, b)) => (a, Some(b)),
            None => (s, None),
        }
    }
    fn bar_values(s: &str) -> Option<(f32, f32)> {
        let mut w = s.strip_prefix("%bar ")?.split_whitespace();
        let a: f32 = w.next()?.parse().ok()?;
        let b: f32 = w.next()?.parse().ok()?;
        Some((a, b.max(1.0)))
    }
    fn bar(cv: &mut Canvas, x: i32, y: i32, w: i32, h: i32, v: f32, c: [u8; 3]) {
        cv.round(x, y, w, h, h / 2, [34, 52, 60], 1.0);
        let fill = ((w as f32) * v.clamp(0.0, 1.0)).round() as i32;
        if fill > 0 {
            cv.round(x, y, fill.max(h), h, h / 2, c, 1.0);
        }
    }

    /// Height of a card in the list.
    pub fn card_height(c: &Card) -> i32 {
        if c.style.starts_with("pass") {
            return 118;
        }
        let faces: i32 = c.face.iter().map(|f| if f.starts_with("%bar") { 18 } else { 24 }).sum();
        44 + faces + if c.face.is_empty() { 0 } else { 6 }
    }

    fn face_line(cv: &mut Canvas, f: &str, x: i32, y: i32, w: i32, col: [u8; 3], acc: [u8; 3]) -> i32 {
        if let Some((a, b)) = bar_values(f) {
            bar(cv, x, y + 3, w, 8, a / b, acc);
            return 18;
        }
        let (l, r) = split(f);
        match r {
            Some(r) => {
                let rw = cv.width(r, 15.).min(w as f32 * 0.6);
                cv.text(l, x, y + 17, 15., w as f32 - rw - 12., col);
                cv.text_right(r, x + w, y + 17, 15., w as f32 * 0.6, PAPER());
            }
            None => {
                cv.text(l, x, y + 17, 15., w as f32, col);
            }
        }
        24
    }

    fn pass_card(cv: &mut Canvas, c: &Card, x: i32, y: i32, w: i32, h: i32, focus: bool) {
        let acc = accent(c.style);
        for j in 0..h {
            for i in 0..w {
                let t = 0.42 - 0.26 * (i as f32 / w as f32) - 0.06 * (j as f32 / h as f32);
                let stripe = if (i + j) % 18 < 2 { 0.05 } else { 0.0 };
                let col = mix(mix(BG(), acc, t), PAPER(), stripe);
                cv.put(x + i, y + j, col, 1.0);
            }
        }
        // Cut the corners back to the page colour.
        for (cx, cy) in [(x, y), (x + w - 12, y), (x, y + h - 12), (x + w - 12, y + h - 12)] {
            for j in 0..12 {
                for i in 0..12 {
                    let dx = if cx == x { 12 - i } else { i + 1 } as f32 - 0.5;
                    let dy = if cy == y { 12 - j } else { j + 1 } as f32 - 0.5;
                    let d = (dx * dx + dy * dy).sqrt();
                    if d > 12.0 {
                        cv.put(cx + i, cy + j, BG(), (d - 12.0).clamp(0.0, 1.0));
                    }
                }
            }
        }
        // Chip.
        cv.round(x + w - 62, y + 16, 40, 30, 6, mix(AMBER(), PAPER(), 0.25), 1.0);
        for k in 0..3 {
            cv.rect(x + w - 62, y + 24 + k * 7, 40, 1, mix(AMBER(), BG(), 0.5), 1.0);
        }
        cv.rect(x + w - 43, y + 16, 1, 30, mix(AMBER(), BG(), 0.5), 1.0);
        cv.text("LEONIDA FISHING CLUB", x + 18, y + 26, 11., 220., mix(PAPER(), acc, 0.4));
        cv.display(c.title, x + 18, y + 54, 25., (w - 100) as f32, PAPER());
        let mut fy = y + 64;
        for f in c.face.iter().take(2) {
            fy += face_line(cv, f, x + 18, fy, w - 36, mix(PAPER(), BG(), 0.15), acc);
        }
        if !c.badge.is_empty() {
            let bw = cv.width(c.badge, 14.).ceil() as i32 + 20;
            cv.round(x + w - bw - 14, y + h - 32, bw, 22, 11, BG(), 0.55);
            cv.text(c.badge, x + w - bw - 4, y + h - 16, 14., 160., PAPER());
        }
        if focus {
            cv.outline(x - 3, y - 3, w + 6, h + 6, 14, 3, PAPER());
        }
    }

    fn list(cv: &mut Canvas, t: &Tab, nav: &Nav) {
        let (x, w, gap) = (14, 404, 10);
        let heights: Vec<i32> = t.cards.iter().map(card_height).collect();
        let tops: Vec<i32> = heights.iter().scan(TOP + 4, |y, h| {
            let top = *y;
            *y += h + gap;
            Some(top)
        }).collect();
        let focus = nav.item.min(t.cards.len() - 1);
        let total = tops.last().unwrap() + heights.last().unwrap() - TOP;
        let room = BOTTOM - TOP - 8;
        let mut offset = (tops[focus] + heights[focus] - TOP - room + 4).max(0);
        // Keep the card above the focus partly in view so the list reads as a list.
        offset = offset.min((tops[focus] - TOP - 4).max(0));
        cv.clip = (TOP, BOTTOM);
        for (n, c) in t.cards.iter().enumerate() {
            let y = tops[n] - offset;
            let h = heights[n];
            if y > BOTTOM || y + h < TOP {
                continue;
            }
            let on = n == focus;
            if c.style.starts_with("pass") {
                pass_card(cv, c, x + 4, y, w - 8, h, on);
                continue;
            }
            let acc = accent(c.style);
            let locked = c.locked();
            if leonida() {
                // Canvas cards: rounder, no side bar. Next step and orders glow teal, the black
                // market pink; the focused card lifts and takes a bright outline.
                let loud = matches!(c.style, "club" | "market" | "danger");
                let base = if loud { mix(CARD, acc, if on { 0.22 } else { 0.13 }) } else if on { CARD_ON } else { CARD };
                cv.round(x, y, w, h, 16, base, 1.0);
                if loud && !on {
                    cv.outline(x, y, w, h, 16, 2, mix(CARD, acc, 0.6));
                }
            } else {
                cv.round(x, y, w, h, 10, tint(c.style, if on { 0.34 } else { 0.16 }), 1.0);
                cv.round(x, y, 6, h, 3, acc, if on { 1.0 } else { 0.85 });
            }
            if c.style == "danger" {
                // Endangered: hazard stripes along the card's edge.
                for j in 0..h {
                    for i in 0..10 {
                        if (i + j) % 10 < 4 {
                            cv.put(x + 6 + i, y + j, [20, 16, 12], 0.9);
                        } else {
                            cv.put(x + 6 + i, y + j, acc, 0.9);
                        }
                    }
                }
            }
            if on {
                if leonida() {
                    cv.outline(x, y, w, h, 16, 2, PAPER());
                } else {
                    cv.outline(x, y, w, h, 10, 2, acc);
                }
            }
            let mut tx = x + 20;
            if locked {
                cv.lock(tx, y + 13, FAINT());
                tx += 22;
            }
            if leonida() {
                let bw = if c.badge.is_empty() { 0.0 } else { cv.display_width(c.badge, 20.).min(150.) + 16. };
                cv.display(c.title, tx, y + 31, 23., (x + w - tx) as f32 - bw - 12., if locked { DIM() } else { PAPER() });
                if !c.badge.is_empty() {
                    let money = c.badge.starts_with('$') || c.badge.starts_with("+$");
                    let bc = if locked { FAINT() } else if money && !matches!(c.style, "market" | "danger") { CASH } else { acc };
                    cv.display_right(c.badge, x + w - 16, y + 31, 20., 150., bc);
                }
            } else {
                let bw = if c.badge.is_empty() { 0.0 } else { cv.width(c.badge, 18.).min(150.) + 16. };
                cv.text(c.title, tx, y + 30, 20., (x + w - tx) as f32 - bw - 12., if locked { DIM() } else { PAPER() });
                if !c.badge.is_empty() {
                    cv.text_right(c.badge, x + w - 14, y + 30, 18., 150., if locked { FAINT() } else { acc });
                }
            }
            let mut fy = y + 42;
            for f in &c.face {
                fy += face_line(cv, f, x + 20, fy, w - 34, if locked { FAINT() } else { DIM() }, acc);
            }
        }
        if total > room {
            let track = BOTTOM - TOP - 12;
            let len = (track * room / total).max(24);
            let pos = (track - len) * offset / (total - room).max(1);
            cv.round(424, TOP + 6, 4, track, 2, [30, 46, 54], 1.0);
            cv.round(424, TOP + 6 + pos, 4, len, 2, DIM(), 1.0);
        }
        cv.clip = (0, H as i32);
    }

    /// Decode `symbol[count]...` run-length text into cells.
    pub fn rle(s: &str, n: usize) -> Vec<u8> {
        let mut out = Vec::with_capacity(n);
        let b = s.as_bytes();
        let mut i = 0;
        while i < b.len() && out.len() < n {
            let sym = b[i];
            i += 1;
            let mut k = 0usize;
            while i < b.len() && b[i].is_ascii_digit() {
                k = k * 10 + (b[i] - b'0') as usize;
                i += 1;
            }
            for _ in 0..k.max(1) {
                out.push(sym)
            }
        }
        out.resize(n, b'.');
        out
    }
    fn map_spec(s: &str) -> Option<(usize, usize, &str)> {
        let mut w = s.splitn(3, ' ');
        let cw: usize = w.next()?.parse().ok()?;
        let ch: usize = w.next()?.parse().ok()?;
        (cw > 0 && ch > 0 && cw * ch <= 20000).then_some((cw, ch, w.next().unwrap_or("")))
    }
    /// Map figure size for the space available: the whole box at the grid's aspect, no whole-cell
    /// rounding (the map is drawn smooth, not as blocks).
    fn map_size(spec: &str, maxw: i32, maxh: i32) -> (i32, i32, f32) {
        let Some((cw, ch, _)) = map_spec(spec) else { return (0, 0, 0.0) };
        let scale = (maxw as f32 / cw as f32).min(maxh as f32 / ch as f32).max(1.0);
        ((scale * cw as f32).floor() as i32, (scale * ch as f32).floor() as i32, scale)
    }
    fn smooth(e0: f32, e1: f32, v: f32) -> f32 {
        let t = ((v - e0) / (e1 - e0)).clamp(0.0, 1.0);
        t * t * (3.0 - 2.0 * t)
    }
    const LAND: [u8; 3] = [20, 34, 40];
    const WATER: [u8; 3] = [32, 78, 98];
    /// The map, upscaled with bilinear masks so coasts and ranges read as shapes. `spots` are
    /// display cells drawn as rings; `sel` is the picked one. Returns the size drawn.
    fn map(cv: &mut Canvas, spec: &str, base: Option<&str>, x: i32, y: i32, maxw: i32, maxh: i32, acc: [u8; 3],
           spots: &[usize], sel: Option<usize>) -> (i32, i32) {
        let Some((cw, ch, data)) = map_spec(spec) else { return (0, 0) };
        let (w, h, scale) = map_size(spec, maxw, maxh);
        let n = cw * ch;
        let over = rle(data, n);
        let under = base.and_then(map_spec).filter(|b| b.0 == cw && b.1 == ch).map(|b| rle(b.2, n));
        let water: Vec<f32> = (0..n)
            .map(|i| if under.as_ref().is_some_and(|u| u[i] == b'w') || over[i] != b'.' { 1.0 } else { 0.0 })
            .collect();
        let fish: Vec<f32> = (0..n).map(|i| if matches!(over[i], b'f' | b'h') { 1.0 } else { 0.0 }).collect();
        let sample = |g: &[f32], u: f32, v: f32| {
            let (u, v) = (u.clamp(0.0, cw as f32 - 1.0), v.clamp(0.0, ch as f32 - 1.0));
            let (q0, r0) = (u.floor() as usize, v.floor() as usize);
            let (q1, r1) = ((q0 + 1).min(cw - 1), (r0 + 1).min(ch - 1));
            let (fu, fv) = (u - q0 as f32, v - r0 as f32);
            let top = g[r0 * cw + q0] * (1.0 - fu) + g[r0 * cw + q1] * fu;
            let bot = g[r1 * cw + q0] * (1.0 - fu) + g[r1 * cw + q1] * fu;
            top * (1.0 - fv) + bot * fv
        };
        cv.round(x - 4, y - 4, w + 8, h + 8, 6, [8, 18, 24], 1.0);
        let spawn = spawn_tint(acc);
        for j in 0..h {
            for i in 0..w {
                let (u, v) = ((i as f32 + 0.5) / scale - 0.5, (j as f32 + 0.5) / scale - 0.5);
                let aw = smooth(0.3, 0.6, sample(&water, u, v));
                let af = smooth(0.3, 0.6, sample(&fish, u, v));
                let col = mix(mix(LAND, WATER, aw), spawn, af);
                cv.put(x + i, y + j, col, 1.0);
            }
        }
        let at = |i: usize| (x as f32 + ((i % cw) as f32 + 0.5) * scale, y as f32 + ((i / cw) as f32 + 0.5) * scale);
        let r = (scale * 1.1).clamp(4.0, 8.0);
        // Spots to pick (full-screen map), then hotspots, the marker you follow and you on top.
        for (k, &cell) in spots.iter().enumerate() {
            if cell >= n {
                continue;
            }
            let (cx, cy) = at(cell);
            let on = sel == Some(k);
            if on {
                cv.disc(cx, cy, r + 9.0, PAPER(), 0.25);
            }
            cv.disc(cx, cy, r + 4.0, if on { PAPER() } else { mix(PAPER(), BG(), 0.35) }, 1.0);
            cv.disc(cx, cy, r + 2.0, BG(), 1.0);
        }
        let mut pins: Vec<(u8, usize)> = (0..n).filter(|&i| matches!(over[i], b'h' | b'p' | b't')).map(|i| (over[i], i)).collect();
        pins.sort_by_key(|p| match p.0 { b'h' => 0, b't' => 1, _ => 2 });
        for (k, i) in pins {
            let (cx, cy) = at(i);
            cv.disc(cx, cy, r + 1.5, BG(), 1.0);
            cv.disc(cx, cy, r, pin_colour(k), 1.0);
            if k == b'p' {
                cv.disc(cx, cy, r * 0.45, BG(), 1.0);
            }
        }
        (w, h)
    }

    fn pin_colour(k: u8) -> [u8; 3] {
        match k {
            b'p' => PAPER(),
            b'h' => AMBER(),
            _ => [255, 110, 160],
        }
    }
    /// Map key in a two-column grid, `cols` wide.
    /// Spawn sections take the card colour, softened so loud styles (endangered orange) stay readable.
    fn spawn_tint(acc: [u8; 3]) -> [u8; 3] {
        mix(WATER, mix(acc, DIM(), 0.35), 0.7)
    }
    fn legend(cv: &mut Canvas, x: i32, y: i32, col: i32, acc: [u8; 3]) {
        let items = [(PAPER(), "You"), (pin_colour(b't'), "Marker"), (AMBER(), "Hotspot"), (spawn_tint(acc), "Spawns")];
        for (n, (c, label)) in items.iter().enumerate() {
            let (xx, yy) = (x + (n as i32 % 2) * col, y + (n as i32 / 2) * 18);
            cv.disc(xx as f32 + 6.0, yy as f32 + 6.0, 5.0, *c, 1.0);
            if n == 0 {
                cv.disc(xx as f32 + 6.0, yy as f32 + 6.0, 2.2, BG(), 1.0);
            }
            cv.text(label, xx + 16, yy + 11, 12., (col - 18) as f32, DIM());
        }
    }

    // Fish portraits rendered from the player's own game files (capabilities/trip/assets.py):
    // <club>/portraits/<KEY>.rgba = "LFCP", u16 width, u16 height, RGBA. Missing or bad files
    // fall back to the drawn silhouette.
    type Pic = std::sync::Arc<(usize, usize, Vec<u8>)>;
    static PICS: std::sync::OnceLock<std::sync::Mutex<(std::path::PathBuf, std::collections::HashMap<String, Option<Pic>>)>> =
        std::sync::OnceLock::new();
    pub fn portraits(dir: std::path::PathBuf) {
        let m = PICS.get_or_init(|| std::sync::Mutex::new((dir.clone(), Default::default())));
        if let Ok(mut g) = m.lock() {
            g.0 = dir;
            g.1.clear();
        }
    }
    fn portrait(key: &str) -> Option<Pic> {
        if key.len() != 16 || !key.bytes().all(|b| b.is_ascii_hexdigit()) {
            return None;
        }
        let mut g = PICS.get()?.lock().ok()?;
        if let Some(v) = g.1.get(key) {
            return v.clone();
        }
        let v = std::fs::read(g.0.join(format!("{key}.rgba"))).ok().and_then(|b| {
            if b.len() < 8 {
                return None;
            }
            let (w, h) = (u16::from_le_bytes([b[4], b[5]]) as usize, u16::from_le_bytes([b[6], b[7]]) as usize);
            (b.starts_with(b"LFCP") && (1..=400).contains(&w) && (1..=300).contains(&h) && b.len() == 8 + w * h * 4)
                .then(|| std::sync::Arc::new((w, h, b[8..].to_vec())))
        });
        g.1.insert(key.to_string(), v.clone());
        v
    }
    /// Draw a portrait fitted into the box, bilinear, alpha blended.
    fn picture(cv: &mut Canvas, pic: &Pic, x: i32, y: i32, w: i32, h: i32) {
        let (pw, ph, data) = (pic.0, pic.1, &pic.2);
        let s = (w as f32 / pw as f32).min(h as f32 / ph as f32);
        let (dw, dh) = ((pw as f32 * s) as i32, (ph as f32 * s) as i32);
        let (ox, oy) = (x + (w - dw) / 2, y + (h - dh) / 2);
        let px = |q: usize, r: usize| {
            let o = 4 * (r.min(ph - 1) * pw + q.min(pw - 1));
            [data[o] as f32, data[o + 1] as f32, data[o + 2] as f32, data[o + 3] as f32]
        };
        for j in 0..dh {
            for i in 0..dw {
                let (u, v) = (((i as f32 + 0.5) / s - 0.5).max(0.0), ((j as f32 + 0.5) / s - 0.5).max(0.0));
                let (q, r) = (u as usize, v as usize);
                let (fu, fv) = (u.fract(), v.fract());
                let (a, b, c, d) = (px(q, r), px(q + 1, r), px(q, r + 1), px(q + 1, r + 1));
                let mut out = [0.0f32; 4];
                for k in 0..4 {
                    out[k] = (a[k] * (1.0 - fu) + b[k] * fu) * (1.0 - fv) + (c[k] * (1.0 - fu) + d[k] * fu) * fv;
                }
                if out[3] > 2.0 {
                    cv.put(ox + i, oy + j, [out[0] as u8, out[1] as u8, out[2] as u8], out[3] / 255.0);
                }
            }
        }
    }
    /// Lure strip: water type in its colour and the three sizes, the one that bites highlighted.
    /// `%lure salt 2`, `%lure fresh 1`, `%lure salt 1,3` or `%lure candy 0`.
    const LURE_H: i32 = 46;
    fn lure(cv: &mut Canvas, spec: &str, x: i32, y: i32, w: i32) {
        let mut f = spec.split_whitespace();
        let water = f.next().unwrap_or("salt");
        let sizes: Vec<u8> = f.next().unwrap_or("").split(',').filter_map(|v| v.parse().ok()).collect();
        let (col, name) = match water {
            "fresh" => ([96, 214, 120], "Freshwater lure"),
            "candy" => ([255, 120, 190], "Candy lure"),
            _ => ([84, 168, 255], "Saltwater lure"),
        };
        cv.text(name, x, y + 12, 13., w as f32, col);
        if water == "candy" {
            cv.round(x, y + 18, w, 26, 13, col, 1.0);
            cv.text("Candy cane", x + 14, y + 36, 14., (w - 20) as f32, BG());
            return;
        }
        let gap = 6;
        let pw = (w - 2 * gap) / 3;
        for (k, label) in ["Small", "Medium", "Large"].iter().enumerate() {
            let px = x + k as i32 * (pw + gap);
            let on = sizes.contains(&(k as u8 + 1));
            if on {
                cv.round(px, y + 18, pw, 26, 13, col, 1.0);
            } else {
                cv.outline(px, y + 18, pw, 26, 13, 1, [50, 70, 78]);
            }
            let tw = cv.width(label, 13.).min((pw - 8) as f32);
            cv.text(label, px + (pw - tw.ceil() as i32) / 2, y + 36, 13., (pw - 8) as f32, if on { BG() } else { FAINT() });
        }
    }
    /// Fish silhouette in a w x h box. Shapes: 0 classic, 1 long, 2 deep, 3 eel, 4 heavy.
    pub fn fish(cv: &mut Canvas, x: i32, y: i32, w: i32, h: i32, c: [u8; 3], shape: u8) {
        let (wf, hf) = (w as f32, h as f32);
        let (lenf, depth) = match shape {
            1 => (0.40, 0.17),
            2 => (0.30, 0.40),
            3 => (0.46, 0.10),
            4 => (0.36, 0.33),
            _ => (0.36, 0.26),
        };
        let cx = x as f32 + wf * 0.44;
        let cy = y as f32 + hf * 0.52;
        let (rx, ry) = (wf * lenf, hf * depth);
        let back = mix(c, BG(), 0.35);
        let belly = mix(c, PAPER(), 0.45);
        // Tail.
        let tx = cx + rx * 0.86;
        if shape == 3 {
            cv.tri([(tx - 6.0, cy - ry * 0.7), (x as f32 + wf * 0.97, cy), (tx - 6.0, cy + ry * 0.7)], back, 1.0);
        } else {
            let spread = hf * if shape == 2 { 0.34 } else { 0.28 };
            cv.tri([(tx - 4.0, cy), (x as f32 + wf * 0.98, cy - spread), (x as f32 + wf * 0.90, cy)], back, 1.0);
            cv.tri([(tx - 4.0, cy), (x as f32 + wf * 0.98, cy + spread), (x as f32 + wf * 0.90, cy)], back, 1.0);
        }
        // Dorsal and belly fins.
        if shape != 3 {
            cv.tri([(cx - rx * 0.35, cy - ry * 0.85), (cx + rx * 0.05, cy - ry * 1.45), (cx + rx * 0.45, cy - ry * 0.8)], back, 1.0);
            cv.tri([(cx - rx * 0.05, cy + ry * 0.8), (cx + rx * 0.25, cy + ry * 1.25), (cx + rx * 0.4, cy + ry * 0.75)], back, 0.9);
        } else {
            cv.rect((cx - rx * 0.6) as i32, (cy - ry * 1.35) as i32, (rx * 1.4) as i32, 3, back, 1.0);
        }
        // Body with countershading.
        for j in (cy - ry - 1.0) as i32..=(cy + ry + 1.0) as i32 {
            for i in (cx - rx - 1.0) as i32..=(cx + rx + 1.0) as i32 {
                let nx = (i as f32 + 0.5 - cx) / rx;
                // Blunter head, tapering tail.
                let squash = if nx > 0.0 { 1.0 - 0.35 * nx * nx } else { 1.0 };
                let ny = (j as f32 + 0.5 - cy) / (ry * squash.max(0.2));
                let d = nx * nx + ny * ny;
                if d <= 1.06 {
                    let edge = ((1.06 - d) * 12.0).clamp(0.0, 1.0);
                    let t = ((ny + 1.0) / 2.0).clamp(0.0, 1.0);
                    cv.put(i, j, mix(back, belly, t * t), edge);
                }
            }
        }
        // Gill line and eye.
        let gx = cx - rx * 0.45;
        for j in (cy - ry * 0.55) as i32..(cy + ry * 0.45) as i32 {
            cv.put(gx as i32, j, BG(), 0.35);
        }
        let er = (ry * 0.2).clamp(2.5, 6.0);
        cv.disc(cx - rx * 0.68, cy - ry * 0.22, er, PAPER(), 1.0);
        cv.disc(cx - rx * 0.69, cy - ry * 0.22, er * 0.55, BG(), 1.0);
    }

    /// A row's height on a card page. `%spot` rows only feed the full-screen map.
    fn row_height(s: &str) -> i32 {
        if s.starts_with("%spot ") {
            0
        } else if s.starts_with("# ") {
            28
        } else if s.starts_with("%bar") {
            22
        } else if s.contains('|') {
            30
        } else {
            25
        }
    }
    fn is_figure(s: &str) -> bool {
        s.starts_with("%fish") || s.starts_with("%map") || s.starts_with("%lure")
    }
    const ACTION_H: i32 = 42;
    const ACTIONS_SHOWN: usize = 3;
    /// Left column of a fish figure band (portrait, lure strip, map key) and the band height.
    const FIG_W: i32 = 176;
    const BAND_H: i32 = 182;

    /// Where page rows end on a card page with `actions` actions.
    pub fn body_bottom(actions: usize) -> i32 {
        let n = actions.min(ACTIONS_SHOWN) as i32;
        BOTTOM - n * (ACTION_H + 6) - if n > 0 { 6 } else { 0 }
    }
    /// The run of figure rows starting at `i`: (fish, lure, map) and how many rows it spans.
    fn band<'a>(rows: &[&'a str], i: usize) -> (Option<&'a str>, Option<&'a str>, Option<&'a str>, usize) {
        let (mut fish, mut lure, mut map, mut k) = (None, None, None, i);
        while k < rows.len() && is_figure(rows[k]) {
            let r = rows[k];
            if let Some(v) = r.strip_prefix("%fish") {
                if fish.is_some() {
                    break;
                }
                fish = Some(v.trim());
            } else if let Some(v) = r.strip_prefix("%lure") {
                if lure.is_some() {
                    break;
                }
                lure = Some(v.trim());
            } else if let Some(v) = r.strip_prefix("%map") {
                if map.is_some() {
                    break;
                }
                map = Some(v.trim());
            }
            k += 1;
        }
        (fish, lure, map, k - i)
    }
    /// Height of a figure band.
    fn band_height(fish: Option<&str>, lure: Option<&str>, map: Option<&str>) -> i32 {
        match (fish.is_some() || lure.is_some(), map) {
            (true, Some(_)) => BAND_H,
            (true, None) => 118,
            (false, Some(m)) => map_size(m, 392, 210).1 + 8,
            (false, None) => 0,
        }
    }
    /// Height the page rows need, figures included (for tests and layout).
    pub fn body_height(c: &Card) -> i32 {
        let mut h = 0;
        let mut i = 0;
        while i < c.rows.len() {
            if is_figure(c.rows[i]) {
                let (f, l, m, k) = band(&c.rows, i);
                h += band_height(f, l, m) + 10;
                i += k;
            } else {
                h += row_height(c.rows[i]);
                i += 1;
            }
        }
        h
    }
    pub const PAGE_TOP: i32 = TOP + 76;

    fn header(cv: &mut Canvas, t: &Tab, c: &Card, nav: &Nav, badge: &str, line: Option<String>) {
        let acc = accent(c.style);
        if leonida() {
            // Canvas page header: a rounded panel in the card's colour, heading type.
            cv.round(12, TOP - 2, W as i32 - 24, 64, 16, mix(CARD, acc, 0.16), 1.0);
            let bw = if badge.is_empty() { 0.0 } else { cv.display_width(badge, 21.).min(160.) + 16. };
            cv.display(c.title, 26, TOP + 28, 28., 380. - bw, PAPER());
            if !badge.is_empty() {
                let money = badge.starts_with('$') || badge.starts_with("+$");
                let bc = if money && !matches!(c.style, "market" | "danger") { CASH } else { acc };
                cv.display_right(badge, 406, TOP + 28, 21., 160., bc);
            }
        } else {
            cv.rect(0, TOP - 6, W as i32, 70, tint(c.style, 0.30), 1.0);
            cv.rect(0, TOP + 62, W as i32, 3, acc, 1.0);
            let bw = if badge.is_empty() { 0.0 } else { cv.width(badge, 19.).min(160.) + 16. };
            cv.text(c.title, 20, TOP + 24, 24., 392. - bw, PAPER());
            if !badge.is_empty() {
                cv.text_right(badge, 412, TOP + 24, 19., 160., acc);
            }
        }
        let open: Vec<usize> = (0..t.cards.len()).filter(|&i| !t.cards[i].locked()).collect();
        let mut room = 392.;
        if open.len() > 1 && nav.map.is_none() {
            let at = open.iter().position(|&i| i == nav.item).unwrap_or(0);
            let label = format!("{} / {}", at + 1, open.len());
            room -= cv.text_right(&label, 412, TOP + 50, 13., 80., mix(PAPER(), acc, 0.3)) + 14.;
        }
        if let Some(line) = line {
            cv.text(&line, 20, TOP + 50, 15., room, mix(PAPER(), acc, 0.3));
        }
    }
    fn face_text(c: &Card) -> Option<String> {
        c.face.iter().find(|f| !f.starts_with('%')).map(|f| match split(f) {
            (l, Some(r)) => format!("{l}  ·  {r}"),
            (l, None) => l.to_string(),
        })
    }
    /// Portrait from the game files, or the drawn silhouette when there is none.
    fn fish_box(cv: &mut Canvas, spec: &str, x: i32, y: i32, w: i32, h: i32) {
        let mut f = spec.split_whitespace();
        let col = accent(f.next().unwrap_or("t1"));
        let shape: u8 = f.next().and_then(|v| v.parse().ok()).unwrap_or(0);
        cv.round(x, y, w, h, 10, tint("t1", 0.08), 1.0);
        match f.next().and_then(portrait) {
            Some(pic) => picture(cv, &pic, x + 4, y + 4, w - 8, h - 8),
            None => fish(cv, x + 8, y + 6, w - 16, h - 12, col, shape),
        }
    }

    fn page(cv: &mut Canvas, t: &Tab, c: &Card, nav: &Nav, base: Option<&str>) {
        let acc = accent(c.style);
        header(cv, t, c, nav, c.badge, face_text(c));
        // Rows.
        let bottom = body_bottom(c.action_count());
        cv.clip = (PAGE_TOP - 4, bottom);
        let mut y = PAGE_TOP;
        let mut i = 0;
        while i < c.rows.len() {
            let s = c.rows[i];
            if is_figure(s) {
                let (fish, lure_spec, map_spec_, k) = band(&c.rows, i);
                let bh = band_height(fish, lure_spec, map_spec_);
                match map_spec_ {
                    Some(m) if fish.is_some() || lure_spec.is_some() => {
                        // Portrait, lure strip and map key on the left; the map fills the rest.
                        if let Some(f) = fish {
                            fish_box(cv, f, 20, y, FIG_W, 92);
                        }
                        if let Some(l) = lure_spec {
                            lure(cv, l, 20, y + 96, FIG_W);
                        }
                        legend(cv, 22, y + 148, 88, acc);
                        let (x0, maxw) = (20 + FIG_W + 12, 412 - (20 + FIG_W + 12));
                        let (mw, mh, _) = map_size(m, maxw, BAND_H - 8);
                        map(cv, m, base, x0 + (maxw - mw) / 2, y + 4 + (BAND_H - 8 - mh) / 2, maxw, BAND_H - 8, acc, &[], None);
                    }
                    Some(m) => {
                        let (mw, _, _) = map_size(m, 392, 210);
                        map(cv, m, base, (W as i32 - mw) / 2, y + 4, 392, 210, acc, &[], None);
                    }
                    None => {
                        if let Some(f) = fish {
                            fish_box(cv, f, 20, y, 220, 110);
                        }
                        if let Some(l) = lure_spec {
                            lure(cv, l, 252, y + 30, 160);
                        }
                    }
                }
                y += bh + 10;
                i += k;
                continue;
            }
            if s.starts_with("%spot ") {
                i += 1;
                continue;
            }
            if let Some(h) = s.strip_prefix("# ") {
                cv.text(h, 20, y + 20, 13., 392., acc);
            } else if let Some((a, b)) = bar_values(s) {
                bar(cv, 20, y + 6, 392, 10, a / b, acc);
            } else {
                let (l, r) = split(s);
                match r {
                    Some(r) => {
                        let rw = cv.width(r, 17.).min(250.);
                        cv.text(l, 20, y + 20, 16., 392. - rw - 14., DIM());
                        cv.text_right(r, 412, y + 20, 17., 250., PAPER());
                        cv.rect(20, y + 28, 392, 1, [30, 50, 58], 1.0);
                    }
                    None => {
                        cv.text(l, 20, y + 18, 16., 392., PAPER());
                    }
                }
            }
            y += row_height(s);
            i += 1;
        }
        cv.clip = (0, H as i32);
        // Actions, a window of three around the focus. A map page starts with "Open full map".
        let n = c.action_count();
        if n == 0 {
            return;
        }
        let first = nav.action.saturating_sub(ACTIONS_SHOWN - 1).min(n.saturating_sub(ACTIONS_SHOWN));
        let mut y = bottom + 6;
        for k in (0..n).skip(first).take(ACTIONS_SHOWN) {
            let (id, label, instant) = match c.button_at(k) {
                Some(b) => (b.id, b.label, b.instant),
                None => ("#map", "Open full map", true),
            };
            let on = k == nav.action;
            let disabled = id.is_empty();
            let confirm = on && nav.confirm.as_deref() == Some(id) && !disabled;
            let (fill, text) = if disabled {
                ([28, 36, 40], FAINT())
            } else if confirm {
                ([214, 84, 74], PAPER())
            } else if on {
                (acc, BG())
            } else {
                ([26, 44, 52], PAPER())
            };
            cv.round(16, y, 400, ACTION_H, 12, fill, 1.0);
            if on && disabled {
                cv.outline(16, y, 400, ACTION_H, 12, 2, DIM());
            }
            let (label, reason) = label.split_once('|').unwrap_or((label, ""));
            let label = if confirm { format!("Press A again: {label}") } else { label.to_string() };
            if disabled {
                cv.lock(30, y + 12, FAINT());
                let rw = cv.width(reason, 13.).min(170.);
                cv.text(&label, 52, y + 27, 17., 400. - 56. - rw - 20., text);
                cv.text_right(reason, 404, y + 26, 13., 170., FAINT());
            } else {
                cv.text(&label, 30, y + 28, 18., 340., text);
                if instant && !confirm {
                    cv.text_right("›", 402, y + 29, 22., 20., text);
                }
            }
            y += ACTION_H + 6;
        }
        if n > ACTIONS_SHOWN {
            // A slim scroll bar beside the actions: it needs no row space.
            let track = ACTIONS_SHOWN as i32 * (ACTION_H + 6) - 6;
            let thumb = (track * ACTIONS_SHOWN as i32 / n as i32).max(18);
            let ty = bottom + 6 + (track - thumb) * first as i32 / (n - ACTIONS_SHOWN) as i32;
            cv.round(421, bottom + 6, 4, track, 2, [26, 44, 52], 1.0);
            cv.round(421, ty, 4, thumb, 2, acc, 1.0);
        }
    }

    /// The open card's map full screen, with its selectable spots.
    fn full_map(cv: &mut Canvas, t: &Tab, c: &Card, nav: &Nav, base: Option<&str>) {
        let acc = accent(c.style);
        let spots = c.spots();
        let sel = nav.map.unwrap_or(0);
        let line = if spots.is_empty() { "No spots to pick on this map".to_string() } else { format!("Spot {} of {}", sel.min(spots.len() - 1) + 1, spots.len()) };
        header(cv, t, c, nav, "Map", Some(line));
        let Some(m) = c.rows.iter().find_map(|r| r.strip_prefix("%map ")) else { return };
        let (maxw, maxh) = (404, BOTTOM - PAGE_TOP - 96);
        let (mw, mh, _) = map_size(m, maxw, maxh);
        let cells: Vec<usize> = spots.iter().map(|s| s.2).collect();
        map(cv, m, base, (W as i32 - mw) / 2, PAGE_TOP + (maxh - mh) / 2, maxw, maxh, acc, &cells, (!spots.is_empty()).then_some(sel));
        let y = BOTTOM - 84;
        legend(cv, 24, y, 100, acc);
        if let Some(s) = spots.get(sel) {
            cv.round(16, y + 40, 400, 40, 12, acc, 1.0);
            cv.text(s.1, 30, y + 66, 17., 360., BG());
            cv.text_right("›", 402, y + 67, 22., 20., BG());
        }
    }

    pub fn render(font: &Font, logo: &[u8], title: &str, tabs: &[Tab], nav: &Nav, message: &str) -> Vec<u8> {
        let mut cv = Canvas::new(font);
        let t = &tabs[nav.tab];
        let rows = || tabs.iter().flat_map(|t| t.rows.iter());
        let head = rows().find_map(|r| r.strip_prefix("%head ")).unwrap_or("");
        let base = rows().find_map(|r| r.strip_prefix("%base "));
        // Compact header: small logo, title, one status figure on the right.
        for y in 0..30 {
            for x in 0..30 {
                let q = ((y * 256 / 30) * 256 + x * 256 / 30) * 4;
                if logo[q + 3] > 127 {
                    cv.put(20 + x as i32, 26 + y as i32, [logo[q], logo[q + 1], logo[q + 2]], 1.0)
                }
            }
        }
        let leo = leonida();
        if leo {
            // Sunset stripe across the top, as on the counters and HUD panels.
            for (n, c) in SUNSET.iter().enumerate() {
                cv.rect(n as i32 * 144, 0, 144, 4, *c, 1.0);
            }
        }
        let hw = if head.is_empty() { 0.0 } else { cv.width(head, 20.).min(170.) + 12. };
        if leo {
            let hw = if head.is_empty() { 0.0 } else { cv.display_width(head, 25.).min(170.) + 12. };
            cv.display(title, 60, 52, 27., 352. - hw, PAPER());
            if !head.is_empty() {
                cv.display_right(head, 412, 52, 25., 170., CASH);
            }
        } else {
            cv.text(title, 60, 50, 21., 352. - hw, PAPER());
            if !head.is_empty() {
                cv.text_right(head, 412, 50, 20., 170., MINT());
            }
        }
        // Tabs.
        let stride = 404 / tabs.len() as i32;
        cv.rect(14, 96, 404, 1, [43, 69, 76], 1.0);
        for (n, tb) in tabs.iter().enumerate() {
            let label = match tb.name {
                "Overview" => "Home",
                "Competition" => "Cup",
                name => name,
            };
            let x0 = 14 + stride * n as i32;
            let on = n == nav.tab;
            if leo {
                let lw = cv.display_width(label, 16.).min((stride - 6) as f32);
                cv.display(label, x0 + (stride - lw.ceil() as i32) / 2, 86, 16., (stride - 6) as f32, if on { PAPER() } else { DIM() });
            } else {
                let lw = cv.width(label, 15.).min((stride - 8) as f32);
                cv.text(label, x0 + (stride - lw.ceil() as i32) / 2, 86, 15., (stride - 8) as f32, if on { MINT() } else { DIM() });
            }
            if on && leo {
                let third = (stride - 20) / 3;
                for (k, c) in SUNSET.iter().enumerate() {
                    let w = if k == 2 { stride - 20 - 2 * third } else { third };
                    cv.rect(x0 + 10 + k as i32 * third, 94, w, 4, *c, 1.0);
                }
            } else if on {
                cv.round(x0 + 10, 94, stride - 20, 4, 2, MINT(), 1.0);
            }
        }
        let card = nav.open_card(tabs);
        match card {
            Some(c) if nav.map.is_some() => full_map(&mut cv, t, c, nav, base),
            Some(c) => page(&mut cv, t, c, nav, base),
            None if !t.cards.is_empty() => list(&mut cv, t, nav),
            None => {
                let mut y = TOP + 24;
                for r in t.rows.iter().filter(|r| !r.starts_with('%')) {
                    cv.text(r, 20, y, 17., 392., PAPER());
                    y += 28;
                }
            }
        }
        let hint = if !message.is_empty() {
            message.to_string()
        } else if nav.confirm.is_some() {
            "A  Confirm        B  Cancel".into()
        } else if card.is_some() && nav.map.is_some() {
            "A  Mark on map    ↑↓  Next spot    B  Back".into()
        } else if let Some(c) = card {
            let pages = t.cards.iter().filter(|c| !c.locked()).count() > 1;
            match (c.action_count() == 0, pages) {
                (false, true) => "A  Select    ↑↓  Choose    ←→  Next    B  Back".into(),
                (false, false) => "A  Select    ↑↓  Choose    B  Back".into(),
                (true, true) => "←→  Next card        B  Back".into(),
                (true, false) => "B  Back".into(),
            }
        } else if tabs.len() > 1 {
            "A  Open    ↑↓  Select    ←→  Tabs    B  Close".into()
        } else {
            "A  Open    ↑↓  Select    B  Close".into()
        };
        cv.rect(0, BOTTOM + 2, W as i32, 1, [30, 46, 54], 1.0);
        cv.text(&hint, 20, 752, 14., 392., if message.is_empty() { DIM() } else { AMBER() });
        cv.buf
    }
}

/// Draw one frame. Lists arrive already in display order (see `display`).
fn render(font: &Font, i: usize, title: &str, tabs: &[Tab], nav: &Nav, sort: usize, message: &str) -> Vec<u8> {
    if tabs.iter().any(|t| !t.cards.is_empty()) {
        let logo: &[u8] = if i == 0 { include_bytes!("../../club.rgba") } else { include_bytes!("../../log.rgba") };
        return cards::render(font, logo, title, tabs, nav, message);
    }
    let mut buf = [36, 27, 10, 255u8].repeat(432 * 768);
    let tab = &tabs[nav.tab];
    let row = nav.item % 7;
    let list = !tab.entries.is_empty() && !nav.detail;
    let mint = [107, 235, 203];
    let amber = [255, 196, 123];
    let paper = [248, 249, 245];
    let grey = [161, 192, 198];
    let mut rect = |x: usize, y: usize, w: usize, h: usize, c: [u8; 3]| {
        for j in y..y + h {
            for k in x..x + w {
                let p = 4 * (432 * j + k);
                buf[p..p + 3].copy_from_slice(&[c[2], c[1], c[0]]);
            }
        }
    };
    rect(24, 152, 384, 2, [43, 69, 76]);
    let stride = 384 / tabs.len();
    if tabs.len() > 1 {
        for n in 1..tabs.len() {
            rect(24 + n * stride, 119, 2, 19, [59, 91, 96]);
        }
        rect(30 + nav.tab * stride, 151, stride - 12, 4, mint)
    }
    if list {
        if tab.entries.iter().any(|e| e.0 != "~") {
            rect(18, 218 + row * 56, 396, 51, [20, 84, 86]);
            rect(18, 218 + row * 56, 4, 51, mint)
        }
    } else if nav.detail {
        for y in [230, 332, 434, 536] {
            rect(18, y, 396, 94, [16, 47, 56])
        }
    } else if tab.name == "Overview" {
        for (y, h) in [(174, 89), (271, 89), (368, 172), (548, 89)] {
            rect(18, y, 396, h, [16, 47, 56])
        }
        rect(18, 174, 4, 89, mint);
        rect(18, 271, 4, 89, amber);
    } else if tab.name == "Cooler" {
        rect(18, 174, 396, 89, [16, 47, 56]);
        rect(18, 174, 4, 89, mint);
        rect(18, 271, 396, 368, [16, 47, 56]);
        for n in 0..6 {
            rect(19, 308 + n * 54, 394, 27, [20, 57, 65]);
        }
    } else if tab.name == "Quests" {
        for (y, h) in [(174, 144), (326, 180), (514, 114)] {
            rect(18, y, 396, h, [16, 47, 56])
        }
    } else {
        for y in [173, 270, 367, 464, 561] {
            rect(18, y, 396, 91, [16, 47, 56])
        }
    }
    let disabled = tab.buttons.get(nav.item).is_some_and(|b| b.0.is_empty());
    if !tab.buttons.is_empty() {
        rect(
            18,
            651,
            396,
            52,
            if disabled {
                [42, 55, 62]
            } else if nav.confirm.is_some() {
                [109, 56, 47]
            } else {
                [22, 81, 80]
            },
        )
    }
    let logo = if i == 0 {
        include_bytes!("../../club.rgba")
    } else {
        include_bytes!("../../log.rgba")
    };
    for y in 0..56 {
        for x in 0..56 {
            let p = ((y + 48) * 432 + x + 24) * 4;
            let q = ((y * 256 / 56) * 256 + x * 256 / 56) * 4;
            if logo[q + 3] > 127 {
                buf[p..p + 3].copy_from_slice(&[logo[q + 2], logo[q + 1], logo[q]])
            }
        }
    }
    let mut line = |s: &str, x0: usize, y: usize, mut size: f32, limit: f32, color: [u8; 3]| {
        let text: String = s.chars().filter(|c| !c.is_control()).take(48).collect();
        let width: f32 = text
            .chars()
            .map(|c| font.metrics(c, size).advance_width)
            .sum();
        if width > limit {
            size *= limit / width
        }
        let mut x = x0 as f32;
        for c in text.chars() {
            let (m, b) = font.rasterize(c, size);
            for (p, a) in b.iter().enumerate() {
                let xx = x as i32 + m.xmin + (p % m.width) as i32;
                let yy = y as i32 - m.ymin - m.height as i32 + (p / m.width) as i32;
                if !(0..432).contains(&xx) || !(0..768).contains(&yy) {
                    continue;
                }
                let pos = 4 * (yy * 432 + xx) as usize;
                for k in 0..3 {
                    buf[pos + k] = ((buf[pos + k] as u32 * (255 - *a as u32)
                        + color[2 - k] as u32 * (*a as u32))
                        / 255) as u8;
                }
            }
            x += m.advance_width;
        }
    };
    line(title, 92, 90, 35., 313., paper);
    for (n, t) in tabs.iter().enumerate() {
        let text = match t.name {
            "Competition" => "Cup",
            "Overview" if tabs.len() == 5 => "Home",
            name => name,
        };
        let limit = (stride - 14) as f32;
        let width: f32 = text
            .chars()
            .map(|c| font.metrics(c, 17.).advance_width)
            .sum();
        line(
            text,
            24 + stride * n + (stride - width.min(limit).ceil() as usize) / 2,
            135,
            17.,
            limit,
            if n == nav.tab { mint } else { grey },
        );
    }
    if list {
        let order: Vec<usize> = (0..tab.entries.len()).collect();
        let found = tab.entries.iter().filter(|e| e.0 != "~").count();
        if tab.name == "Species" {
            line(
                &format!("X   Sort by   {}", SORT[sort % SORT.len()]),
                25,
                194,
                20.,
                380.,
                amber,
            )
        }
        for (n, &id) in order.iter().skip(nav.item / 7 * 7).take(7).enumerate() {
            let name = tab.entries[id].0.split('|').next().unwrap();
            let y = 251 + n * 56;
            if name == "~" {
                line("–––    Locked", 32, y, 21., 350., [105, 130, 141]);
                continue;
            }
            line(name, 32, y, 23., 350., if n == row { mint } else { paper });
        }
        line(
            &format!("{} / {} discovered", found, order.len()),
            26,
            650,
            21.,
            380.,
            mint,
        );
        line(
            "A  Details      ↑ ↓  Select      B  Close",
            26,
            696,
            18.,
            380.,
            grey,
        );
    } else {
        let shown = if nav.detail { tab.entries.get(nav.item) } else { None };
        let rows = if let Some((name, rows)) = shown {
            line(name.split('|').next().unwrap(), 26, 208, 29., 380., paper);
            rows
        } else {
            &tab.rows
        };
        for (n, s) in rows
            .iter()
            .take(if nav.detail {
                8
            } else if tab.name == "Cooler" {
                15
            } else {
                10
            })
            .enumerate()
        {
            let (text, size, col) = if let Some(h) = s.strip_prefix("# ") {
                (h, 17., amber)
            } else {
                (*s, 24., paper)
            };
            let y = if nav.detail {
                260 + n / 2 * 102 + n % 2 * 41
            } else if tab.name == "Cooler" {
                match n {
                    0 => 202,
                    1 => 242,
                    2 => 297,
                    _ => 328 + (n - 3) * 27,
                }
            } else if tab.name == "Overview" {
                [202, 242, 300, 340, 398, 439, 479, 519, 577, 617][n]
            } else if tab.name == "Quests" {
                [205, 250, 292, 358, 403, 444, 484, 549, 597, 625][n]
            } else {
                205 + n / 2 * 97 + n % 2 * 38
            };
            line(
                text,
                32,
                y,
                if tab.name == "Cooler" && n >= 3 {
                    18.
                } else {
                    size
                },
                366.,
                col,
            );
        }
        if let Some((_, label)) = tab.buttons.get(nav.item) {
            let caption = if disabled {
                let (action, reason) = label.split_once("   /   ").unwrap_or((label, ""));
                line(reason, 30, 696, 17., 370., grey);
                format!("A   {}", action)
            } else if nav.confirm.is_some() {
                format!("A   Confirm   {}", label)
            } else {
                format!("A   {}    {}/{}", label, nav.item + 1, tab.buttons.len())
            };
            line(
                &caption,
                30,
                if disabled { 673 } else { 685 },
                22.,
                370.,
                if disabled { grey } else { paper },
            );
        }
        let hint = if !message.is_empty() {
            message
        } else if nav.confirm.is_some() {
            "B   Cancel"
        } else if nav.detail {
            "↑ ↓   Change species     B   Back"
        } else if tab.buttons.len() > 1 {
            "↑ ↓   Options      ← →   Tabs"
        } else if tabs.len() > 1 {
            "← →   Tabs      B   Close"
        } else {
            "B   Close"
        };
        line(
            hint,
            26,
            if tab.buttons.is_empty() { 705 } else { 728 },
            17.,
            380.,
            grey,
        );
    }
    buf
}
pub fn start() {
    std::thread::spawn(|| {
        let font = Font::from_bytes(
            include_bytes!("../../DejaVuSans-Bold.ttf").as_slice(),
            FontSettings::default(),
        )
        .unwrap();
        let loaded = loaded();
        for note in &loaded.notes {
            screen::diag_log(note);
        }
        let mut rt = Runtime::new(&mods_root(), loaded.registry.clone());
        let mut previous = None;
        let mut updated = std::time::Instant::now();
        loop {
            let app = screen::active_app();
            std::thread::sleep(Duration::from_millis(if app == PhoneApp::None {
                150
            } else {
                32
            }));
            if app != screen::active_app() {
                previous = None;
                continue;
            }
            let inputs: Vec<Raw> = screen::take_inputs().iter().filter_map(raw).collect();
            let slot = match app {
                PhoneApp::None => None,
                PhoneApp::YouTube => Some(0),
                PhoneApp::DuckDuckGo => Some(1),
            };
            if slot.is_some() {
                screen::set_on_shorts(true);
            }
            let reread = updated.elapsed() >= Duration::from_secs(1);
            if reread {
                updated = std::time::Instant::now();
            }
            let step = rt.step(slot, &inputs, reread);
            for note in rt.notes.drain(..) {
                screen::diag_log(&note);
            }
            let i = match (step, slot) {
                (Step::Draw, Some(i)) => i,
                (Step::Close, _) => {
                    screen::set_youtube_open(false);
                    previous = None;
                    continue;
                }
                _ => {
                    previous = None;
                    continue;
                }
            };
            let (tabs, nav, sort, message) = rt.screen(i);
            let state = (i, rt.bodies[i].clone(), nav.clone(), sort, message.clone());
            if previous.as_ref() == Some(&state) {
                continue;
            }
            screen::submit_frame(432, 768, &render(&font, i, &rt.titles[i], &tabs, &nav, sort, &message));
            previous = Some(state);
        }
    });
}
/// PhoneInput as the host sees it. Mouse, scroll, text and play/pause are not used.
fn raw(e: &PhoneInput) -> Option<Raw> {
    Some(match *e {
        PhoneInput::Key { vk, down } => Raw::Key(vk, down),
        PhoneInput::PadClick(down) => Raw::Click(down),
        PhoneInput::PadBack => Raw::Back,
        PhoneInput::PadSearch => Raw::Search,
        PhoneInput::Short(d) => Raw::Step(d),
        _ => return None,
    })
}
