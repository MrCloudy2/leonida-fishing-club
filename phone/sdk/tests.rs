// SPDX-License-Identifier: GPL-3.0-only
// P01 offline tests: rustc --edition 2024 --test tests.rs. Synthetic fixtures only.
#[path = "lib.rs"]
#[allow(dead_code)]
mod sdk;

use sdk::host::{Event, Host, Refusal};
use sdk::invite::{Effect, Envelope, Invitation, Landing, Reason, Signal, Source};
use sdk::registry::{self, Legacy, Problem};
use sdk::view;
use sdk::{Input, Key};

/// The production defaults live in the host build. The SDK only sees them here.
const LEGACY: Legacy = Legacy {
    slots: ["Fishing Club|Club|phone.txt", "Catch Log|Club|logbook.txt"],
    ids: ["club", "catch_log"],
    bindings: &[("club", "Club/phone.txt")],
};

fn fixture(name: &str) -> String {
    let dir = std::path::Path::new(env!("SDK_FIXTURES"));
    std::fs::read_to_string(dir.join(name)).unwrap_or_else(|e| panic!("{name}: {e}"))
}

fn reg(name: &str) -> registry::Registry {
    registry::parse(Some(fixture(&format!("registry/{name}")).as_bytes()), &LEGACY)
}

fn problems(r: &registry::Registry) -> Vec<(usize, Problem)> {
    r.diagnostics.iter().map(|d| (d.line, d.problem)).collect()
}

fn press(k: Key) -> Input {
    Input::press(k)
}

// ---------------------------------------------------------------- registry

#[test]
fn sdk_has_no_app_specific_names() {
    let src = include_str!("lib.rs");
    for word in ["Club", "Catch Log", "phone.txt", "logbook", "Species", "Overview", "Cooler"] {
        assert!(!src.contains(word), "lib.rs names {word}");
    }
}

#[test]
fn absent_file_uses_host_defaults() {
    let r = registry::parse(None, &LEGACY);
    assert_eq!(r.version, 1);
    assert_eq!(r.tile(0).unwrap().id, "club");
    assert!(r.tile(0).unwrap().actions);
    assert!(!r.tile(1).unwrap().actions);
    assert!(r.diagnostics.is_empty());
}

#[test]
fn demo_registers_without_app_specific_code() {
    let r = reg("demo-only.txt");
    assert_eq!(r.version, 2);
    let demo = r.tile(0).unwrap();
    assert_eq!((demo.id.as_str(), demo.title.as_str()), ("tideboard", "Tide Board"));
    assert_eq!(demo.view_path(), "TideBoard/view.txt");
    assert!(!demo.actions);
    // Free second tile falls back to the first host default.
    assert_eq!(r.tile(1).unwrap().id, "club");
    assert!(r.diagnostics.is_empty());
    let r = reg("v2.txt");
    assert_eq!(r.tile(0).unwrap().id, "club");
    assert_eq!(r.tile(1).unwrap().id, "tideboard");
}

#[test]
fn v1_keeps_production_semantics() {
    let r = reg("v1.txt");
    assert_eq!(r.version, 1);
    assert_eq!(r.tile(0).unwrap().id, "club");
    assert!(r.tile(0).unwrap().actions);
    let second = r.tile(1).unwrap();
    assert_eq!(second.view_path(), "TideBoard/view.txt");
    assert!(!second.actions, "v1 grants actions only to the host's action views");
    // Invalid v1 line: that slot alone falls back, like apps.rs.
    let r = registry::parse(Some(b"Fishing Club|Club|phone.txt\nBad|../x|y.txt\n"), &LEGACY);
    assert_eq!(r.tile(1).unwrap().id, "catch_log");
    assert_eq!(problems(&r), vec![(2, Problem::DefaultUsed)]);
    // CRLF and BOM.
    let r = registry::parse(Some("\u{feff}Tide Board|TideBoard|view.txt\r\n".as_bytes()), &LEGACY);
    assert_eq!(r.tile(0).unwrap().view_path(), "TideBoard/view.txt");
    assert_eq!(r.tile(1).unwrap().id, "catch_log");
}

#[test]
fn duplicate_ids_and_views_first_wins() {
    let r = reg("duplicates.txt");
    assert_eq!(problems(&r), vec![(3, Problem::DuplicateId), (4, Problem::DuplicateView)]);
    assert_eq!(r.apps.len(), 2);
    assert_eq!(r.tile(0).unwrap().title, "Tide Board");
    assert_eq!(r.tile(1).unwrap().id, "club");
}

#[test]
fn malformed_entries_are_skipped_individually() {
    let r = reg("malformed.txt");
    assert_eq!(
        problems(&r),
        vec![
            (2, Problem::Malformed),
            (3, Problem::UnknownKey),
            (4, Problem::RepeatedKey),
            (5, Problem::MissingKey),
            (6, Problem::BadId),
            (7, Problem::BadTitle),
            (8, Problem::BadPath),
            (9, Problem::BadPath),
            (10, Problem::BadFlag),
        ]
    );
    assert_eq!(r.tile(0).unwrap().id, "tideboard");
    assert_eq!(r.tile(1).unwrap().id, "club");
}

#[test]
fn malformed_files_fall_back_whole() {
    let r = reg("future.txt");
    assert_eq!(problems(&r), vec![(1, Problem::UnsupportedVersion)]);
    assert_eq!(r.tile(0).unwrap().id, "club");
    let r = registry::parse(Some(b"#phone-apps two\n"), &LEGACY);
    assert_eq!(problems(&r), vec![(1, Problem::BadHeader)]);
    let r = registry::parse(Some(&[0xff, 0xfe, b'x']), &LEGACY);
    assert_eq!(problems(&r), vec![(0, Problem::NotUtf8)]);
    let big = vec![b'#'; registry::MAX_BYTES + 1];
    let r = registry::parse(Some(&big), &LEGACY);
    assert_eq!(problems(&r), vec![(0, Problem::TooLarge)]);
    // Empty v2: both tiles from defaults.
    let r = registry::parse(Some(b"#phone-apps 2\n"), &LEGACY);
    assert_eq!(r.tiles.len(), 2);
    assert_eq!(r.tile(1).unwrap().id, "catch_log");
}

#[test]
fn capacity_and_tiles() {
    let mut text = String::from("#phone-apps 2\n");
    for i in 0..10 {
        text += &format!("id=app{i}|title=App {i}|dir=App{i}|view=view.txt\n");
    }
    let r = registry::parse(Some(text.as_bytes()), &LEGACY);
    assert_eq!(r.apps.len(), registry::MAX_APPS);
    assert_eq!(r.tiles, vec![0, 1]);
    let p = problems(&r);
    assert_eq!(p.iter().filter(|x| x.1 == Problem::NoTile).count(), 6);
    assert_eq!(p.iter().filter(|x| x.1 == Problem::OverCapacity).count(), 2);
}

#[test]
fn hijack_attempts_get_no_club_actions() {
    let r = reg("hijack.txt");
    assert_eq!(
        problems(&r),
        vec![(4, Problem::ReservedFolder), (4, Problem::NoTile), (5, Problem::ReservedId), (6, Problem::BadPath)]
    );
    let deals = r.by_id("deals").unwrap();
    assert!(!deals.actions);
    let owners: Vec<_> = r.apps.iter().filter(|a| a.actions).map(|a| a.action_path()).collect();
    assert_eq!(owners, vec!["Club/action.txt", "TideBoard/action.txt"]);
}

#[test]
fn view_ids_are_checked() {
    assert!(view::valid_action("r1-10-1 licence"));
    for bad in ["", " x", "a|b", "a\nb", "../Club/action.txt", "a\\b", &"x".repeat(90)] {
        assert!(!view::valid_action(bad), "{bad:?}");
    }
}

// ---------------------------------------------------------------- navigation and focus

#[test]
fn close_returns_phone_controls() {
    let mut host = Host::new(reg("demo-only.txt"));
    let body = fixture("views/tideboard.txt");
    assert_eq!(host.input(0, &body, press(Key::Down)), Event::PassThrough);
    host.open(0, &body, false, None);
    assert_eq!(host.captured(), Some(0));
    assert_eq!(host.input(0, &body, press(Key::Right)), Event::Handled);
    assert_eq!(host.input(0, &body, press(Key::Accept)), Event::Handled); // detail
    assert_eq!(host.input(0, &body, press(Key::Back)), Event::Handled); // back to list
    assert_eq!(host.input(0, &body, press(Key::Back)), Event::Closed);
    assert_eq!(host.captured(), None);
    for k in [Key::Back, Key::Accept, Key::Up, Key::Left] {
        assert_eq!(host.input(0, &body, press(k)), Event::PassThrough);
    }
    // Other slot is never driven by this one's input.
    host.open(0, &body, false, None);
    assert_eq!(host.input(1, &body, press(Key::Down)), Event::PassThrough);
}

#[test]
fn focus_returns_to_row_and_tab() {
    let mut host = Host::new(reg("demo-only.txt"));
    let body = fixture("views/tideboard.txt");
    let tabs = view::parse(&body);
    host.open(0, &body, false, None);
    host.input(0, &body, press(Key::Right)); // Spots
    host.input(0, &body, press(Key::Down)); // Old Jetty
    host.input(0, &body, press(Key::Accept));
    assert!(host.nav(0).detail);
    host.input(0, &body, press(Key::Back));
    assert_eq!(host.nav(0).focused_key(&tabs).as_deref(), Some("Old Jetty"));
    // Up in a detail changes entry; back lands on the entry shown.
    host.input(0, &body, press(Key::Accept));
    host.input(0, &body, press(Key::Up));
    host.input(0, &body, press(Key::Back));
    assert_eq!(host.nav(0).focused_key(&tabs).as_deref(), Some("Mangrove Cut"));
    host.input(0, &body, press(Key::Down));
    // Away and back: the tab remembers its row.
    host.input(0, &body, press(Key::Right));
    host.input(0, &body, press(Key::Left));
    assert_eq!(host.nav(0).focused_key(&tabs).as_deref(), Some("Old Jetty"));
    // Close and reopen in the same session: same tab and row, no detail.
    host.input(0, &body, press(Key::Back));
    let landing = host.open(0, &body, false, None);
    assert_eq!((landing.tab, landing.item), (1, 1));
    // The invitation highlight overrides restoration.
    host.input(0, &body, press(Key::Back));
    let landing = host.open(0, &body, true, Some("banner".into()));
    assert_eq!((landing.tab, landing.item), (0, 0));
    assert_eq!(landing.banner.as_deref(), Some("banner"));
}

#[test]
fn focus_follows_key_when_view_reorders() {
    let mut host = Host::new(reg("v2.txt"));
    let before = fixture("views/club.txt");
    let after = fixture("views/club-reordered.txt");
    host.open(0, &before, false, None);
    host.input(0, &before, press(Key::Right)); // Species
    host.input(0, &before, press(Key::Down)); // Bluegill
    host.refresh(0, &after, &before);
    assert_eq!(host.nav(0).focused_key(&view::parse(&after)).as_deref(), Some("Bluegill"));
    // Overview buttons swapped: focus follows the ticket, not the index.
    host.input(0, &after, press(Key::Left));
    assert_eq!(host.nav(0).focused_key(&view::parse(&after)).as_deref(), Some("r1-10-1 licence"));
    host.refresh(0, &before, &after);
    assert_eq!(host.nav(0).focused_key(&view::parse(&before)).as_deref(), Some("r1-10-1 licence"));
}

// ---------------------------------------------------------------- safe actions

#[test]
fn two_presses_and_a_write_to_own_folder_only() {
    let mut host = Host::new(reg("v2.txt"));
    let body = fixture("views/club.txt");
    host.open(0, &body, false, None);
    assert_eq!(host.input(0, &body, press(Key::Accept)), Event::Handled);
    assert_eq!(host.nav(0).confirm.as_deref(), Some("r1-10-1 licence"));
    // Held A after the first press never confirms.
    assert_eq!(host.input(0, &body, Input::held(Key::Accept)), Event::Handled);
    assert_eq!(
        host.input(0, &body, press(Key::Accept)),
        Event::Write { path: "Club/action.txt".into(), data: "r1-10-1 licence".into() }
    );
    // Nothing else is sent until the write is reported.
    host.input(0, &body, press(Key::Accept));
    assert_eq!(host.input(0, &body, press(Key::Accept)), Event::Refused(Refusal::Busy));
    host.written(0, true);
    assert_eq!(host.message(0), "Request sent");
    // Same ticket again: refused until the view replaces it.
    host.input(0, &body, press(Key::Accept));
    assert_eq!(host.input(0, &body, press(Key::Accept)), Event::Refused(Refusal::Replay));
    let next = fixture("views/club-next.txt");
    host.refresh(0, &next, &body);
    host.input(0, &next, press(Key::Accept));
    assert_eq!(
        host.input(0, &next, press(Key::Accept)),
        Event::Write { path: "Club/action.txt".into(), data: "r1-11-2 licence".into() }
    );
    host.written(0, false);
    assert_eq!(host.message(0), "Write failed");
    // A failed write may be retried with the same ticket.
    host.input(0, &next, press(Key::Accept));
    assert!(matches!(host.input(0, &next, press(Key::Accept)), Event::Write { .. }));
}

#[test]
fn cancel_move_tab_or_replaced_ticket_drops_confirmation() {
    let mut host = Host::new(reg("v2.txt"));
    let body = fixture("views/club.txt");
    host.open(0, &body, false, None);
    let arm = |h: &mut Host, b: &str| {
        h.input(0, b, press(Key::Accept));
        assert!(h.nav(0).confirm.is_some());
    };
    arm(&mut host, &body);
    host.input(0, &body, press(Key::Back));
    assert!(host.nav(0).confirm.is_none());
    assert_eq!(host.captured(), Some(0), "B cancels before it closes");
    assert_eq!(host.nav(0).item, 0, "cancel keeps the button focused");
    arm(&mut host, &body);
    host.input(0, &body, press(Key::Down));
    assert!(host.nav(0).confirm.is_none());
    host.input(0, &body, press(Key::Up));
    arm(&mut host, &body);
    host.input(0, &body, press(Key::Right));
    host.input(0, &body, press(Key::Left));
    assert!(host.nav(0).confirm.is_none());
    arm(&mut host, &body);
    let next = fixture("views/club-next.txt");
    host.refresh(0, &next, &body);
    assert!(host.nav(0).confirm.is_none(), "replaced ticket needs two fresh presses");
    assert_eq!(host.input(0, &next, press(Key::Accept)), Event::Handled);
    // Disabled buttons never arm.
    host.input(0, &next, press(Key::Down));
    host.input(0, &next, press(Key::Down));
    host.input(0, &next, press(Key::Accept));
    assert!(host.nav(0).confirm.is_none());
    // Closing drops a pending confirmation.
    host.input(0, &next, press(Key::Up));
    arm(&mut host, &next);
    host.input(0, &next, press(Key::Back));
    host.input(0, &next, press(Key::Back));
    host.open(0, &next, false, None);
    assert!(host.nav(0).confirm.is_none());
    // Phone put away by the game while armed: one A after reopening never sends.
    arm(&mut host, &next);
    host.suspend();
    assert_eq!(host.input(0, &next, press(Key::Accept)), Event::PassThrough);
    host.open(0, &next, false, None);
    assert!(host.nav(0).confirm.is_none());
    assert_eq!(host.input(0, &next, press(Key::Accept)), Event::Handled);
}

#[test]
fn unrelated_apps_cannot_reach_club_actions() {
    // Read-only demo showing a copied Club ticket.
    let forged = fixture("views/tideboard-forged.txt");
    let mut host = Host::new(reg("demo-only.txt"));
    host.open(0, &forged, false, None);
    host.input(0, &forged, press(Key::Accept));
    assert_eq!(host.input(0, &forged, press(Key::Accept)), Event::Refused(Refusal::ReadOnly));
    // Same demo with its own action capability: the write stays in its own folder.
    let mut host = Host::new(reg("hijack.txt"));
    assert_eq!(host.registry.tile(1).unwrap().id, "tideboard");
    host.open(1, &forged, false, None);
    let mut writes = Vec::new();
    for _ in 0..3 {
        host.input(1, &forged, press(Key::Accept));
        match host.input(1, &forged, press(Key::Accept)) {
            Event::Write { path, data } => {
                writes.push((path, data));
                host.written(1, true);
            }
            Event::Refused(r) => writes.push(("refused".into(), format!("{r:?}"))),
            e => panic!("{e:?}"),
        }
        host.input(1, &forged, press(Key::Down));
    }
    assert_eq!(
        writes,
        vec![
            ("TideBoard/action.txt".into(), "r1-10-1 licence".into()),
            ("TideBoard/action.txt".into(), "r1-10-1 claim".into()),
            ("refused".into(), "BadId".into()),
        ]
    );
    // A second app in the Club folder is registered read-only.
    let r = reg("hijack.txt");
    let deals = r.by_id("deals").unwrap().clone();
    let mut only = registry::Registry { version: 2, apps: vec![deals], tiles: vec![0], diagnostics: vec![] };
    only.diagnostics.clear();
    let mut host = Host::new(only);
    let club = fixture("views/club.txt");
    host.open(0, &club, false, None);
    host.input(0, &club, press(Key::Accept));
    assert_eq!(host.input(0, &club, press(Key::Accept)), Event::Refused(Refusal::ReadOnly));
}

// ---------------------------------------------------------------- invitation replays

fn run_trace(name: &str) {
    let text = fixture(&format!("invite/{name}"));
    let mut catches = 0;
    let mut inv = Invitation::load(None, 0);
    let mut record: Option<String> = None;
    let mut last = Effect::None;
    let mut announces = 0;
    for (n, line) in text.lines().enumerate() {
        let at = format!("{name}:{}", n + 1);
        let w: Vec<&str> = line.split_whitespace().collect();
        match w.as_slice() {
            [] => {}
            [c, ..] if c.starts_with('#') => {}
            ["load", c, rest @ ..] => {
                catches = c.parse().unwrap();
                let rec = rest.join(" ");
                record = (rec != "none").then_some(rec);
                inv = Invitation::load(record.as_deref(), catches);
            }
            ["ev", s, q, kind, arg @ ..] => {
                let signal = match (*kind, arg) {
                    ("session", []) => Signal::Session,
                    ("magazine", [t]) => Signal::MagazineOpened(t.to_string()),
                    ("closed", []) => Signal::MagazineClosed,
                    ("hotspot", [src]) => Signal::HotspotRevealed(match *src {
                        "magazine" => Source::Magazine,
                        "fishing" => Source::Fishing,
                        _ => Source::Other,
                    }),
                    ("landing", [k]) => Signal::Landing(match *k {
                        "landed" => Landing::Landed,
                        "bite" => Landing::Bite,
                        "lost" => Landing::Lost,
                        "mission" => Landing::Mission,
                        _ => panic!("{at}"),
                    }),
                    ("mission", [v]) => Signal::Mission(*v == "on"),
                    ("phone", [v]) => Signal::Phone(*v == "on"),
                    _ => panic!("{at}: {line}"),
                };
                let env = Envelope { session: s.parse().unwrap(), seq: q.parse().unwrap(), signal: &signal };
                last = inv.step(env);
                if matches!(last, Effect::Announce(_)) {
                    // Persist before showing.
                    record = Some(inv.encode());
                    announces += 1;
                }
            }
            ["expect", "none"] => assert_eq!(last, Effect::None, "{at}"),
            ["expect", "replay"] => assert_eq!(last, Effect::Replay, "{at}"),
            ["expect", "announce", r] => {
                let r = if *r == "magazine" { Reason::Magazine } else { Reason::FirstCatch };
                assert_eq!(last, Effect::Announce(r), "{at}");
            }
            ["state", rest @ ..] => assert_eq!(inv.encode(), rest.join(" "), "{at}"),
            ["persist"] => record = Some(inv.encode()),
            ["reload"] => inv = Invitation::load(record.as_deref(), catches),
            ["open", v] => assert_eq!(inv.opened(), *v == "yes", "{at}"),
            ["announces", c] => assert_eq!(announces, c.parse::<i32>().unwrap(), "{at}"),
            _ => panic!("{at}: unknown {line}"),
        }
    }
}

#[test]
fn invite_magazine() {
    run_trace("magazine.trace")
}
#[test]
fn invite_unrelated_reads_and_fishing_discovery() {
    run_trace("unrelated.trace")
}
#[test]
fn invite_first_catch_fallback() {
    run_trace("first-catch.trace")
}
#[test]
fn invite_old_save() {
    run_trace("old-save.trace")
}
#[test]
fn invite_waits_for_mission() {
    run_trace("mission.trace")
}
#[test]
fn invite_replays() {
    run_trace("replay.trace")
}
#[test]
fn invite_crash_recovery() {
    run_trace("crash.trace")
}
#[test]
fn invite_malformed_records() {
    run_trace("malformed.trace")
}

#[test]
fn every_trace_is_run() {
    let mut names: Vec<_> = std::fs::read_dir(std::path::Path::new(env!("SDK_FIXTURES")).join("invite"))
        .unwrap()
        .map(|e| e.unwrap().file_name().into_string().unwrap())
        .collect();
    names.sort();
    let src = include_str!("tests.rs");
    for n in names {
        assert!(src.contains(&format!("run_trace(\"{n}\")")), "{n} has no test");
    }
}

#[test]
fn unverified_signals_are_marked() {
    use sdk::invite::{Evidence, evidence};
    assert_eq!(evidence(&Signal::Landing(Landing::Landed)), Evidence::Verified);
    assert_eq!(evidence(&Signal::MagazineOpened("off_the_hook".into())), Evidence::Missing);
    assert_eq!(evidence(&Signal::MagazineClosed), Evidence::Missing);
    assert_eq!(evidence(&Signal::HotspotRevealed(Source::Fishing)), Evidence::Missing);
    assert_eq!(evidence(&Signal::Mission(true)), Evidence::Unverified);
    assert_eq!(evidence(&Signal::Phone(true)), Evidence::Unverified);
    assert_eq!(evidence(&Signal::Landing(Landing::Mission)), Evidence::Unverified);
}

// ---------------------------------------------------------------- review fixes (PR #13)

fn v2(lines: &str) -> registry::Registry {
    registry::parse(Some(format!("#phone-apps 2\n{lines}").as_bytes()), &LEGACY)
}

fn forged_write(r: registry::Registry, slot: usize) -> Event {
    let mut h = Host::new(r);
    let b = fixture("views/tideboard-forged.txt");
    h.open(slot, &b, false, None);
    h.input(slot, &b, press(Key::Accept));
    h.input(slot, &b, press(Key::Accept))
}

#[test]
fn reserved_folder_is_order_independent() {
    // Alone, first, or after the real owner: never actions in the Club folder.
    let alone = v2("id=deals|title=Deals|dir=Club|view=deals.txt|actions=1\n");
    assert_eq!(problems(&alone), vec![(2, Problem::ReservedFolder)]);
    assert!(!alone.tile(0).unwrap().actions);
    assert_eq!(alone.tile(1).unwrap().id, "club", "the real owner still fills a free tile");
    assert!(alone.tile(1).unwrap().actions);
    assert_eq!(forged_write(alone, 0), Event::Refused(Refusal::ReadOnly));
    let first = v2("id=deals|title=Deals|dir=Club|view=deals.txt|actions=1\nid=club|title=Fishing Club|dir=Club|view=phone.txt|actions=1\n");
    assert_eq!(problems(&first), vec![(2, Problem::ReservedFolder)]);
    assert!(!first.by_id("deals").unwrap().actions);
    assert!(first.by_id("club").unwrap().actions);
    let owners: Vec<_> = first.apps.iter().filter(|a| a.actions).map(|a| a.id.as_str()).collect();
    assert_eq!(owners, vec!["club"]);
}

#[test]
fn reserved_folder_case_aliases_and_ids() {
    for (line, problem) in [
        // Windows resolves these to the Club folder or the Club view.
        ("id=x|title=X|dir=CLUB|view=deals.txt|actions=1", Problem::ReservedFolder),
        ("id=x|title=X|dir=club|view=PHONE.txt|actions=1", Problem::ReservedFolder),
        ("id=x|title=X|dir=Club|view=phone.txt|actions=1", Problem::ReservedFolder),
    ] {
        let r = v2(&format!("{line}\n"));
        assert_eq!(problems(&r), vec![(2, problem)], "{line}");
        assert!(!r.by_id("x").unwrap().actions, "{line}");
        // The real owner is still registered from the defaults, read-only alias aside.
        assert!(r.by_id("club").is_none_or(|c| c.actions));
    }
    // The bound id must use the exact bound view.
    for line in [
        "id=club|title=Fishing Club|dir=club|view=phone.txt|actions=1",
        "id=club|title=Fishing Club|dir=Fake|view=phone.txt|actions=1",
        "id=club|title=Fishing Club|dir=Club|view=deals.txt|actions=1",
    ] {
        let r = v2(&format!("{line}\nid=tideboard|title=Tide Board|dir=TideBoard|view=view.txt\n"));
        assert_eq!(problems(&r), vec![(2, Problem::ReservedId)], "{line}");
        assert_eq!(r.tile(1).unwrap().view_path(), "Club/phone.txt", "{line}");
        assert!(r.tile(1).unwrap().actions);
    }
    // Case-folded duplicate of the real view after the owner is skipped.
    let r = v2("id=club|title=Fishing Club|dir=Club|view=phone.txt|actions=1\nid=x|title=X|dir=CLUB|view=Phone.txt\n");
    assert_eq!(problems(&r), vec![(3, Problem::DuplicateView)]);
    // A read-only app may still show another file in the Club folder.
    let r = v2("id=log|title=Log|dir=Club|view=extra.txt\n");
    assert!(r.diagnostics.is_empty());
    assert!(!r.by_id("log").unwrap().actions);
}

#[test]
fn generic_action_owner_is_unique_ignoring_case() {
    let r = v2("id=a|title=A|dir=Tide|view=a.txt|actions=1\nid=b|title=B|dir=TIDE|view=b.txt|actions=1\n");
    assert_eq!(problems(&r), vec![(3, Problem::ActionsOwned)]);
    assert!(r.by_id("a").unwrap().actions);
    assert!(!r.by_id("b").unwrap().actions);
}

#[test]
fn v1_aliases_follow_view_path() {
    // Renamed title on the bound view: same app, actions kept (apps.rs semantics).
    let r = registry::parse(Some(b"My Club|Club|phone.txt\n"), &LEGACY);
    assert_eq!((r.tile(0).unwrap().id.as_str(), r.tile(0).unwrap().actions), ("club", true));
    // Case alias: read-only, as apps.rs's exact path check.
    let r = registry::parse(Some(b"Fishing Club|CLUB|phone.txt\n"), &LEGACY);
    assert_eq!((r.tile(0).unwrap().id.as_str(), r.tile(0).unwrap().actions), ("v1_slot1", false));
    // Other file in the Club folder: read-only.
    let r = registry::parse(Some(b"Deals|Club|deals.txt\n"), &LEGACY);
    assert!(!r.tile(0).unwrap().actions);
    // Both tiles on the bound view: one owner. apps.rs would let both write.
    let r = registry::parse(Some(b"Fishing Club|Club|phone.txt\nClub Two|Club|phone.txt\n"), &LEGACY);
    assert_eq!(problems(&r), vec![(2, Problem::ActionsOwned)]);
    assert_eq!((r.tile(1).unwrap().id.as_str(), r.tile(1).unwrap().actions), ("v1_slot2", false));
    // The bound view moved to tile two keeps its binding.
    let r = registry::parse(Some(b"Tide Board|TideBoard|view.txt\nFishing Club|Club|phone.txt\n"), &LEGACY);
    assert_eq!((r.tile(1).unwrap().id.as_str(), r.tile(1).unwrap().actions), ("club", true));
}

#[test]
fn every_delivered_id_is_refused_while_offered() {
    let mut h = Host::new(reg("hijack.txt"));
    let b = fixture("views/tideboard-forged.txt");
    h.open(1, &b, false, None);
    // A, then B, then A again without the view removing A.
    for key in [Key::Down, Key::Up] {
        h.input(1, &b, press(Key::Accept));
        assert!(matches!(h.input(1, &b, press(Key::Accept)), Event::Write { .. }));
        h.written(1, true);
        h.input(1, &b, press(key));
    }
    h.input(1, &b, press(Key::Accept));
    assert_eq!(h.input(1, &b, press(Key::Accept)), Event::Refused(Refusal::Replay));
    h.input(1, &b, press(Key::Down));
    h.input(1, &b, press(Key::Accept));
    assert_eq!(h.input(1, &b, press(Key::Accept)), Event::Refused(Refusal::Replay));
    // The view drops only the first id: the second stays refused.
    let fewer = "@Board\n!r1-10-1 claim|Claim rewards\n";
    h.refresh(1, fewer, &b);
    h.input(1, fewer, press(Key::Accept));
    assert_eq!(h.input(1, fewer, press(Key::Accept)), Event::Refused(Refusal::Replay));
    // New ticket: accepted.
    let next = "@Board\n!r1-11-2 claim|Claim rewards\n";
    h.refresh(1, next, fewer);
    h.input(1, next, press(Key::Accept));
    assert!(matches!(h.input(1, next, press(Key::Accept)), Event::Write { .. }));
}

#[test]
fn stray_written_reports_are_ignored() {
    let mut h = Host::new(reg("v2.txt"));
    let body = fixture("views/club.txt");
    h.open(0, &body, false, None);
    h.written(0, true);
    assert_eq!(h.message(0), "");
    h.input(0, &body, press(Key::Accept));
    assert!(matches!(h.input(0, &body, press(Key::Accept)), Event::Write { .. }));
    h.written(0, false);
    // A second, stray success must not mark the failed id as delivered.
    h.written(0, true);
    assert_eq!(h.message(0), "Write failed");
    h.input(0, &body, press(Key::Accept));
    assert!(matches!(h.input(0, &body, press(Key::Accept)), Event::Write { .. }), "retry after failure");
    h.written(0, true);
    h.written(0, true);
    h.input(0, &body, press(Key::Accept));
    assert_eq!(h.input(0, &body, press(Key::Accept)), Event::Refused(Refusal::Replay));
}

// ---------------------------------------------------------------- P02 host integration

#[test]
fn repeated_labels_do_not_pull_focus_back() {
    let tabs = view::parse("@Log\n>Snook\n>Snook\n>Snook\n>Bass");
    let mut nav = sdk::nav::Nav::default();
    for want in [1, 2, 3, 0] {
        nav.apply(&tabs, press(Key::Down));
        assert_eq!(nav.item, want);
    }
}

#[test]
fn replaced_ticket_keeps_focus_on_the_same_action_but_drops_confirmation() {
    let before = view::parse("@Shop\n!t1 keep|Keep this fish\n!t1 expand|Upgrade\n!t1 release|Discard");
    let after = view::parse("@Shop\n!t2 expand|Upgrade\n!t2 release|Discard");
    let mut nav = sdk::nav::Nav::default();
    nav.apply(&before, press(Key::Down));
    nav.apply(&before, press(Key::Accept));
    assert_eq!(nav.confirm.as_deref(), Some("t1 expand"));
    let anchor = nav.focused_key(&before);
    nav.reconcile(&after, anchor.as_deref());
    assert_eq!(nav.focused_key(&after).as_deref(), Some("t2 expand"));
    assert!(nav.confirm.is_none());
    // Entry names are not split: "Common Snook" never matches "Robalo Snook".
    let list = view::parse("@L\n>Robalo Snook\n>Bass");
    let mut nav = sdk::nav::Nav::default();
    nav.item = 1;
    nav.reconcile(&list, Some("Common Snook"));
    assert_eq!(nav.item, 1);
}

#[test]
fn catalogue_opens_then_marks_only_the_selected_area() {
    let mut host = Host::new(reg("v2.txt"));
    let body = "@Catalogue\n>One\n!t area_1|Mark location\n>Two\n!t area_2|Mark location";
    host.open(0, body, false, None);
    assert_eq!(host.input(0, body, press(Key::Accept)), Event::Handled);
    assert!(host.nav(0).detail);
    host.input(0, body, press(Key::Down));
    assert_eq!(host.input(0, body, Input::held(Key::Accept)), Event::Handled);
    assert_eq!(host.input(0, body, press(Key::Accept)),
        Event::Write { path: "Club/action.txt".into(), data: "t area_2".into() });
}

#[test]
fn cards_parse_faces_rows_and_page_actions() {
    let body = "@Orders\n%head $10\n*club|club|Pier Pair|+$80\n:Club order|New\n:2 Parrotfish\nDeliver to|Clubhouse\n!t1 take|Accept order\n!+t1 area_1|Mark spot\n!|Abandon|No order\n*lock|market|Black market|Locked\n:Finish 2 more club orders to unlock";
    let tabs = view::parse(body);
    let t = &tabs[0];
    assert_eq!(t.rows, ["%head $10"]);
    assert!(t.buttons.is_empty() && t.entries.is_empty());
    assert_eq!(t.cards.len(), 2);
    let c = &t.cards[0];
    assert_eq!((c.style, c.key, c.title, c.badge), ("club", "club", "Pier Pair", "+$80"));
    assert_eq!(c.face, ["Club order|New", "2 Parrotfish"]);
    assert_eq!(c.rows, ["Deliver to|Clubhouse"]);
    assert_eq!(c.buttons.iter().map(|b| (b.id, b.instant)).collect::<Vec<_>>(), [("t1 take", false), ("t1 area_1", true), ("", false)]);
    assert!(t.cards[1].locked() && t.offers("t1 take") && !t.offers("t1 nothing"));
    assert_eq!(t.focus_keys(), ["club", "market"]);
}

#[test]
fn card_pages_open_confirm_and_send_instant_actions() {
    let mut host = Host::new(reg("v2.txt"));
    let body = "@Orders\n*club|club|Pier Pair|+$80\n!t1 take|Accept order\n!+t1 area_1|Mark spot\n!|Abandon|No order yet\n*lock|market|Black market|Locked\n:Finish 2 more club orders to unlock\n*gold|rank|Starter|Rank 1";
    host.open(0, body, false, None);
    // A opens the card page; nothing is sent.
    assert_eq!(host.input(0, body, press(Key::Accept)), Event::Handled);
    assert!(host.nav(0).detail && host.nav(0).action == 0);
    // A money action needs two presses.
    assert_eq!(host.input(0, body, press(Key::Accept)), Event::Handled);
    assert_eq!(host.nav(0).confirm.as_deref(), Some("t1 take"));
    assert_eq!(host.input(0, body, press(Key::Accept)), Event::Write { path: "Club/action.txt".into(), data: "t1 take".into() });
    host.written(0, true);
    // A marker action goes on the first press.
    host.input(0, body, press(Key::Down));
    assert_eq!(host.input(0, body, press(Key::Accept)), Event::Write { path: "Club/action.txt".into(), data: "t1 area_1".into() });
    host.written(0, true);
    // A disabled action shows its reason.
    host.input(0, body, press(Key::Down));
    assert_eq!(host.input(0, body, press(Key::Accept)), Event::Handled);
    assert_eq!(host.message(0), "No order yet");
    // Left and right page through open cards, skipping the locked one.
    host.input(0, body, press(Key::Right));
    assert_eq!(host.nav(0).item, 2);
    assert!(host.nav(0).detail);
    // B leaves the page, then a locked card never opens and says why.
    host.input(0, body, press(Key::Back));
    assert!(!host.nav(0).detail);
    host.input(0, body, press(Key::Up));
    assert_eq!(host.nav(0).item, 1);
    assert_eq!(host.input(0, body, press(Key::Accept)), Event::Handled);
    assert!(!host.nav(0).detail);
    assert_eq!(host.message(0), "Finish 2 more club orders to unlock");
    assert_eq!(host.input(0, body, press(Key::Back)), Event::Closed);
}

#[test]
fn card_refresh_keeps_the_page_and_action_but_drops_a_confirmation() {
    let mut host = Host::new(reg("v2.txt"));
    let old = "@Orders\n*club|club|Pier Pair|\n!t1 take|Accept\n!t1 skip|Skip";
    let new = "@Orders\n*info|note|News|\n*club|club|Pier Pair|\n!t2 take|Accept\n!t2 skip|Skip";
    host.open(0, old, false, None);
    host.input(0, old, press(Key::Accept));
    host.input(0, old, press(Key::Down));
    host.input(0, old, press(Key::Accept));
    assert_eq!(host.nav(0).confirm.as_deref(), Some("t1 skip"));
    host.refresh(0, new, old);
    let n = host.nav(0);
    assert!(n.detail && n.item == 1 && n.action == 1 && n.confirm.is_none());
}

#[test]
fn card_map_opens_full_screen_and_sends_the_picked_spot() {
    let mut host = Host::new(reg("v2.txt"));
    let body = "@Catalogue\n*t1|fish1|Parrotfish|Common\n%fish t1 0 55583DCC6F7F4F4D\n%map 2 2 ffw2\n%spot t1 spot_a|Club hotspot|0\n%spot t1 spot_b|Spawn area|3\n%spot t1 bad|No cell|x\n!+t1 area_1|Mark hotspot\n*t2|fish2|Grunt|Common\n!+t1 area_2|Mark hotspot";
    let tabs = view::parse(body);
    let c = &tabs[0].cards[0];
    assert!(c.has_map() && c.lead() == 1 && c.action_count() == 2);
    assert_eq!(c.spots(), vec![("t1 spot_a", "Club hotspot", 0), ("t1 spot_b", "Spawn area", 3)]);
    assert_eq!(c.action_keys(), vec!["#map".to_string(), "t1 area_1".to_string()]);
    assert!(tabs[0].offers("t1 spot_b") && !tabs[0].offers("t1 bad"));
    assert!(!tabs[0].cards[1].has_map() && tabs[0].cards[1].lead() == 0);
    host.open(0, body, false, None);
    host.input(0, body, press(Key::Accept));
    // The first action opens the map; nothing is sent.
    assert_eq!(host.input(0, body, press(Key::Accept)), Event::Handled);
    assert_eq!(host.nav(0).map, Some(0));
    // Arrows pick spots and wrap.
    host.input(0, body, press(Key::Down));
    assert_eq!(host.nav(0).map, Some(1));
    host.input(0, body, press(Key::Right));
    assert_eq!(host.nav(0).map, Some(0));
    host.input(0, body, press(Key::Up));
    assert_eq!(host.nav(0).map, Some(1));
    // A sends the spot on the first press and keeps the map open.
    assert_eq!(host.input(0, body, press(Key::Accept)), Event::Write { path: "Club/action.txt".into(), data: "t1 spot_b".into() });
    host.written(0, true);
    assert_eq!(host.nav(0).map, Some(1));
    // A refresh that drops spots clamps the pick; B closes the map, then the page.
    let fewer = body.replace("%spot t1 spot_b|Spawn area|3\n", "");
    host.refresh(0, &fewer, body);
    assert_eq!(host.nav(0).map, Some(0));
    host.input(0, &fewer, press(Key::Back));
    assert!(host.nav(0).map.is_none() && host.nav(0).detail);
    // The card's own buttons follow the map opener.
    host.input(0, &fewer, press(Key::Down));
    assert_eq!(host.input(0, &fewer, press(Key::Accept)), Event::Write { path: "Club/action.txt".into(), data: "t1 area_1".into() });
    host.written(0, true);
    host.input(0, &fewer, press(Key::Back));
    assert!(!host.nav(0).detail && host.nav(0).map.is_none());
}
