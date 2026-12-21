# LOOP2 · Club on ViceHook 0.27.1 · 20 December 2026

The owner asked for the newest ViceHook. The pins move from 0.18.0 to [0.27.1](https://github.com/0x000NULL/vicehook/releases/tag/v0.27.1), tag commit `3f0355f`. The archive SHA-256 matches GitHub's asset digest, and ViceHook.dll and ViceMenu.asi match the release notes. The Club patches to trace.cpp, overlay.cpp, trampoline.c and input.cpp apply unchanged, in both the release and the trip build. The build adds the 15 new upstream DLL sources: bundle, radio, gamefields, keyclaims, entityowners, textures, pose, peddress, plate, updates, picture, catalog, gameatlas, thumbs and handling. ViceMenu still runs Lua mods from `scripts\`, so the package keeps ViceHook.dll, ViceMenu.asi and the phone DLL. ViceLua, ViceLuau, ViceJS, ViceModSdk, the .NET runner, the loaders and vicerpf are not packaged. Every upstream `vh.*` call the Club makes still exists. Plugin manifests are optional, and the phone DLL declares no needs. Offline suites pass; the live check is the next guarded trial.

Player-visible upstream behaviour since 0.18:
- ViceMenu asks once whether to turn on its update check. It is off until the player says yes, and with it off ViceHook makes no request.
- ViceMenu names up to three active mods when an autosave starts (0.24). Misc turns the warning off.
- `giveItem` returns true only when the ped really got the item (0.20), so the debug large-lure log is now accurate.
- 0.27.1 fixes a startup crash in 0.25–0.27.0 seen on larp under Wine and some VODKA setups.

Frame time on 0.27.1: ViceMenu now names a Lua mod whose average frame time passes 5 ms. The first live run named the Club at 11.6 ms, 21 s after the spawn-map grid finished. The cost was the phone refresh, not the fight readout or file reads. Every 4 s while the player moved, and during order cooldowns, the Club rebuilt every fish page. Each rebuild redrew a mini map per species, searched every spawn section for the nearest one, and re-parsed the career ledger for each price. On the host with the private spawn map, a refresh took 79 ms on average and up to 400 ms. The maps and nearest picks are now cached until the player's map cell or position changes, spot picks are linear, and the rank parse is memoised. A refresh now takes 6 ms on average, the other frames 0.4 ms, and all 219 phone writes in the trip test are byte-identical. The Club logs `Club perf <avg> <most>` from the new `vh.perf()` once a minute, so the next live run measures it in the game.

New since 0.18, worth adopting in later rounds:
- **Phone:** `vh.phone.show/hide/is_open/screen` draws a recorded layer on the game's own phone screen (0.24), `vh.phone.home_apps`, `vh.phone.selected_app` and the `phone_select` event (0.26), and `vh.phone.wallpaper_set` (0.27).
- **Drawing:** styled text with outline, shadow, gradient and shrink-to-fit, the game's own fonts (`drawGameText`, `vh.game_atlas`, sharp SDF text), cached layers that draw a whole panel in one call, background blur (0.20–0.21), and `vh.draw.gradient` with exact clip rectangles (0.24).
- **Pictures:** `mapSpriteAdd`, `vh.map_sprite` and `vh.map_sprite_swap` for custom map marker sprites, `vh.ui_picture_swap` to replace a stock phone icon, and `textureReplace` for live texture swaps (0.20–0.25).
- **Input:** `vh.input_claim` declares the Club's keys so clashes show in ViceMenu → Keys in use (0.20). The input-owner stack stops two open menus from both taking one key press (0.21).
- **Game data:** `catalogGet` gives the game's items, vehicles and shop entries as JSON with stable keys (0.21). `vh.item_count` and `vh.shop_items` (0.19) could replace the inventory guesswork for lures.
- **Vehicles:** `entityOwnerSet` tags the quick boat as the Club's (0.21), and per-car speed and turn caps exist (0.24–0.27).
- **Tooling:** `vh test`, the vhsim simulator, a VS Code extension that reloads a Lua mod on save, `captureScreen`, the console `bundle` for bug reports, and fault reports that name `module+offset` (0.19–0.21).

# LOOP2 · Club on ViceHook 0.18.0 · 19 December 2026

LOOP2 moves the build pins to [0.18.0](https://github.com/0x000NULL/vicehook/releases/tag/v0.18.0) at `a822b7b`. The archive SHA-256 matches GitHub's asset digest, and ViceMenu.asi matches the release notes. The Club patches to trace.cpp, overlay.cpp, trampoline.c and input.cpp apply unchanged. The trial's local `giveItemCount` patch is dropped: upstream `giveItem(ped, item, count)` exists since 0.14 and has sent counts correctly since 0.17. The build adds upstream's hidpad, audio, present and textlabel sources. The Lua API from 0.13 to 0.18 only adds calls, and none that the Club uses changed. Offline suites pass; the live check is the next guarded trial.

New since 0.13, worth adopting in later rounds: `vh.hud` prompts and choices for the keep decision, `vh.text_label` for game prompt text, `vh.marker_colour`, `vh.marker_sprite` and `vh.marker_scale` for area markers, `vh.audio`, `vh.on_unload` for marker cleanup, the 0.14.2 mission-poll stutter fix and `vh.texture("game-picture:…")`. Exported `moneyAdd` debits the story wallet as a game transaction, but adopting it needs the same session-bound, idempotent payment rules as the wallet bridge.

# V02 · Club on ViceHook 0.13.0 · 17 December 2026

Compared [0.11.0](https://github.com/0x000NULL/vicehook/releases/tag/v0.11.0), [0.12.0](https://github.com/0x000NULL/vicehook/releases/tag/v0.12.0) and [0.13.0](https://github.com/0x000NULL/vicehook/releases/tag/v0.13.0) against V01. Verified tags, GitHub attestations, archive and binary SHA-256. [Build pins](../scripts/build-release.sh) select source `253970c` and the matching stock menu. [Notices](../NOTICE.md) cover the MIT release and compatibility headers. Keep the Club patches and V01 landing rules. 0.13 adds compatibility hosts, ped kits and archive jobs. Skip installers, loaders, extra plugins and game-file changes.

## What to try next, in order

1. **Shop and controller.** [Lua UI](https://github.com/0x000NULL/vicehook/blob/v0.13.0/docs/lua-api.md) can present the packaged counter. It still needs a host to install `vh.club_counter` and verify eligibility. `vh.pad()` merges pads. Block every active frame (pad covers only D-pad, A/B), release with `vh.ui.focus(nil)` and recheck held buttons on return. Retire on focus loss or tick gaps.
2. **Marker cleanup.** Use a non-waypoint style explicitly. [Lua ownership](https://github.com/0x000NULL/vicehook/blob/v0.13.0/menu/luahost.cpp#L1166-L1171) helps on disable/reload but forgets the ID before removal succeeds. Keep failed removals pending on the script thread. Verify both maps, existing routes and reload after a gap.
3. **Phone.** [Tile insertion](https://github.com/0x000NULL/vicehook/blob/v0.13.0/examples/phone-app/src/plugin.cpp) does not prove selection or supply rendering. Keep both local apps. Test close/reopen and focus separately.
4. **Evidence and quests.** [Mission events](https://github.com/0x000NULL/vicehook/blob/v0.13.0/src/events.cpp) infer a held flow at 500 ms intervals. Unknown reads and manual saves leave gaps. Neither events nor pad input prove owner, pass, Keep or payout. Use events, timers and the new drawing calls for quest hints only.

## V02 checks

The offline suite including phone, historical trials, release package and 16 build checks passed. All 101 stock export names matched. The Windows regression checks off-thread watcher rejection and four rows from five landing sequences. Under Wine both builds failed three duplicate-DLL checks, two import diagnostics, four Direct2D masks and one font check. Upstream Lua also missed one rounding expectation. Verify loaded paths and use the software overlay here.

Two disposable VODKA 0.7.5 launches on PE 1794606036 mapped exactly one Club hook, the official menu and the local phone. ViceMenu opened and closed. The owner confirmed controller play and both phone apps. One released Stoplight Parrotfish (1 lb 13 oz) produced one landing and 10 XP. A fresh session regenerated phone actions with identical journal, ledger and logbook. Both services exited successfully with the existing one-second suspension timeout. ViceMenu read every setting and moved time defaults into the built-in Time mod.

Local SHA-256 for `bbc4451` (menu digest in the build pins)

* Club ViceHook.dll `9f8b40fcea63cdd05740ac8aa1097762ff52a0b71d55891a637d2b348c7c7a44`
* club_phone.dll `a40c5bf640caf01a6a07bbde1d04121cf184a91e614200a732860a9fd1357c6e`

Original runtime, data, prefix, cache and launcher package matched their file lists, hashes and links after restoration. Rehearsed 0.10.1 → 0.13.0 → 0.10.1 on copies before promoting the tested package. The isolated default retains the original ledger and INI. Use the private V02 checkpoint for downgrade, swapping both runtime and package while idle. Preserve later progress before any downgrade.

# V01 · Club on ViceHook 0.10.1

Offline story mode, Xbox Series 1.0.2.1 (PE 1794606036). The [release](https://github.com/0x000NULL/vicehook/releases/tag/v0.10.1) targets that same build. See [notices](../NOTICE.md). No installer, optional packs or other mods are needed.

## Provenance and reuse · 16 December 2026

Compared the Git tags with the GitHub releases, downloaded the three intervening and target Windows x64 archives and verified the published asset digests, checksum files and both extracted binaries. Tags below resolve to commits. SHA-256 values in each row are for the archive, stock ViceHook.dll and ViceMenu.asi respectively.

| Release and source | SHA-256 |
| --- | --- |
| [0.9.1](https://github.com/0x000NULL/vicehook/releases/tag/v0.9.1) · [55c9e14022916b235c82b52831ae89489f746758](https://github.com/0x000NULL/vicehook/tree/55c9e14022916b235c82b52831ae89489f746758) | `0b6c9c6c129ca954ed0a4e02f0c4e2cb16fc832214a157d0a21dc8a090c149a6`<br>`c9ae4e5ced8bfedee8fc0d67368f4afb9c897617d7a53eb7aa0c94e45fbcf7ea`<br>`426dd66b044658fd442bd3ede30814c69459650349499201bbd20327bbdf79de` |
| [0.10.0](https://github.com/0x000NULL/vicehook/releases/tag/v0.10.0) · [a1577ed85025cd7f40e9109dd2668d3e6b122528](https://github.com/0x000NULL/vicehook/tree/a1577ed85025cd7f40e9109dd2668d3e6b122528) | `47d0497a4c0b91bc5a308233564d52d322ee87d133654d9b31c215002b097b1e`<br>`cff9d6d2a8a3e9999db6e93fe8c7d5f8e27f4dbb9f1ccacd666eaac42fa960bf`<br>`a3ba4a9fc2ba8653cb9dd162f6d7d61c78aabeb86baa28b32fe8c7b4d1ff9552` |
| [0.10.1](https://github.com/0x000NULL/vicehook/releases/tag/v0.10.1) · [01ab1838b89446963f27db5faad2a047b6cb1138](https://github.com/0x000NULL/vicehook/tree/01ab1838b89446963f27db5faad2a047b6cb1138) | `06f5d2b45794b29a897557b386f3b77536f2192fe7f48bf83df447814d984616`<br>`12ac223233cce38eee97a0dc7c6c48bf5e71544c02b370b1b7abf786e55c2e32`<br>`659bb6c4c77180221fc17cf387d4f323c910ef39299521c6c76aab950f0f8ee7` |

0.10.1 annotated tag `eba0c506a6429242405f570a1e42194c413d147e`, tree `50f1af1f8c701b341ea2a5323456b800424594ae`. Use the source pin and the matching menu. The installer can overwrite a custom hook. Keep upstream MIT, MinHook BSD and HDE notices, NativeDB CC BY 4.0 attribution and the Lua MIT notice with the package. The GPL phone stays separate. A GitHub search for ViceHook fishing returned [EasyFishing](https://github.com/Koma431/GTA6-EasyFishing/tree/5356af64d990539f43f6754773cb7d843b0d31d6) (MIT). Its fight modifiers do not replace the landing journal. No code imported. See [prior art](prior-art.md).

## Port decisions

* [0.9.0 baseline](https://github.com/0x000NULL/vicehook/tree/c4f35328796b0b5119c0e2b1412a7839b10870fe) stays available to E01b through its frozen preparation script. E02d keeps its original archive check. Historical marker, reeling and tension builds still select their original SDK by default. The Club Lua minimum remains 0.9.0 for those tests.
* 0.9.1 introduced duplicate detection, key settings, deferred notifications and the model-change save guard. Keep those checks. 0.10.0 added watchers and changed overlay ownership, scaling and repainting. 0.10.1 restores game-window ownership on Wine X11 to keep the overlay visible over borderless fullscreen. The Club sets the catch toast to 15 seconds at first visibility. Other toasts retain upstream timing.
* [trace.cpp](https://github.com/0x000NULL/vicehook/blob/01ab1838b89446963f27db5faad2a047b6cb1138/src/trace.cpp) now has its own atomic trace flag. The observer sits inside the watcher dispatcher, after the save hold, and only on an active Club slot outside explicit tracing. Tracing a landing native can still miss a catch. Avoid manual traces during play. The game handler runs once. Stopping either trace mode and dropping plugin watchers preserve active Club slots. The bridge runs after held saves are serviced. No changes to the three landing IDs, two-cell identity, 250 ms correlation, ten-second suppression, 32-row journal, prompt switch, wallet signatures or Lua authority.
* The Club hook reports a development build. The 63 exported names matched stock. The phone DLL and Lua scripts come from this branch. The old experimental native Keep handler is outside the release build. Its flags do not enable it. No transaction, inventory or mission writer was added.

## API limits

[0.10.1 C++ SDK](https://github.com/0x000NULL/vicehook/blob/01ab1838b89446963f27db5faad2a047b6cb1138/sdk/inc/main.h). Resolve optional exports individually on earlier builds. None of these APIs is newly wired into gameplay.

| API | Use and remaining check |
| --- | --- |
| mapMarkerAdd, mapMarkerAddForEntity, mapMarkerMove, mapMarkerName, mapMarkerRemove | Script fiber only. Moving stops following. Names use game labels. Reload clears markers. Verify M02 on both maps with another owner and an existing route, including invalidation after load or ID reuse. [Issue 58](https://github.com/0x000NULL/vicehook/issues/58) reports misleading off-thread success. |
| nativeWatch | Up to four post-call watchers per native. Game calls only. Concurrent callbacks must return immediately without native calls, writes or I/O. Reload forgets them. The callback lacks the original result count. Before replacing the built-in observer compare original arguments, results, dropped callbacks, duplicate suppression and reload gaps across matched sessions. |
| phoneAppAdd, phoneAppRemove, phoneAppShown | Up to six extra tiles within 16 total, applied on reopening. Shown counts insertions. Focus, naming, selection, rendering and input still need a host. Test collisions and close/reopen focus ([issue 59](https://github.com/0x000NULL/vicehook/issues/59)) before replacing either local tile. |
| getFlowState, getFlowActiveNodes | Sample sparingly on a script fiber. A failed read is unknown. A stopped runner can also be non-ticking. Compare independently labelled missions, transitions, reloads and free roam before gating credit. No setFlowRunning, jumps or other flow writes. |
| unloadHandlerRegister | Short ordered callbacks before plugin reload, with no waiting. They do not run on process exit. Verify cleanup on faults, reload during active callbacks and repeated registration before relying on them for ownership. |

## Local evidence

* `./test.sh` before the port and `./test.sh --phone` after it passed, including 53 Python and 34 SDK tests, the Lua host and six-screen render inspection. Standalone keep/trial, reeling, tension and tension-native tests passed. The E01b and E02d 0.9.0 packages built. The markers, reeling observer, fight trial and tension sink compiled against both SDKs. The Windows tension preview matched its golden frames.
* `./scripts/build-release.sh`, `unzip -t`, extracted SHA256SUMS, exact mod file list, upstream notices and phone source passed. Supplying the 0.9.0 zip to the production build failed the digest check as intended. The local PE and cached image matched the 16 checks in check-build.py. The upstream offline scan found 6,820 handlers.
* [Windows regression](../tests/vicehook.cpp) under Wine passed twice in succession after fixing temporary-directory reuse. The test delivered four journal rows from five synthetic sequences, with all 15 original calls and two watcher callbacks. The upstream dirty-region test passed 180,000 changes. Its overlay test passed with the patched overlay, including delayed visibility.
* Wine limitations in the upstream [selftest](https://github.com/0x000NULL/vicehook/blob/01ab1838b89446963f27db5faad2a047b6cb1138/tests/selftest.cpp) and [reloadtest](https://github.com/0x000NULL/vicehook/blob/01ab1838b89446963f27db5faad2a047b6cb1138/tests/reloadtest.cpp) matter for installation. With the menu and SpawnLab fixtures present, the self-test passed 124 checks but failed three duplicate-copy assertions with **both** the official and Club DLLs. A second same-named DLL in another directory can start under Wine. Check loaded paths. The reload test passed 30 checks including unload ordering. Two missing-import diagnostics failed with both patched and unmodified sources when Wine returned 317 instead of Windows error 127. Do not rely on the warning to detect incompatible plugins.

## VODKA 0.7.5 trial

Tested Club commit `3e5a417` on build `926b76cb0a93-20261215054955`, Series S mode, Proton Experimental, Wine X11, watched phone launcher, CLUB_PHONE=1 and LARP_TRAINER=1. The subsequent test-only temp directory fix rebuilt an identical hook. These are local fingerprints, not universal build outputs.

| Loaded file | SHA-256 |
| --- | --- |
| Club ViceHook.dll | `3f203942c196f65012a1913bc7b6eb3b5594a0301e9e4b2f963881d15238d044` |
| club_phone.dll | `206da4f3378ea37fb316fd07b9bd48620184cb98e7c35bdcf95c2bca636ccbbb` |
| ViceMenu.asi | `659bb6c4c77180221fc17cf387d4f323c910ef39299521c6c76aab950f0f8ee7` |

Before staging, verified the VODKA executable against its archive, the old launcher package against its manifest and the installed modules against local logs. The 0.9.0 default was an experimental Keep build. The launcher had a different 0.9.0 Club package. Backed up both. Verified independent copies of runtime, data, prefix and warmed cache before testing. Preserved the INI, bindings and probe switches. Parked a previous ViceConsole.run that would replay prompt edits against old handles. No primary profile was loaded.

1. **Gameplay.** The title accepted Enter. End opened and closed the rendered ViceMenu overlay. All existing INI settings parsed. The disposable INI gained only walkOnWater=0. One Lua mod ran. Ten optional prompt observers, wallet support and automatic landing readiness were logged. One hook, one phone module and the menu shadow copy were mapped. The owner confirmed controller play and both phone views after one landing. A Stoplight Parrotfish at 1 lb 5 oz appeared once in the journal and Lua, first in both Overview and Catch Log. The count rose by one and XP by ten. Pending credit stayed constant. No purchase, claim, mission or native Keep test.
2. **Warm relaunch.** Used the same disposable trees. The title again needed Enter. The Club was ready in 21 seconds from that input and free roam was visible within 28 seconds. A new session regenerated the phone view with the same catch. The ledger and logbook matched the first exit byte for byte. No replay. The prior 0.7.5 checkpoint measured 31 seconds to free roam. Title wait and input timing differ, so this is not a speed comparison.
3. **Exit and logs.** Both window closes ended with service result success and idle collectors. Each VODKA log reported that suspension exceeded its one-second wait, as did both prior 0.7.5 runs. This verifies normal process teardown, not completed suspension or save durability. Zero ERROR lines and zero first-chance exceptions in either trial. The old experimental hook logged seven first-chance exceptions around its landing and none on relaunch. Different hooks and one catch cannot establish a fix. Neither trial reproduced the first E02d black screen.

## Restore and downgrade

On the isolated machine use the private V01 checkpoint. Stop the game and confirm the services, collectors and prefix users are idle. Return the original runtime, data, prefix, cache, launch package, play log and latest-session link after the trial. Compare relative file sets, SHA-256 and symlink targets. Rehearse promotion and rollback on copies. Promote from the verified package only, never copy a played profile back.

For a downgrade restore both the archived runtime and the matching launcher package. Restoring only the DLL lets the next phone launch overwrite it. The immediate rollback checks both trees for changes before swapping. If either has changed, preserve current progress, receipts, settings and logs separately and reconcile against the backup first. Never put a managed ledger under an older writer or replay an uncertain payment. Leave the game data, cache and prefix in place. Keep console experiments inactive during ordinary play.

**V01 outcome.** All four original trees and the original launcher package matched their manifests after the trial. The game folder listing, launcher scripts, play log and latest-session link matched the baseline. A separate copy completed the 0.9.0 → 0.10.1 → 0.9.0 rehearsal. With the slot idle, the verified Club 0.10.1 package became the isolated VODKA 0.7.5 default and the phone launcher source. Both matched the tested mod manifest. The old prompt-command file remains archived with a disabled suffix. The original Club ledger and INI were unchanged. The primary profile was never launched. LarpCity, other mods, native Keep and the newly available SDK features remain unverified in live play.
