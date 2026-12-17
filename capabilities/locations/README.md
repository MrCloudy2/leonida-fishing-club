# N03 · Multiple suppliers on one map

Offline only. Lua 5.4, no I/O, no game calls, no money handling. Nothing here is wired into the Club yet, and no site ships enabled. Run `capabilities/locations/test.sh` (33 cases plus the walkthrough).

| File | Role |
|---|---|
| [registry.lua](registry.lua) | Sites, private overrides, choosing the active site, generations, stamps, ledger proximity, N02 intents |
| [markers.lua](markers.lua) | One map marker per enabled, measured site on the V02 `vh.marker_*` API, with cleanup |
| [desk.lua](desk.lua) | One E02c counter bound to the active site. Stamps commits and allows Talk (Dot) only at `key_lento` |
| [vh.lua](vh.lua) | ViceHook glue: `attach(vh, reg, markers)` invalidates on `player_spawned`, `player_died` and `mission_started`, and reports removals left unfinished before *Reload Lua mods* (`vh.keep`) without retrying them |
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
