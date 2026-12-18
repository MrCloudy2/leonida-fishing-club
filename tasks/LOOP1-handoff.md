# LOOP1 handoff · cash fishing trip

For the next agent (Claude or otherwise) picking up LOOP1. Read [LOOP.md](LOOP.md) (LOOP1 and shared rules), the [trip README](../capabilities/trip/README.md) and the [wallet, lure and map test](LOOP1-wallet-lure.md) first.

## Where things are

- Branch `feature/loop1-first-trip`, draft PR #43 against `main`. Never merge it, never edit the board. The base is local `main` 52ce8bb with unpublished prerequisites. Never reset to `origin/main`.
- Coordinator thread `b60757aa-cf06-4790-b044-b2b63be2241a`. Report the PR, head, live and simulated evidence, limitations and verified slot release there.
- The private atlas and shop candidates live under the ignored `captures/c02` of the main checkout. Read only. Never commit coordinates.
- Live tooling sits in a private guard folder beside `vodka-test` (`loop1-guard-*`). `prep.py` creates one fresh `loop1-trial-*` sibling and records `before.json`. `stage-trip.py REPO [--fresh]` builds the clean HEAD and stages it into that sibling only. `launch.py` starts it, `events.py` filters the hook log, `close.py` asks the window to close and `verify.py [--cleanup]` compares originals and removes the sibling once. `stage-trip.py` pins the expected trial DLL hashes. Update them only after rebuilding the DLL from the committed sources.
- Trial DLL: `CLUB_TRIP=1 CLUB_BUILD=$PWD/.build/trip ./build.sh`. The phone: `phone/build.sh` with the same build folder. Lua-only changes need no rebuild.

## Owner preferences (keep)

- One continuous controller session per launch, with a single numbered checklist. Prepare everything before inviting the owner. Don't launch for each small feature.
- Monitor only filtered logs. Don't capture the screen unless asked, because it burns tokens. The owner sends screenshots.
- Never restart while the owner is playing.
- Travel uses only native things: map navigation and purple area blips. Third-party panels only at shops and on the catch screen.
- Store happens on the game's own catch prompt (A Store, X off-book, B release). The licence lock shows there.
- Everything pays story cash now. Club credit was removed from the open-catalogue trip at the owner's request. Quests and upgrades come later.

## Final state (LOOP1 closed 18 December 2026)

The live slot is released. The last session closed at 18:47. `verify.py --cleanup` found the originals idle with matching hashes, listings and links, before and after it removed the trial once. The trial's logs are archived privately under the ignored `captures/loop1-archive`.

| Feature | Evidence |
|---|---|
| Catch, native Store prompt, six-slot cooler | Live, many catches |
| Sales pay story cash (wallet bridge) | Live. The first sale paid $776, and later sales also paid |
| Fight readout, snap at 100 % tension | Live |
| Catalogue of 35 species, purple area per species, phone "Mark location" | Live. The marker/species mismatch is fixed in `phone/apps.rs` (regression test) and confirmed live at the Hogfish hotspot |
| Spawn chain (zone, spawner, model set) and lure-size filter | Live at the pier and the island reef: every spawned species was inside the prediction |
| Weight roll: hotspot 75–100 %, dawn/dusk 50–90 %, else 0–50 % | Live at night, dawn, after 09:00, dusk and at noon in a hotspot. See [research/fish](../research/fish/README.md) |
| Hotspots: weight bonus without discovery, species override, discovery icon | Live: Yellowtail 31/31 spawns, Hogfish 5/5, "map updated" icon on the Hogfish catch. The override is traced to the fishing script (static) |
| Full-map basemap toggle in `research/spawn/map.html` | Rendered headless |
| Large Saltwater lure (0x145128D1) | **Not granted.** The give is accepted and then dropped. The shop padlock is a story-progress check (Cal's challenges), so it remains a known limitation |

## Next

1. Large lure: needs story-flow storage decoded (flow keys in research/fish). Out of LOOP1 scope.
2. Open questions:
   - what the fishing session object does with the hotspot species (engine side);
   - why one Grunt was caught inside a Yellowtail hotspot;
   - the near-trophy 0.97 flag;
   - the fight readout default for production.
3. Shop and dealer still use temporary pins. Quests and upgrades come after the loop is confirmed.
4. The owner set ViceMenu "Freeze clock", which persists in ViceMenu.ini. Remind them before their own play.

## Tests

`./test.sh`, `./test.sh --phone`, `capabilities/trip/test.sh` and `capabilities/payments/test.sh` all pass at fb7593d.
