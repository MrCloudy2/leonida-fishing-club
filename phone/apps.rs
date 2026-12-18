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
use sdk::view::{self, Tab};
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
                if !input.repeat && tab.name == "Species" && !nav.detail {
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
/// Draw one frame. Lists arrive already in display order (see `display`).
fn render(font: &Font, i: usize, title: &str, tabs: &[Tab], nav: &Nav, sort: usize, message: &str) -> Vec<u8> {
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
