// SPDX-License-Identifier: GPL-3.0-only
// P02 host tests. phone/test.sh builds apps.rs (without start()) with this module, so the
// real Runtime reads registries and views and writes action.txt in throwaway mods trees
// under .build/phone-host. The Club scenarios run the unchanged Club/main.lua through
// host_club.lua. Synthetic data only. No game, port, save or controller.
use super::*;
use std::fs;
use std::io::{BufRead, BufReader, Write};
use std::process::{Child, ChildStdin, ChildStdout, Command, Stdio};

const A: [Raw; 2] = [Raw::Click(true), Raw::Click(false)];
const B: [Raw; 1] = [Raw::Back];
const LEFT: [Raw; 2] = [Raw::Key(37, true), Raw::Key(37, false)];
const RIGHT: [Raw; 2] = [Raw::Key(39, true), Raw::Key(39, false)];
const UP: [Raw; 1] = [Raw::Step(-1)];
const DOWN: [Raw; 1] = [Raw::Step(1)];
const X: [Raw; 1] = [Raw::Search];

fn repo() -> PathBuf {
    PathBuf::from(std::env::var("CLUB_REPO").expect("CLUB_REPO"))
}
fn sdk_fixture(name: &str) -> String {
    fs::read_to_string(repo().join("phone/sdk/fixtures").join(name)).unwrap()
}

/// A throwaway mods folder.
struct Mods {
    root: PathBuf,
}
impl Mods {
    fn new(name: &str) -> Self {
        let root = repo().join(".build/phone-host").join(name);
        let _ = fs::remove_dir_all(&root);
        fs::create_dir_all(root.join("scripts/Club")).unwrap();
        Mods { root }
    }
    fn path(&self, rel: &str) -> PathBuf {
        self.root.join(rel)
    }
    fn put(&self, rel: &str, text: &str) {
        let p = self.path(rel);
        fs::create_dir_all(p.parent().unwrap()).unwrap();
        fs::write(p, text).unwrap();
    }
    fn get(&self, rel: &str) -> Option<String> {
        fs::read_to_string(self.path(rel)).ok()
    }
    fn registry(&self, text: &str) {
        self.put("phone-apps.txt", text)
    }
    /// The host as start() builds it, with the registry's log lines.
    fn runtime(&self) -> (Runtime, Vec<String>) {
        let l = load(&self.root);
        (Runtime::new(&self.root, l.registry), l.notes)
    }
    /// Every action.txt under mods/scripts, as (folder, content).
    fn requests(&self) -> Vec<(String, String)> {
        let mut out = Vec::new();
        for d in fs::read_dir(self.path("scripts")).unwrap().flatten() {
            let p = d.path().join("action.txt");
            if let Ok(t) = fs::read_to_string(&p) {
                out.push((d.file_name().to_string_lossy().into_owned(), t));
            }
        }
        out.sort();
        out
    }
}

/// Club/main.lua running in a coprocess against mods/scripts/Club.
struct Club {
    child: Child,
    stdin: ChildStdin,
    out: BufReader<ChildStdout>,
}
/// Saved state from test-season.lua: 160 XP, $345 pending, no licence, six cooler slots.
const CLUB_STATE: &str = "v1 888 4 16 345 3 0 - 106
Atlantic Spadefish 4 lb 2 oz
idle
serial 0
cup 4 1 66 106 106
fish 8B19306E7F81E808 7 92 106
fish C70D3751ADB2F360 3 16 26
fish 55583DCC6F7F4F4D 3 20 37
fish C141C11066A12B8F 3 66 78
recent Atlantic Spadefish  4 lb 2 oz
recent Common Snook  5 lb 12 oz
recent Common Snook  3 lb 7 oz
";
const SNOOK: &str = "8B19306E7F81E808";
const SPADEFISH: &str = "C141C11066A12B8F";
impl Club {
    fn start(mods: &Mods) -> Self {
        for f in ["species.txt", "guide.txt"] {
            fs::copy(repo().join("Club").join(f), mods.path("scripts/Club").join(f)).unwrap();
        }
        mods.put("scripts/Club/club.txt", CLUB_STATE);
        let mut child = Command::new("lua5.4")
            .arg(repo().join("phone/host_club.lua"))
            .arg(mods.path("scripts/Club"))
            .arg(repo().join("Club/main.lua"))
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .spawn()
            .expect("lua5.4");
        let stdin = child.stdin.take().unwrap();
        let out = BufReader::new(child.stdout.take().unwrap());
        let mut club = Club { child, stdin, out };
        club.cmd("launch");
        club
    }
    fn cmd(&mut self, c: &str) {
        writeln!(self.stdin, "{c}").unwrap();
        self.stdin.flush().unwrap();
        let mut line = String::new();
        self.out.read_line(&mut line).unwrap();
        assert_eq!(line, "ok\n", "Club driver failed on {c}");
    }
}
impl Drop for Club {
    fn drop(&mut self) {
        let _ = self.child.kill();
        let _ = self.child.wait();
    }
}
fn pending(mods: &Mods) -> u32 {
    let s = mods.get("scripts/Club/club.txt").unwrap();
    s.split(' ').nth(4).unwrap().parse().unwrap()
}
fn ticket(mods: &Mods, action: &str) -> String {
    let view = mods.get("scripts/Club/phone.txt").unwrap();
    view.lines()
        .find_map(|l| l.strip_prefix('!').and_then(|b| b.split_once('|')).map(|b| b.0).filter(|id| id.ends_with(&format!(" {action}"))))
        .unwrap_or_else(|| panic!("no {action} button"))
        .to_string()
}

fn press(rt: &mut Runtime, slot: usize, raws: &[Raw]) -> Step {
    rt.step(Some(slot), raws, false)
}
fn reread(rt: &mut Runtime, slot: usize) {
    assert_eq!(rt.step(Some(slot), &[], true), Step::Draw);
}
fn focus(rt: &Runtime, slot: usize) -> Option<String> {
    let (tabs, nav, _, _) = rt.screen(slot);
    nav.focused_key(&tabs)
}
fn tab(rt: &Runtime, slot: usize) -> String {
    let (tabs, nav, _, _) = rt.screen(slot);
    tabs[nav.tab].name.to_string()
}
fn message(rt: &Runtime, slot: usize) -> String {
    rt.screen(slot).3
}
fn armed(rt: &Runtime, slot: usize) -> Option<String> {
    rt.screen(slot).1.confirm
}

/// The trial Catalogue pairs one Mark button with each species. Entries display alphabetically,
/// so each button must move with its entry (18 Dec: the Hogfish card marked Yellowtail's area).
fn catalogue_buttons_follow_sorted_entries() {
    let body = "@Catalogue\n>Yellowtail Snapper\nrow\n!t area_1|Mark location\n>Hogfish\nrow\n!t area_2|Mark location\n>Bluegill\n!t area_3|Clear area\n";
    let tabs = display(body, 0);
    let names: Vec<_> = tabs[0].entries.iter().map(|e| e.0).collect();
    assert_eq!(names, ["Bluegill", "Hogfish", "Yellowtail Snapper"]);
    let ids: Vec<_> = tabs[0].buttons.iter().map(|b| b.0).collect();
    assert_eq!(ids, ["t area_3", "t area_2", "t area_1"]);
}
pub fn main() {
    renders_club_views();
    club_licence_purchase_is_delivered_once();
    cooler_keeps_focus_and_routes_keep_expand_release();
    claim_pending_blocks_spending_and_never_uses_the_phone();
    failed_write_can_be_retried();
    second_app_cannot_reach_club();
    reserved_folders_aliases_and_traversal();
    v1_registries_keep_production_behaviour();
    missing_and_malformed_files_use_defaults();
    navigation_back_switches_and_suspend();
    catalogue_buttons_follow_sorted_entries();
    renders_trip_views();
    println!("Phone host OK: registry, focus, refresh, suspend, held keys, Club licence, Cooler and claim routing, replay, failed writes and isolation");
}

/// The former render checks, now driven through the host.
fn renders_club_views() {
    let font = Font::from_bytes(include_bytes!("../../phone/DejaVuSans-Bold.ttf").as_slice(), FontSettings::default()).unwrap();
    let mods = Mods::new("render");
    mods.put("scripts/Club/phone.txt", include_str!("../../phone.txt"));
    mods.put("scripts/Club/logbook.txt", include_str!("../../logbook.txt"));
    let (mut rt, _) = mods.runtime();
    let draw = |rt: &Runtime, name: &str| {
        let (tabs, nav, sort, message) = rt.screen(0);
        let frame = render(&font, 0, &rt.titles[0], &tabs, &nav, sort, &message);
        assert_eq!(frame.len(), 432 * 768 * 4);
        fs::write(format!("{name}.bgra"), frame).unwrap();
    };
    assert_eq!(rt.step(Some(0), &[], false), Step::Draw);
    let tabs = view::parse(include_str!("../../phone.txt"));
    assert_eq!(tabs.len(), 5);
    assert_eq!(tab(&rt, 0), "Overview");
    draw(&rt, "home");
    if !tabs[0].buttons.is_empty() {
        press(&mut rt, 0, &A);
        assert!(armed(&rt, 0).is_some());
        press(&mut rt, 0, &B);
        assert!(armed(&rt, 0).is_none());
    }
    press(&mut rt, 0, &RIGHT);
    let species = &tabs[1];
    assert_eq!(species.entries.len(), 35);
    assert_eq!(species.entries.iter().filter(|e| e.0 == "~").count(), 31);
    for n in 0..4 {
        assert_eq!(rt.screen(0).1.item, n);
        press(&mut rt, 0, &A);
        let (shown, nav, _, _) = rt.screen(0);
        assert!(nav.detail);
        let (name, rows) = &shown[1].entries[nav.item];
        if name.starts_with("Stoplight Parrotfish") {
            assert_eq!(rows[1], "1 lb 4 oz");
            assert_eq!(rows[3], "2 lb 5 oz");
        }
        draw(&rt, "detail");
        press(&mut rt, 0, &B);
        assert!(!rt.screen(0).1.detail);
        press(&mut rt, 0, &DOWN);
    }
    assert_eq!(rt.screen(0).1.item, 0);
    for expected in ["Atlantic Spadefish", "Atlantic Spadefish", "Common Snook", "Common Snook"] {
        let (shown, _, _, _) = rt.screen(0);
        assert!(shown[1].entries[0].0.starts_with(expected));
        assert!(shown[1].entries[4..].iter().all(|e| e.0 == "~"));
        draw(&rt, "species");
        press(&mut rt, 0, &X);
    }
    for name in ["Cooler", "Competition", "Quests", "Overview"] {
        press(&mut rt, 0, &RIGHT);
        assert_eq!(tab(&rt, 0), name);
        draw(&rt, name);
    }
    // The saved Cooler view: the first button is disabled, the upgrade arms.
    mods.put("scripts/Club/phone.txt", include_str!("../../cooler.txt"));
    reread(&mut rt, 0);
    press(&mut rt, 0, &RIGHT);
    press(&mut rt, 0, &RIGHT);
    assert_eq!(tab(&rt, 0), "Cooler");
    press(&mut rt, 0, &A);
    assert!(armed(&rt, 0).is_none());
    draw(&rt, "Cooler");
    press(&mut rt, 0, &DOWN);
    press(&mut rt, 0, &A);
    assert!(armed(&rt, 0).unwrap().ends_with(" expand"));
    press(&mut rt, 0, &B);
    assert_eq!(press(&mut rt, 0, &B), Step::Close);
    // Locked rows never open.
    mods.put("scripts/Club/phone.txt", "@Species\n>~\n>~");
    let (mut locked, _) = mods.runtime();
    press(&mut locked, 0, &[]);
    press(&mut locked, 0, &A);
    assert!(!locked.screen(0).1.detail);
    // Catch Log and the P01 demo through the same host.
    press(&mut rt, 1, &[]);
    let (tabs, nav, sort, msg) = rt.screen(1);
    assert_eq!(render(&font, 1, &rt.titles[1], &tabs, &nav, sort, &msg).len(), 432 * 768 * 4);
    mods.registry(&sdk_fixture("registry/demo-only.txt"));
    mods.put("scripts/TideBoard/view.txt", &sdk_fixture("views/tideboard.txt"));
    let (mut demo, _) = mods.runtime();
    assert_eq!(demo.titles, ["Tide Board".to_string(), "Fishing Club".to_string()]);
    press(&mut demo, 0, &[]);
    for name in ["demo-tides", "demo-spots", "demo-board"] {
        let (tabs, nav, sort, msg) = demo.screen(0);
        fs::write(format!("{name}.bgra"), render(&font, 1, &demo.titles[0], &tabs, &nav, sort, &msg)).unwrap();
        press(&mut demo, 0, &RIGHT);
    }
    assert_eq!(tab(&demo, 0), "Tides");
}

/// Licence purchase: two separate presses, one delivery, Lua applies it once.
fn club_licence_purchase_is_delivered_once() {
    let mods = Mods::new("licence");
    let mut club = Club::start(&mods);
    let (mut rt, notes) = mods.runtime();
    assert!(notes.iter().any(|n| n == "phone apps: format 1 (no phone-apps.txt), tiles 1 club (actions), 2 catch_log"), "{notes:?}");
    assert_eq!(rt.titles, ["Fishing Club".to_string(), "Catch Log".to_string()]);
    let tier1 = ticket(&mods, "tier1");
    // The A that opened the tile is held: it neither arms nor repeats into a confirmation.
    rt.step(Some(0), &[Raw::Click(true)], false);
    press(&mut rt, 0, &[Raw::Click(true)]);
    assert!(armed(&rt, 0).is_none(), "held A arms nothing");
    press(&mut rt, 0, &[Raw::Click(false)]);
    assert_eq!(focus(&rt, 0), Some(tier1.clone()));
    // Holding A after arming never confirms, from the pad or the keyboard.
    press(&mut rt, 0, &[Raw::Click(true)]);
    assert_eq!(armed(&rt, 0), Some(tier1.clone()));
    press(&mut rt, 0, &[Raw::Click(true), Raw::Click(true)]);
    press(&mut rt, 0, &[Raw::Click(false)]);
    press(&mut rt, 0, &B);
    assert!(armed(&rt, 0).is_none(), "B cancels");
    press(&mut rt, 0, &[Raw::Key(13, true)]);
    assert_eq!(armed(&rt, 0), Some(tier1.clone()));
    press(&mut rt, 0, &[Raw::Key(13, true), Raw::Key(13, true)]);
    assert!(mods.requests().is_empty());
    press(&mut rt, 0, &[Raw::Key(13, false)]);
    press(&mut rt, 0, &A);
    assert_eq!(mods.requests(), [("Club".to_string(), tier1.clone())]);
    assert_eq!(message(&rt, 0), "Request sent");
    assert!(rt.notes.iter().any(|n| n == "club: request written to Club/action.txt"));
    // Before Lua answers, the same ticket is never written again.
    fs::rename(mods.path("scripts/Club/action.txt"), mods.path("scripts/Club/action.sent")).unwrap();
    press(&mut rt, 0, &A);
    press(&mut rt, 0, &A);
    assert_eq!(message(&rt, 0), "Already sent");
    reread(&mut rt, 0);
    press(&mut rt, 0, &A);
    press(&mut rt, 0, &A);
    assert!(mods.requests().is_empty(), "no duplicate delivery");
    fs::rename(mods.path("scripts/Club/action.sent"), mods.path("scripts/Club/action.txt")).unwrap();
    club.cmd("tick");
    assert_eq!(pending(&mods), 270);
    assert!(mods.get("scripts/Club/club.txt").unwrap().contains("\nmember 1 "));
    // The stale request stays in action.txt. Lua replaced the ticket, so it pays once.
    club.cmd("tick");
    club.cmd("tick");
    assert_eq!(pending(&mods), 270);
    reread(&mut rt, 0);
    assert!(!mods.get("scripts/Club/phone.txt").unwrap().contains(" tier1|"));
    assert!(armed(&rt, 0).is_none());
}

/// Cooler: focus follows the action across ticket changes and every request lands once.
fn cooler_keeps_focus_and_routes_keep_expand_release() {
    let mods = Mods::new("cooler");
    let mut club = Club::start(&mods);
    let (mut rt, _) = mods.runtime();
    press(&mut rt, 0, &[]);
    press(&mut rt, 0, &A);
    press(&mut rt, 0, &A);
    club.cmd("tick"); // Shore licence bought, $270 left.
    club.cmd(&format!("catch {SNOOK}"));
    reread(&mut rt, 0);
    press(&mut rt, 0, &RIGHT);
    press(&mut rt, 0, &RIGHT);
    assert_eq!(tab(&rt, 0), "Cooler");
    assert_eq!(focus(&rt, 0), Some(ticket(&mods, "keep")));
    press(&mut rt, 0, &DOWN);
    let expand = ticket(&mods, "expand");
    assert_eq!(focus(&rt, 0), Some(expand.clone()));
    press(&mut rt, 0, &A);
    assert_eq!(armed(&rt, 0), Some(expand.clone()));
    // A new catch replaces the ticket while the upgrade is armed.
    club.cmd(&format!("catch {SPADEFISH}"));
    reread(&mut rt, 0);
    let expand2 = ticket(&mods, "expand");
    assert_ne!(expand, expand2);
    assert_eq!(focus(&rt, 0), Some(expand2.clone()), "focus stays on the upgrade");
    assert!(armed(&rt, 0).is_none(), "a replaced ticket needs two fresh presses");
    let before = mods.requests();
    press(&mut rt, 0, &A);
    assert_eq!(mods.requests(), before, "one press after a refresh sends nothing");
    press(&mut rt, 0, &A);
    assert_eq!(mods.get("scripts/Club/action.txt"), Some(expand2.clone()));
    club.cmd("tick");
    assert!(mods.get("scripts/Club/club.txt").unwrap().contains("\ncapacity 9\n"));
    assert_eq!(pending(&mods), 170);
    // The next upgrade costs $200: disabled, never arms. Focus stays in place.
    reread(&mut rt, 0);
    assert!(mods.get("scripts/Club/phone.txt").unwrap().contains("!|Upgrade to 12 slots   $200   /   Need credit"));
    assert_eq!(rt.screen(0).1.item, 1);
    press(&mut rt, 0, &A);
    assert!(armed(&rt, 0).is_none());
    // Keep the Spadefish.
    press(&mut rt, 0, &UP);
    let keep = ticket(&mods, "keep");
    assert_eq!(focus(&rt, 0), Some(keep.clone()));
    press(&mut rt, 0, &A);
    press(&mut rt, 0, &A);
    assert_eq!(mods.get("scripts/Club/action.txt"), Some(keep.clone()));
    club.cmd("tick");
    let state = mods.get("scripts/Club/club.txt").unwrap();
    assert_eq!(state.matches("\nkept ").count(), 1);
    assert!(state.contains(&format!("\nkept {SPADEFISH} 24 1")));
    // The host has not re-read yet and still shows the old keep. It is not sent again.
    press(&mut rt, 0, &A);
    press(&mut rt, 0, &A);
    assert_eq!(message(&rt, 0), "Already sent");
    club.cmd("tick");
    assert_eq!(mods.get("scripts/Club/club.txt").unwrap().matches("\nkept ").count(), 1);
    // After the refresh the keep row is gone and Discard appears below the upgrade.
    reread(&mut rt, 0);
    let release = ticket(&mods, "release");
    press(&mut rt, 0, &DOWN);
    assert_eq!(focus(&rt, 0), Some(release.clone()));
    press(&mut rt, 0, &A);
    press(&mut rt, 0, &A);
    club.cmd("tick");
    assert!(!mods.get("scripts/Club/club.txt").unwrap().contains("\nkept "));
    assert!(mods.get("scripts/Club/phone.txt").unwrap().contains("STORED   /   0 OF 9"));
}

/// A wallet claim runs from ViceMenu. While it is pending the phone cannot spend credit.
fn claim_pending_blocks_spending_and_never_uses_the_phone() {
    let mods = Mods::new("claim");
    let mut club = Club::start(&mods);
    club.cmd(&format!("catch {SNOOK}"));
    let (mut rt, _) = mods.runtime();
    press(&mut rt, 0, &[]);
    let view = mods.get("scripts/Club/phone.txt").unwrap();
    assert!(view.contains(" tier1|") && view.contains(" expand|"));
    assert!(!view.contains(" claim"), "claims have no phone button");
    club.cmd("claim");
    assert!(mods.get("scripts/Club/club.txt").unwrap().contains("\nclaim 999 1 "));
    reread(&mut rt, 0);
    let view = mods.get("scripts/Club/phone.txt").unwrap();
    assert!(!view.contains(" tier1|"), "no licence purchase while a claim is pending");
    assert!(view.contains("!|Upgrade to 9 slots   $100   /   Claim pending"));
    press(&mut rt, 0, &RIGHT);
    press(&mut rt, 0, &RIGHT);
    assert_eq!(tab(&rt, 0), "Cooler");
    for _ in 0..2 {
        press(&mut rt, 0, &A);
        press(&mut rt, 0, &DOWN);
    }
    assert!(armed(&rt, 0).is_none());
    assert!(mods.requests().is_empty(), "disabled rows send nothing");
    club.cmd("pay");
    assert_eq!(pending(&mods), 0);
    assert!(mods.get("scripts/Club/club.txt").unwrap().contains("\nidle\n"));
    reread(&mut rt, 0);
    assert!(mods.get("scripts/Club/phone.txt").unwrap().contains("!|Upgrade to 9 slots   $100   /   Need credit"));
    assert!(mods.requests().is_empty());
}

/// A failed write is reported, not remembered, and can be retried with two fresh presses.
fn failed_write_can_be_retried() {
    let mods = Mods::new("failed-write");
    let mut club = Club::start(&mods);
    let (mut rt, _) = mods.runtime();
    let tier1 = ticket(&mods, "tier1");
    fs::create_dir(mods.path("scripts/Club/action.txt")).unwrap();
    press(&mut rt, 0, &[]);
    press(&mut rt, 0, &A);
    press(&mut rt, 0, &A);
    assert_eq!(message(&rt, 0), "Write failed");
    assert!(rt.notes.iter().any(|n| n.starts_with("club: request to Club/action.txt failed")));
    club.cmd("tick");
    assert_eq!(pending(&mods), 345);
    fs::remove_dir(mods.path("scripts/Club/action.txt")).unwrap();
    press(&mut rt, 0, &A);
    assert!(mods.requests().is_empty(), "retry needs two presses");
    press(&mut rt, 0, &A);
    assert_eq!(message(&rt, 0), "Request sent");
    assert_eq!(mods.get("scripts/Club/action.txt"), Some(tier1));
    club.cmd("tick");
    assert_eq!(pending(&mods), 270);
}

/// A second app registered with actions copies live Club tickets. Nothing reaches Club.
fn second_app_cannot_reach_club() {
    let mods = Mods::new("isolation");
    let mut club = Club::start(&mods);
    mods.registry(&sdk_fixture("registry/hijack.txt"));
    let copied: String = mods
        .get("scripts/Club/phone.txt")
        .unwrap()
        .lines()
        .filter(|l| l.starts_with('!'))
        .chain(["!../Club/action.txt|Escape attempt", "!Club/action.txt|Path attempt"])
        .map(|l| format!("{l}\n"))
        .collect();
    mods.put("scripts/TideBoard/view.txt", &format!("@Board\n{copied}"));
    let (mut rt, notes) = mods.runtime();
    for expected in ["line 4: ReservedFolder", "line 5: ReservedId", "line 6: BadPath"] {
        assert!(notes.iter().any(|n| n.ends_with(expected)), "{expected}: {notes:?}");
    }
    assert_eq!(rt.titles, ["Fishing Club".to_string(), "Tide Board".to_string()]);
    press(&mut rt, 1, &[]);
    // Its own folder only: the copied licence ticket lands in TideBoard/action.txt.
    press(&mut rt, 1, &A);
    press(&mut rt, 1, &A);
    let tier1 = ticket(&mods, "tier1");
    assert_eq!(mods.requests(), [("TideBoard".to_string(), tier1)]);
    // Path-like ids are refused outright.
    for _ in 0..2 {
        press(&mut rt, 1, &DOWN);
    }
    let len = mods.get("scripts/TideBoard/view.txt").unwrap().lines().count();
    for _ in 3..len {
        press(&mut rt, 1, &A);
        press(&mut rt, 1, &A);
        press(&mut rt, 1, &DOWN);
    }
    assert!(rt.notes.iter().any(|n| n == "tideboard: request refused (BadId)"));
    for _ in 0..3 {
        club.cmd("tick");
    }
    assert_eq!(pending(&mods), 345, "Club ignored the copied tickets");
    assert!(mods.get("scripts/Club/action.txt").is_none());
    // Switching to the real Club still works.
    press(&mut rt, 0, &[]);
    press(&mut rt, 0, &A);
    press(&mut rt, 0, &A);
    club.cmd("tick");
    assert_eq!(pending(&mods), 270);
}

/// Reserved folder, case aliases and traversal: read-only or refused, no file written.
fn reserved_folders_aliases_and_traversal() {
    let mods = Mods::new("reserved");
    mods.put("scripts/Club/phone.txt", &sdk_fixture("views/club.txt"));
    mods.put("scripts/CLUB/PHONE.txt", &sdk_fixture("views/club.txt"));
    mods.put("scripts/Club/deals.txt", &sdk_fixture("views/club.txt"));
    mods.put("scripts/Club/PHONE.txt", &sdk_fixture("views/club.txt"));
    mods.put("scripts/CLUB/phone.txt", &sdk_fixture("views/club.txt"));
    let read_only = |registry: &str, slot: usize, title: &str| {
        mods.registry(registry);
        let (mut rt, notes) = mods.runtime();
        assert_eq!(rt.titles[slot], title, "{notes:?}");
        press(&mut rt, slot, &[]);
        press(&mut rt, slot, &A);
        press(&mut rt, slot, &A);
        assert_eq!(message(&rt, slot), "Read-only app", "{registry}");
        assert!(mods.requests().is_empty(), "{registry}");
        notes
    };
    let notes = read_only("#phone-apps 2\nid=deals|title=Club Deals|dir=Club|view=deals.txt|actions=1\n", 0, "Club Deals");
    assert!(notes.iter().any(|n| n.ends_with("line 2: ReservedFolder")));
    read_only("#phone-apps 2\nid=alias|title=Alias|dir=CLUB|view=PHONE.txt|actions=1\n", 0, "Alias");
    read_only("#phone-apps 2\nid=x|title=Mirror|dir=Club|view=phone.txt|actions=1\n", 0, "Mirror");
    read_only("club|Club|PHONE.txt\n", 0, "club");
    read_only("Alias|CLUB|phone.txt\n", 0, "Alias");
    // A mirror of the bound view takes it, so no default Club tile is added.
    mods.registry("#phone-apps 2\nid=x|title=Mirror|dir=Club|view=phone.txt|actions=1\n");
    assert_eq!(mods.runtime().0.titles, ["Mirror".to_string(), "Catch Log".to_string()]);
    // Traversal is refused and the defaults stay in charge.
    for registry in ["#phone-apps 2\nid=dots|title=Dots|dir=..|view=phone.txt|actions=1\n", "Dots|..|phone.txt\n", "Dots|Club|../phone.txt\n"] {
        mods.registry(registry);
        let (rt, notes) = mods.runtime();
        assert_eq!(rt.titles, ["Fishing Club".to_string(), "Catch Log".to_string()], "{registry}");
        assert!(notes.iter().any(|n| n.ends_with("BadPath") || n.ends_with("DefaultUsed")), "{notes:?}");
    }
    assert!(write_action(&mods.path("scripts"), "../Club/action.txt", "r1-10-1 licence").is_err());
    assert!(write_action(&mods.path("scripts"), "Club/phone.txt", "r1-10-1 licence").is_err());
    assert!(write_action(&mods.path("scripts"), "Club/action.txt", "x\ny").is_err());
    assert!(mods.requests().is_empty());
}

/// v1 files: line n is tile n, the exact Club path keeps actions, only one tile owns them.
fn v1_registries_keep_production_behaviour() {
    let mods = Mods::new("v1");
    mods.put("scripts/Club/phone.txt", &sdk_fixture("views/club.txt"));
    mods.put("scripts/TideBoard/view.txt", &sdk_fixture("views/tideboard.txt"));
    let send = |registry: &str, slot: usize| {
        let _ = fs::remove_file(mods.path("scripts/Club/action.txt"));
        mods.registry(registry);
        let (mut rt, _) = mods.runtime();
        press(&mut rt, slot, &[]);
        press(&mut rt, slot, &A);
        press(&mut rt, slot, &A);
        (rt.titles.clone(), mods.get("scripts/Club/action.txt"))
    };
    let (titles, sent) = send(&sdk_fixture("registry/v1.txt"), 0);
    assert_eq!(titles, ["Fishing Club".to_string(), "Tide Board".to_string()]);
    assert_eq!(sent.as_deref(), Some("r1-10-1 licence"));
    // A renamed title keeps the binding, also on tile two.
    assert_eq!(send("My Club|Club|phone.txt\n", 0), (["My Club".into(), "Catch Log".into()], Some("r1-10-1 licence".into())));
    assert_eq!(send("Tide Board|TideBoard|view.txt\nClub|Club|phone.txt\n", 1).1.as_deref(), Some("r1-10-1 licence"));
    // Both tiles on the bound view: only the first writes.
    let both = "Fishing Club|Club|phone.txt\nFishing Club|Club|phone.txt\n";
    assert_eq!(send(both, 1).1, None);
    assert_eq!(send(both, 0).1.as_deref(), Some("r1-10-1 licence"));
    // A BOM and CRLF are accepted.
    assert_eq!(send("\u{feff}Tide Board|TideBoard|view.txt\r\nFishing Club|Club|phone.txt\r\n", 0).0, ["Tide Board".to_string(), "Fishing Club".to_string()]);
}

/// Absent, oversized, future and malformed registries, missing views and an empty tile.
fn missing_and_malformed_files_use_defaults() {
    let mods = Mods::new("missing");
    let defaults = ["Fishing Club".to_string(), "Catch Log".to_string()];
    let (mut rt, _) = mods.runtime();
    assert_eq!(rt.titles, defaults);
    press(&mut rt, 0, &[]);
    assert_eq!(rt.bodies[0], WAITING);
    press(&mut rt, 0, &A);
    press(&mut rt, 0, &A);
    assert!(mods.requests().is_empty());
    for (registry, problem) in [
        (sdk_fixture("registry/future.txt"), "line 1: UnsupportedVersion"),
        ("#phone-apps two\n".into(), "line 1: BadHeader"),
        (format!("#phone-apps 2\n{}", "#".repeat(5000)), "line 0: TooLarge"),
    ] {
        mods.registry(&registry);
        let (rt, notes) = mods.runtime();
        assert_eq!(rt.titles, defaults);
        assert!(notes.iter().any(|n| n.ends_with(problem)), "{notes:?}");
    }
    fs::write(mods.path("phone-apps.txt"), b"\xff\xfe|Club|phone.txt").unwrap();
    assert!(mods.runtime().1.iter().any(|n| n.ends_with("line 0: NotUtf8")));
    mods.registry(&sdk_fixture("registry/malformed.txt"));
    let (rt, notes) = mods.runtime();
    assert_eq!(rt.titles, ["Tide Board".to_string(), "Fishing Club".to_string()]);
    assert!(notes.iter().filter(|n| n.contains(": ")).count() >= 9, "{notes:?}");
    // A registered app with no view yet.
    let (mut rt, _) = mods.runtime();
    press(&mut rt, 0, &[]);
    assert_eq!(rt.bodies[0], WAITING);
    mods.put("scripts/TideBoard/view.txt", &sdk_fixture("views/tideboard.txt"));
    reread(&mut rt, 0);
    assert_eq!(tab(&rt, 0), "Tides");
    // Every default clashes: one tile stays empty and B still closes it.
    mods.registry("#phone-apps 2\nid=catch_log|title=Log|dir=Club|view=phone.txt\n");
    let (mut rt, notes) = mods.runtime();
    assert!(notes.iter().any(|n| n.ends_with("tiles 1 catch_log, 2 empty")), "{notes:?}");
    assert_eq!(rt.titles[1], EMPTY_TITLE);
    press(&mut rt, 1, &[]);
    assert_eq!(rt.bodies[1], EMPTY_VIEW);
    assert_eq!(press(&mut rt, 1, &A), Step::Draw);
    assert_eq!(press(&mut rt, 1, &B), Step::Close);
}

/// Back order, app switches, suspend, keyed focus on reopen and refresh.
fn navigation_back_switches_and_suspend() {
    let mods = Mods::new("navigation");
    let mut club = Club::start(&mods);
    let (mut rt, _) = mods.runtime();
    assert_eq!(rt.step(None, &A, false), Step::Idle);
    press(&mut rt, 0, &[]);
    press(&mut rt, 0, &RIGHT);
    assert_eq!(focus(&rt, 0).as_deref(), Some("Atlantic Spadefish"));
    press(&mut rt, 0, &DOWN);
    assert_eq!(focus(&rt, 0).as_deref(), Some("Atlantic Spanish Mackerel"));
    press(&mut rt, 0, &A);
    assert!(rt.screen(0).1.detail);
    // B leaves the detail on the entry shown, then closes.
    press(&mut rt, 0, &DOWN);
    press(&mut rt, 0, &B);
    assert_eq!(focus(&rt, 0).as_deref(), Some("Common Snook"));
    assert_eq!(press(&mut rt, 0, &B), Step::Close);
    assert_eq!(rt.step(None, &DOWN, false), Step::Idle);
    // A new species moves Common Snook down while the phone is away. Reopen follows it.
    assert_eq!(rt.screen(0).1.item, 2);
    club.cmd("catch 7EFE132328B8A025");
    press(&mut rt, 0, &[]);
    assert_eq!(tab(&rt, 0), "Species");
    assert_eq!(focus(&rt, 0).as_deref(), Some("Common Snook"));
    assert_eq!(rt.screen(0).1.item, 3);
    assert!(!rt.screen(0).1.detail);
    // X sorts by latest catch and starts at the top.
    press(&mut rt, 0, &X);
    assert_eq!(rt.screen(0).2, 1);
    assert_eq!(focus(&rt, 0).as_deref(), Some("Bluegill"));
    // Left returns to the remembered Overview button. Arm it, then switch apps.
    press(&mut rt, 0, &LEFT);
    let tier1 = ticket(&mods, "tier1");
    assert_eq!(focus(&rt, 0), Some(tier1.clone()));
    press(&mut rt, 0, &A);
    assert_eq!(armed(&rt, 0), Some(tier1.clone()));
    assert_eq!(press(&mut rt, 1, &A), Step::Draw);
    assert_eq!(rt.host.captured(), Some(1), "the switch suspended the Club tile");
    assert_eq!(tab(&rt, 1), "", "Catch Log is a single sheet");
    press(&mut rt, 1, &A);
    // Back to Club: the confirmation did not survive the switch.
    press(&mut rt, 0, &[]);
    assert!(armed(&rt, 0).is_none());
    press(&mut rt, 0, &A);
    assert!(mods.requests().is_empty());
    // Game closes the phone while armed: suspended, then one A on reopen only arms.
    assert_eq!(rt.step(None, &[], false), Step::Idle);
    assert_eq!(rt.host.captured(), None, "input passes through while suspended");
    press(&mut rt, 0, &[]);
    press(&mut rt, 0, &A);
    assert!(mods.requests().is_empty());
    press(&mut rt, 0, &A);
    assert_eq!(mods.requests(), [("Club".to_string(), tier1)]);
}

/// LOOP2: the trip phone written by capabilities/trip/test.sh at four points of the career replay.
/// Every tab and every catalogue detail renders, nothing falls off the bottom of a card, no line is
/// cut at 48 characters and no text shrinks below 62 % of its design size on the 432x768 phone.
fn renders_trip_views() {
    // Card-format trip phone: every tab is a list of cards, every card opens into a page.
    // Snapshots come from capabilities/trip/test.sh (.build/trip-phone) and, for the owner's
    // preview, from capabilities/trip/preview.sh (.build/trip-preview, private data, not in Git).
    let mut checked = 0;
    for (sub, logbook) in [("trip-phone", false), ("trip-preview", true)] {
        let dir = repo().join(".build").join(sub);
        let Ok(list) = fs::read_dir(&dir) else {
            println!("{sub} snapshots missing");
            continue;
        };
        let out = repo().join(".build").join(format!("{sub}-frames"));
        let _ = fs::remove_dir_all(&out);
        fs::create_dir_all(&out).unwrap();
        let font = Font::from_bytes(include_bytes!("../../phone/DejaVuSans-Bold.ttf").as_slice(), FontSettings::default()).unwrap();
        let scale = |text: &str, size: f32, limit: f32| -> f32 {
            let w: f32 = text.chars().map(|c| font.metrics(c, size).advance_width).sum();
            if w > limit { limit / w } else { 1.0 }
        };
        let check = |what: &str, text: &str, size: f32, limit: f32| {
            assert!(text.chars().count() <= cards::MAX_CHARS, "{what}: cut at {} chars: {text}", cards::MAX_CHARS);
            let s = scale(text, size, limit);
            assert!(s >= 0.62, "{what}: shrinks to {:.0}%: {text}", s * 100.0);
        };
        let mut names: Vec<_> = list.flatten().map(|e| e.path()).filter(|p| p.extension().is_some_and(|x| x == "txt")).collect();
        names.sort();
        for path in names {
            let body = fs::read_to_string(&path).unwrap();
            assert!(body.len() <= view::MAX_BYTES, "{}: {} bytes", path.display(), body.len());
            let snap = path.file_stem().unwrap().to_string_lossy().to_string();
            let is_log = snap.starts_with("log");
            let tabs = view::parse(&body);
            let tabnames: Vec<_> = tabs.iter().map(|t| t.name).collect();
            if is_log {
                assert!(logbook, "{snap}");
                assert_eq!(tabnames, ["Species", "Recent"], "{snap}");
            } else {
                assert_eq!(tabnames, ["Overview", "Orders", "Cooler", "Licence", "Catalogue"], "{snap}");
            }
            for t in &tabs {
                assert!(!t.cards.is_empty(), "{snap}/{}: no cards", t.name);
                assert!(t.buttons.is_empty() && t.entries.is_empty(), "{snap}/{}: bottom buttons or entries left", t.name);
                for c in &t.cards {
                    let what = format!("{snap}/{}/{}", t.name, c.title);
                    let bw = if c.badge.is_empty() { 0.0 } else { font_width(&font, c.badge, 18.).min(150.) + 16. };
                    check(&what, c.title, 20., 350. - bw);
                    check(&what, c.badge, 18., 150.);
                    assert!(c.face.len() <= if c.style.starts_with("pass") { 2 } else { 3 }, "{what}: {} face lines", c.face.len());
                    for f in &c.face {
                        let (l, r) = f.split_once('|').unwrap_or((f, ""));
                        check(&what, l, 15., 370. - font_width(&font, r, 15.).min(222.) - 12.);
                        check(&what, r, 15., 222.);
                    }
                    let room = cards::body_bottom(c.action_count()) - cards::PAGE_TOP;
                    assert!(cards::body_height(c) <= room, "{what}: page needs {} px, {room} fit", cards::body_height(c));
                    for r in c.rows.iter().filter(|r| !r.starts_with('%')) {
                        match r.strip_prefix("# ") {
                            Some(h) => check(&what, h, 13., 392.),
                            None => {
                                let (l, v) = r.split_once('|').unwrap_or((r, ""));
                                check(&what, l, 16., 392. - font_width(&font, v, 17.).min(250.) - 14.);
                                check(&what, v, 17., 250.);
                            }
                        }
                    }
                    for b in &c.buttons {
                        let (l, reason) = b.label.split_once('|').unwrap_or((b.label, ""));
                        check(&format!("{what} action"), l, 18., if b.id.is_empty() { 300. - font_width(&font, reason, 13.).min(170.) } else { 340. });
                        check(&format!("{what} action"), reason, 13., 170.);
                    }
                }
            }
            // Drive the real host through every tab and every card page, rendering each frame.
            let mods = Mods::new(&format!("{sub}-{snap}"));
            let file = if is_log { "scripts/Club/logbook.txt" } else { "scripts/Club/phone.txt" };
            mods.put(file, &body);
            let (mut rt, _) = mods.runtime();
            // Private portraits rendered for the owner's preview (capabilities/trip/preview.sh).
            cards::portraits(dir.join("portraits"));
            let slot = if is_log { 1 } else { 0 };
            assert_eq!(rt.step(Some(slot), &[], false), Step::Draw);
            for n in 0..tabs.len() {
                assert_eq!(tab(&rt, slot), tabnames[n]);
                let frame = |rt: &Runtime| {
                    let (shown, nav, sort, msg) = rt.screen(slot);
                    let f = render(&font, slot, &rt.titles[slot], &shown, &nav, sort, &msg);
                    assert_eq!(f.len(), 432 * 768 * 4);
                    f
                };
                fs::write(out.join(format!("{snap}-{n}-{}.bgra", tabnames[n])), frame(&rt)).unwrap();
                let cards = tabs[n].cards.len();
                for k in 0..cards {
                    let c = &tabs[n].cards[k];
                    press(&mut rt, slot, &A);
                    let open = rt.screen(slot).1.detail;
                    assert_eq!(open, !c.locked(), "{snap}/{}/{}", tabnames[n], c.title);
                    // Long lists: render pages of the first cards and a few more, not all 35.
                    if open && (k < 8 || k % 6 == 0) {
                        fs::write(out.join(format!("{snap}-{n}-{}-{k:02}.bgra", tabnames[n])), frame(&rt)).unwrap();
                    }
                    // A map page opens its map full screen with the first action and picks spots.
                    if open && c.has_map() && rt.screen(slot).1.action == 0 && (k < 4 || k % 9 == 0) {
                        press(&mut rt, slot, &A);
                        assert!(rt.screen(slot).1.map.is_some(), "{snap}/{}/{}: map did not open", tabnames[n], c.title);
                        if c.spots().len() > 1 {
                            press(&mut rt, slot, &DOWN);
                        }
                        fs::write(out.join(format!("{snap}-{n}-{}-{k:02}-map.bgra", tabnames[n])), frame(&rt)).unwrap();
                        press(&mut rt, slot, &B);
                        assert!(rt.screen(slot).1.map.is_none());
                    }
                    if open {
                        press(&mut rt, slot, &B);
                    }
                    press(&mut rt, slot, &DOWN);
                    if k == 9 && cards > 12 {
                        fs::write(out.join(format!("{snap}-{n}-{}-scrolled.bgra", tabnames[n])), frame(&rt)).unwrap();
                    }
                }
                press(&mut rt, slot, &RIGHT);
                checked += 1;
            }
            // No debug control is reachable from the player phone.
            for bad in ["fast", "Sonar", "Squalo", "Spawn", "Borrow", "recover"] {
                assert!(!body.contains(bad), "{snap}: debug control {bad}");
            }
        }
    }
    assert!(checked >= 20, "trip snapshots expected");
}
fn font_width(font: &Font, text: &str, size: f32) -> f32 {
    text.chars().map(|c| font.metrics(c, size).advance_width).sum()
}
