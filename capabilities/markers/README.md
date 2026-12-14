# M01 · A temporary native map marker

Standalone story-mode experiment for Xbox Series 1.0.2.1 (1794606036). One ViceHook script owns a coordinate blip. The player's GPS destination is separate. No Club files, keyboard bindings, shop, purchases, proximity logic, saved destinations or renderer. See [research and reuse](../../research/prior-art.md#m01-follow-up--14-december-2026) and [licences](../../NOTICE.md).

## Run on a disposable profile

1. Run `./test.sh` from the repository root. Follow [Windows build setup](../../docs/development.md) for clang-cl, lld-link and CLUB_ENV. Set VICE_SDK to the extracted ViceHook 0.9.0 SDK directory containing inc/ and lib/. Run `./capabilities/markers/build.sh`. This builds only .build/M01.asi.
2. With the game and both launcher services stopped, back up the isolated mods and data directories and use a disposable copy. Use stock ViceHook.dll and ViceMenu.asi 0.9.0 with M01.asi beside them. Verify staged hashes. Reserve mods/M01.txt for this demo. For the Lua reload check, put `vh.log("M01 Lua sentinel",vh.session())` in mods/scripts/Sentinel/main.lua. Launch the isolated story profile with the phone disabled.
3. Wait for free roam and `M01 ready` in ViceHook.log. From the isolated mods directory, run e.g. `printf c > M01.tmp && mv M01.tmp M01.txt`. Send one letter at a time. Wait for each log result before sending another. The fiber polls at 250 ms intervals and may stop ticking in pause menus. It consumes the file and discards stale input at startup. No durable command replay or acknowledgement protocol.
4. Use D-pad Down for the minimap and Pause → Map for the full map. Return to gameplay before each command. Repeat with ViceMenu → Lua mods → Reload Lua mods while visible. Use `d` before changing character, loading a save, disabling the plugin or using Insert. Close the game and restore the isolated directories to roll back.

| Input | Effect | Retained state |
|---|---|---|
| p | Probe existence and coordinates, report waypoint and route flags | No allocation |
| c or b | Create objective dot or experimental store-style point (boat sprite requested) at player + (32,0,0) in world metres | One private ID, player reference, style and position. Duplicate creation does nothing |
| m | Move +32 along world Y, keeping X and Z | Same ID. Probe to verify readback |
| h | Remove by pointer and require absence | Hidden, no ID. Retains position, style and owner |
| s | Recreate only from hidden | New ID at retained position. A failed creation stays hidden |
| d | Remove visible marker or forget hidden descriptor | Empty. Repeated disposal is harmless |
| Lua reload | Native fiber stays alive | No import, recreation or saved handle |
| Lost ownership or unconfirmed removal | Stop all mutations and new allocations | Restart game. A residual may remain until exit |
| Process restart | No saved marker state | Empty |

The SDK packs X and Y in one cell and Z in the next. The plugin uses lower-case joaat style and sprite names. Relative offsets ignore heading, roads, water and ground height. Inspect both map views because a valid handle and position alone cannot prove rendering.

## Ownership and integration

Keep add, sprite, move, coordinate readback, existence and pointer removal together on a ViceHook script fiber. For Lua expose opaque per-mod tokens with a session generation, create(position, style, sprite), move, hide, show, inspect and dispose. Never accept a raw ID or pointer from a client. A 16-byte aligned cell containing the zero-extended ID allows HUD::REMOVE_BLIP to write back safely. Test the original ID with DOES_BLIP_EXIST before declaring success. No native calls from DLL detach.

This prototype checks the full player reference, existence and exact XYZ before mutation. It never adopts a disk handle. A process-local claim blocks another allocation across a plugin reload with an outstanding claim. Full ASI reload can strand a visible marker until restart. A matching recycled ID at identical coordinates for the same player is indistinguishable with these SDK queries. The player reference is not a save-slot key. Require a stronger generation/ownership guarantee before general multi-mod use, and an unload callback on the script fiber before supporting hot unload. Keep the command file and verbose local diagnostics out of a production API.

For a supplier, choose style and sprite independently of game logic. Verify legend text, zoom, overlap, an existing active GPS route and coexistence with ViceJobs and Kerosene before integrating. Keep purchases and proximity independent of visibility. Multiple suppliers need separate capacity tests.

## Local evidence · 14 December 2026

CachyOS, VODKA v0.7.0 via Proton Experimental, Series S mode, stock ViceHook and ViceMenu 0.9.0, M01 and the log-only Lua sentinel. CLUB_PHONE=0, LARP_TRAINER=1. Both service and game process checks preceded staging. Used the watched launcher with a disposable copy of isolated data and a fresh mods directory checked against a SHA-256 manifest. Original directories set aside. No game assets, saves or captures included. References below are relative to the ignored captures directory.

- **09e8084** · run1.log, map0, map1, radar, mapMoved, mapH1, miniD1 and mapD1. One pink objective appeared. Duplicate create kept the same ID. Moving increased Y by exactly 32. Reload Lua mods ran the sentinel again in the same session and the probe read the same ID and moved position. Both scale calls returned false. The dot remained on the pause map at zero. Pointer removal reported absent and the dot disappeared from both views.
- **cbefc94** · run2.log and paired mini/map PNGs. Restart baseline B was empty. Sequences A → AM → AH → AS → AD and C → CM → CH → CS → CD correspond to create, move, hide, show and dispose. In both cycles the pink dot moved, disappeared, returned at the moved position and disappeared again. Four successful allocations matched four existence-checked removals. No visible accumulation. Use end2 for the last minimap, as the HUD had faded in miniCD. The second disposal was followed by an empty probe. Nearby vehicle and home symbols and the visible category strip remained in place.
- **8a43e23** · run3.log and paired Restart, Boat, BoatM, BoatS, BoatD and Final screenshots. Fresh process started empty. The same numeric ID appeared in two different sessions, reinforcing the need to reject persisted handles. Command b requested blip_style_store with blip_boat. After two moves (+64 Y), a small white square appeared on the pause map and returned after hide/show. It disappeared on disposal. No recognizable boat, reliable minimap symbol or new category established. The objective control then passed create, move, hide, show and disposal with one pink dot on both views and an empty final probe. Use c for the working demo. Keep b diagnostic only.

All logged probes showed inactive waypoint and route flags. No existing route was available for a preservation test. No visible or existence-reported residual in completed cycles. This measures our handles and visible symbols, not global pool memory. Only ViceMenu and the sentinel coexisted with the probe. No LarpCity, Club-fork, hot ASI reload, character transition or third-party marker-mod test. Closed the last session and restored the original isolated mods and data directories. No primary save used.

Offline verification passed with `./test.sh`, a separate C++17 address/undefined sanitizer run of test.cpp and `./capabilities/markers/build.sh`. The stub covers duplicate creation, unavailable API, missing or changed player, stale handle, replaced coordinates, reload interlock, creation failure, retry state and failed teardown. Smallest next test is a disposable free-roam session with an existing route and a second marker owner. Compare its route, marker and legend before creation and after disposal.
