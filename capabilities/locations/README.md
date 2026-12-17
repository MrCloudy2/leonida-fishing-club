# N03 · Multiple suppliers on one map

Lua 5.4, no I/O, no game calls, no money handling. No site ships enabled. Run `capabilities/locations/test.sh` (45 cases plus the walkthrough).

## N05 · Physical counter and live trial

The opt-in walk-up fixture now picks its counter from this registry. `package.sh` ships `registry.lua`, `sites.lua`, `desk.lua`, `markers.lua` and `vh.lua` (as `sitehooks.lua`) beside `main.lua`. Key Lento starts at the host's `vh.club_supplier`. A private `locations.txt` in the Club folder can move or enable sites. A file with any error is ignored whole. The Club `counterCommit` calls `desk:authorize` and then `reg:proximity` before the ledger. Markers come only from `markers.lua`: one objective dot per enabled, measured site. Page Up hides them.

**Natural approach.** Override keys `facing=` (heading from the counter toward customers, game convention), `arc=` (half-angle of the front sector), `look=` (how far the player may face away on entry), `pin=` (hovering point height) and `name=` (underscores become spaces). Entry needs the front sector, the vertical limit and, with `look`, the player turned toward the counter. Water, swimming or a vehicle never enter and drop an active site. An active site keeps 20° of arc margin. `proximity` refuses a commit from behind the counter.

**Live, VODKA 0.7.5 with V02, guarded disposable sibling, five launches.** The owner chose a public clubhouse door by the water at Isla, standing at it facing the door. The measurement and name stay in the private override. Measured on `radius=3 vertical=1.2 arc=60 look=75 pin=1.9`. Verified with a pad: approach card at the door only, one sale (+$20), B cancel, walk-away mid-confirm with nothing bought, re-entry, Shore $75, cooler 9 ($100) and 12 ($200), Dot accepted, phone matching ($45 after four receipts), and ledger persistence across three restarts. Supplier draw averaged 0.40–0.47 ms (max 6 ms) and the game about 26 fps. There was no GPU device removal. Launch 1 ended in VODKA's known title assert at `+0x8f67e7` ([skuza-oss/vodka#1237](https://github.com/skuza-oss/vodka/issues/1237), open; fixes [#3402](https://github.com/skuza-oss/vodka/pull/3402) and [#3112](https://github.com/skuza-oss/vodka/pull/3112) unmerged, not in 0.7.7). The same signature appeared in 4 of 51 pre-N05 sessions. The originals were verified after every launch, and the sibling was removed.

Findings fixed during the trial:
- `GET_ENTITY_HEADING` returns radians on this title (three surveyed walks).
- A 2 m radius flickered at the door's edge, so it was widened to 3 m.
- The game reads the pad without window focus, so on a pad focus loss no longer pauses the counter. B at the approach card no longer hides it. The card shows whenever the player stands at the counter.
- `blip_style_activity_fishing` draws on the minimap only, in either order with the objective style. The Club therefore uses the objective dot, which shows on both maps. The plain-objective build was not relaunched. Launch 4's dot reached both maps.

**Open.**
- Coastal Auto Care (a vehicle mod shop icon) sits on the neighbouring building. Our counter is foot-only and showed no shared prompt, but its prompt distance was not measured.
- The site was measured in one session from the logged stand point. The spread across sessions is unmeasured.
- No second site was measured live. Lake Leonida, Port Gellhorn and Vice Beach stay disabled and are validated only offline (`capabilities/storefront/sites.lua`).
- Route and GPS coexistence were not exercised. No waypoint calls are made.
- The fixture still logs a `Site survey` line after 1.5 s standing still. It is fixture-only, for choosing sites.

| File | Role |
|---|---|
| [registry.lua](registry.lua) | Sites, private overrides, choosing the active site, generations, stamps, ledger proximity, N02 intents |
| [markers.lua](markers.lua) | One map marker per enabled, measured site on the V02 `vh.marker_*` API, with cleanup |
| [desk.lua](desk.lua) | One E02c counter bound to the active site. Stamps commits and allows Talk (Dot) only at `key_lento` |
| [vh.lua](vh.lua) | ViceHook glue (ships as `sitehooks.lua`): `attach(vh, reg, markers)` invalidates on `player_spawned`, `player_died` and `mission_started`, and reports removals left unfinished before *Reload Lua mods* (`vh.keep`) without retrying them |
| [sites.lua](sites.lua) | Catalogue: four stable ids, all disabled and unmeasured |
| [examples.lua](examples.lua) | **Synthetic** coordinates for tests only. They need `allow_synthetic=true` |
| [world.lua](world.lua), [walkthrough.lua](walkthrough.lua), [fake_vh.lua](fake_vh.lua), [test.lua](test.lua) | Offline walkthrough on the real shop, E02b ledger and E02c counter, plus a fake ViceHook marker host |

## Integration contract (v1)

- **Sites.** Each site has a stable id (`^[a-z][a-z0-9_]*$`, up to 32 characters), a name, services (`shop sell pass upgrade talk`), a horizontal radius (1–12 m, default 4) and a vertical limit (0.5–10 m, default 2.5). A site can activate only if it is enabled and measured. A measurement comes from a private override or from the existing `vh.club_supplier` through `adopt_host("key_lento", p)`. Since N04 every regular site in `sites.lua` offers sell, pass and upgrade on the one Club ledger and only Key Lento talks. A site with fewer services still works: the tabbed counter shows its other tabs as closed and refuses their rows.
- **Overrides** are a private text file the host reads, kept outside Git: `locations v1` on the first line, then `site <id> <x> <y> <z> [enable|disable] [radius=N] [vertical=N]`. They can only measure known ids. A malformed line changes nothing. Applying overrides invalidates the active site.
- **Selection.** Call `reg:update{position={x,y,z,verified=true}, tick=<ms integer>, session=}` once per frame. A site is entered when the player is within its radius horizontally and within its vertical limit. The active site stays until the player is more than 1.5 m beyond the radius or 0.5 m beyond the vertical limit. When several sites qualify, the nearest wins and an exact tie goes to the smaller id. At most one site is active.
- **Generation.** It increases on every change of active site and on `invalidate(reason)`. These also invalidate: an unknown position or clock, a session change, a gap over 1 s, a backwards clock, or travel (a move over 40 m between samples or faster than 90 m/s). After invalidation the next sample only sets a new baseline. The host also calls `invalidate` on `player_spawned`, `mission_started` and any known load.
- **Intents (N02 boundary).** `reg:intent{kind="browse"|"talk"|"cancel", shop=<id>, generation=<n>}`. Browse and Talk need the live site, the live generation and the matching service. A stale Cancel is accepted as a harmless close.
- **Quotes and commits.** `desk:frame` gives every commit effect a desk-wide id (`e.token`). It records the site, generation, service, base and exact quote of each commit separately from the effect, which the host can change. In `Club/main.lua` counterCommit, first call `stamp = desk:authorize(e)`. This works once per commit and refuses an unknown, settled, changed or already authorized commit, and it ignores `e.stamp`. Then replace the proximity computed from `deskAt` with `reg:proximity(stamp, measured(), shop.supplier.id, run, tick)`. That refuses a commit from another site, from an older generation, from a disabled site, or from outside the radius or vertical limit, before the ledger is asked. Answer exactly once with `desk:acknowledge(e.token, stored)`. A stale or repeated id changes nothing. The ledger still checks its own 4 m and 1 s limits. There is one ledger and one supplier id (`supplier-1`). Sites are never written to `club.txt`.
- **One counter.** Changing site drops the open counter, so an unconfirmed offer is simply lost. A counter with an unanswered commit is kept only until that commit settles, and no other site opens until then. Site radii above the ledger's 4 m are capped for the counter.
- **Markers.** Call `markers:sync(M.wanted(reg), tick)` on the script thread each frame. Call `markers:reset(reason, tick)` on load, `player_spawned` or a session change. Call `markers:clear(tick)` on disable. `markers:carry()` with `vh.keep` only reports ids stranded across a Lua reload. They are never removed by number, because nothing proves they are still ours. Marker results never affect shopping.

## ViceHook 0.13 marker semantics (verified in source 253970c)

`menu/luahost.cpp` 1145–1175 and 1711–1717, `src/spawn.cpp` 278–391:

- `marker_add(pos, style)` defaults to **waypoint** when no style is given. We always pass `objective`, and the constructor rejects the waypoint style. An unknown style name raises. A 0 from the game comes back as nil.
- `marker_remove(id)` erases the id from the mod's list **before** asking the game. If the game keeps the marker, the call returns false and the core still holds the id, so a mod reload will no longer remove it. Within the same Lua state we keep that id pending and retry three times with backoff. After that it is stranded and never touched again. Across a Lua reload no retry is made. A plugin reload's `mapMarkersDrop` removes it.
- The core list is shared by all mods and plugins and checks no owner. An id that was removed or forgotten is never used again. If an add returns a number we still had pending, that pending entry is dropped.
- After a load we forget every id without calling remove, wait 2 s, then recreate.
- **Upstream hazard (pinned by a test):** after a load, the host's per-mod list still holds our old number. If the game reissues that number to another owner, *Reload Lua mods* removes their marker. Lua cannot fix this. A proposal for upstream: clear the mod lists on load, or give each owner its own token.
- No waypoint, route or GPS calls are made. Two things remain unverified in game: whether markers survive a save load, and rendering on both maps.

## Sources and licences (17 December 2026)

| Source | Revision | Mechanism | Decision |
|---|---|---|---|
| [ViceHook](https://github.com/0x000NULL/vicehook/tree/253970c86cd931351a26370b34de96e5970820dd) MIT | 253970c | Lua marker API and core list, as above | Use the API. No code copied |
| [NMVI](https://github.com/sjackp/nmvi/tree/8267783df3984400b9cabb2968e01708cd5a7d9f) all rights reserved | 8267783 | One shop session per client ID through `NMVI_Shop.open/active/link/end`. The client's own tick handles prompt and proximity. No site concept | Reject the code. Our site and generation sit in front of any native shop opener |
| [Brian's Boatworks & Marina](https://github.com/sjackp/brians-boatworks-marina/tree/7f79a9132f6a85636c56cf756152f22de36a09c3) all rights reserved | 7f79a91 | One fixed marina, prompt at the boat lift. `VesselMarkers.inc` keeps the handle when REMOVE_BLIP is deferred and retries on a timer | Our pending retry is an independent idea. No code. Avoid Brian's Marina as a site, because their prompt would conflict |
| [Wardrobe Studio](https://github.com/SirReborn/wardrobe-studio/tree/7201753ea6e6a24c2c9e7a6ab4b074f996e3b814) source-available, no reuse | 7201753 | A JSON file beside the ASI with named spots and a built-in flag. No shop in the world yet | Same idea as a private override file. No code or data |
| [E02h supplier](../counter/supplier/README.md), [M02](../markers/README.md), [E02g](../counter/dock-trial/README.md) | this repo | Single site, one marker, bounded removal retry | Generalised here |

`sjackp/wardrobe-studio` returns 404. The project is `SirReborn/wardrobe-studio`. No GTA VI mod with several shop sites on one map was found in the user repos searched (sjackp, SirReborn) or in a GitHub search for wardrobe-studio. Nothing was imported.

## Candidate sites and visit checklist

None is measured. Each is a public claim about the area, from the [C01 habitat table](../../research/catalogue/habitat.csv) sources: [Leonida Toolkit](https://leonidatoolkit.com/guides/fishing/), [Palm Underworld](https://www.gtavl.com/news/gta-6-fishing/) and [MeowDB](https://meowdb.com/gta6/wildlife/fishing).

| Id | Area | Why |
|---|---|---|
| `key_lento` | Existing E02h/QUEST02 landing, home of Dot | Already live-tested through the host coordinate |
| `lake_leonida` | Lake Leonida shore, inland north | Freshwater: Salt Fish, Candy Fish |
| `port_gellhorn` | Gulf coast near Draper Island Bridge | Atlantic Tarpon, western coast |
| `vice_beach` | Pier off Vice Beach | Cobia, Atlantic Thread Herring |

On a disposable profile, owned by whoever holds the live slot:

1. Walk to the spot in free roam. It must be reachable on foot, flat, at least 6 m from any vanilla shop or story prompt, and not at Brian's Marina.
2. Read coordinates three times with `ENTITY::GET_ENTITY_COORDS` while standing still. Record the spread. Note decks, stairs or roads within 2.5 m vertically.
3. Check the minimap and pause map for overlapping blips. Check that an active GPS route is unchanged before, during and after adding the marker.
4. Check approach from several directions, a fast-travel arrival, and a reload in place.
5. Write a private override line. Keep the site disabled until the owner approves it.

## Limitations

The code is offline only. Live rendering, load behaviour, the real overlap with vanilla prompts and N02's actual input are pending. The Club wiring (`main.lua`, packaging) belongs to N01. The root suite runs the location tests and walkthrough.
