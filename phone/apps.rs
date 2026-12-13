// Local two-slot phone display API. No browser, network or app code on the game thread.
use crate::phone_screen::{self as screen, PhoneApp, PhoneInput};
use fontdue::{Font, FontSettings};
use std::{
    ffi::{CStr, CString},
    path::PathBuf,
    sync::OnceLock,
    time::Duration,
};
struct Slot {
    title: CString,
    file: PathBuf,
}
fn slots() -> &'static [Slot; 2] {
    static DATA: OnceLock<[Slot; 2]> = OnceLock::new();
    DATA.get_or_init(|| {
        let root = std::env::var_os("LARP_MODS_DIR")
            .filter(|p| !p.is_empty())
            .map(PathBuf::from)
            .unwrap_or_else(|| crate::home().join("mods"));
        let settings = std::fs::read_to_string(root.join("phone-apps.txt")).unwrap_or_default();
        std::array::from_fn(|i| {
            let default = ["Fishing Club|Club|phone.txt", "Catch Log|Club|logbook.txt"][i];
            let line = settings.lines().nth(i).unwrap_or(default);
            let valid = |s: &str| {
                !s.is_empty()
                    && s.len() <= 48
                    && s.bytes()
                        .all(|b| b.is_ascii_alphanumeric() || b == b'_' || b == b'-')
            };
            let fields: Vec<_> = line.split('|').collect();
            let parts = if fields.len() == 3
                && fields[0].len() <= 18
                && !fields[0].is_empty()
                && fields[0].bytes().all(|b| b.is_ascii_graphic() || b == 32)
                && valid(fields[1])
                && fields[2].strip_suffix(".txt").is_some_and(valid)
            {
                fields
            } else {
                default.split('|').collect()
            };
            Slot {
                title: CString::new(parts[0]).unwrap(),
                file: root.join("scripts").join(parts[1]).join(parts[2]),
            }
        })
    })
}
pub fn title(i: usize) -> &'static CStr {
    &slots()[i].title
}
pub fn icon(i: usize) -> Box<[u8]> {
    let pixels = if i == 0 {
        include_bytes!("../../club.rgba")
    } else {
        include_bytes!("../../log.rgba")
    };
    pixels.to_vec().into_boxed_slice()
}
#[derive(Default, Clone, PartialEq)]
struct Nav {
    tab: usize,
    item: usize,
    detail: bool,
    sort: usize,
    confirm: Option<String>,
    message: String,
}
#[derive(Default)]
struct Tab<'a> {
    name: &'a str,
    rows: Vec<&'a str>,
    entries: Vec<(&'a str, Vec<&'a str>)>,
    buttons: Vec<(&'a str, &'a str)>,
}
const SORT: [&str; 4] = [
    "Alphabetical",
    "Latest caught",
    "Biggest caught",
    "Most caught",
];
fn parse(body: &str) -> Vec<Tab<'_>> {
    let mut tabs = Vec::new();
    for line in body.lines() {
        if let Some(name) = line.strip_prefix('@') {
            if tabs.len() == 5 {
                break;
            }
            tabs.push(Tab {
                name,
                ..Tab::default()
            });
            continue;
        }
        if tabs.is_empty() {
            tabs.push(Tab::default())
        }
        let tab = tabs.last_mut().unwrap();
        if let Some(label) = line.strip_prefix('>') {
            tab.entries.push((label, Vec::new()))
        } else if let Some(button) = line.strip_prefix('!').and_then(|v| v.split_once('|')) {
            tab.buttons.push(button)
        } else if let Some((_, rows)) = tab.entries.last_mut() {
            rows.push(line)
        } else {
            tab.rows.push(line)
        }
    }
    if tabs.is_empty() {
        tabs.push(Tab::default())
    }
    tabs
}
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
impl Nav {
    fn apply(&mut self, tabs: &[Tab], key: u16) -> bool {
        self.tab = self.tab.min(tabs.len() - 1);
        let t = &tabs[self.tab];
        let count = t.entries.iter().filter(|e| e.0 != "~").count();
        let size = if t.entries.is_empty() {
            t.buttons.len()
        } else {
            count
        };
        self.item = self.item.min(size.saturating_sub(1));
        if count == 0 {
            self.detail = false
        }
        if self.confirm.as_deref() != t.buttons.get(self.item).map(|p| p.0) {
            self.confirm = None;
        }
        if key != 0 {
            self.message.clear()
        }
        match key {
            37 | 39 => {
                self.tab = (self.tab + if key == 37 { tabs.len() - 1 } else { 1 }) % tabs.len();
                self.item = 0;
                self.detail = false;
                self.confirm = None;
            }
            38 | 40 if size > 0 => {
                self.item = (self.item + if key == 38 { size - 1 } else { 1 }) % size;
                self.confirm = None;
            }
            88 if t.name == "Species" && !self.detail => {
                self.sort = (self.sort + 1) % 4;
                self.item = 0;
            }
            13 if count > 0 => self.detail = true,
            13 if !t.buttons.is_empty() && !t.buttons[self.item].0.is_empty() => {
                self.confirm = Some(t.buttons[self.item].0.into())
            }
            27 if self.confirm.is_some() => self.confirm = None,
            27 if self.detail => self.detail = false,
            27 => return false,
            _ => (),
        }
        true
    }
    fn action<'a>(&self, tabs: &[Tab<'a>]) -> Option<&'a str> {
        let id = tabs.get(self.tab)?.buttons.get(self.item)?.0;
        (!id.is_empty() && self.confirm.as_deref() == Some(id)).then_some(id)
    }
}
fn render(font: &Font, i: usize, tabs: &[Tab], nav: &Nav) -> Vec<u8> {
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
    line(title(i).to_str().unwrap(), 92, 90, 35., 313., paper);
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
        let order = sorted(tab, nav.sort);
        let found = tab.entries.iter().filter(|e| e.0 != "~").count();
        if tab.name == "Species" {
            line(
                &format!("X   Sort by   {}", SORT[nav.sort]),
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
        let rows = if nav.detail {
            let (name, rows) = &tab.entries[sorted(tab, nav.sort)[nav.item]];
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
        let hint = if !nav.message.is_empty() {
            nav.message.as_str()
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
        let mut previous = None;
        let mut nav = Nav::default();
        let mut body = String::new();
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
            let input = screen::take_inputs();
            let i = match app {
                PhoneApp::None => {
                    previous = None;
                    continue;
                }
                PhoneApp::YouTube => 0,
                PhoneApp::DuckDuckGo => 1,
            };
            screen::set_on_shorts(true);
            let fresh = previous.as_ref().is_none_or(|(slot, _, _)| *slot != i);
            if fresh {
                nav = Nav::default()
            }
            if fresh || updated.elapsed() >= Duration::from_secs(1) {
                updated = std::time::Instant::now();
                body.clear();
                use std::io::Read;
                if std::fs::File::open(&slots()[i].file)
                    .and_then(|f| f.take(16384).read_to_string(&mut body))
                    .is_err()
                {
                    body = "Waiting for app data".into();
                }
            }
            let tabs = parse(&body);
            nav.apply(&tabs, 0);
            if !fresh
                && input.iter().any(|e| {
                    let key = match e {
                        PhoneInput::PadBack => 27,
                        PhoneInput::PadSearch => 88,
                        PhoneInput::PadClick(true) => 13,
                        PhoneInput::Short(d) => {
                            if *d > 0 {
                                40
                            } else {
                                38
                            }
                        }
                        PhoneInput::Key { vk, down: true } => *vk,
                        _ => 0,
                    };
                    if key == 13
                        && let Some(id) = nav.action(&tabs)
                    {
                        let path = &slots()[i].file;
                        if path.ends_with("Club/phone.txt") && id.len() < 90 {
                            let result = std::fs::write(path.with_file_name("action.txt"), id);
                            nav.message = if result.is_ok() {
                                "Request sent"
                            } else {
                                "Write failed"
                            }
                            .into();
                        }
                        nav.confirm = None;
                        return false;
                    }
                    !nav.apply(&tabs, key)
                })
            {
                screen::set_youtube_open(false);
                previous = None;
                continue;
            }
            if previous
                .as_ref()
                .is_some_and(|(slot, last, state)| *slot == i && *last == body && *state == nav)
            {
                continue;
            }
            screen::submit_frame(432, 768, &render(&font, i, &tabs, &nav));
            previous = Some((i, body.clone(), nav.clone()));
        }
    });
}
