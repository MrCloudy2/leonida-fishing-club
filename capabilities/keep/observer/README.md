# E01d · Keep observer for ViceHook 0.13 (V02)

**Opt-in, passive, standalone.** `ClubKeepObserver.asi` replaces the old custom 0.9 trial hook for the next experiment. It runs beside the V02 Club ViceHook 0.13.0 (`253970c`), records with `nativeWatch` and does not modify ViceHook. It is idle unless `mods/scripts/Club/keep-observer.on` exists and the game is PE 1794606036. It writes `mods/scripts/Club/keep-observer.log` in the E01B1 format with `source=watch`, and [replay.py](../trial/replay.py) classifies it unchanged. Old logs still parse.

```sh
capabilities/keep/observer/test.sh                       # offline, part of capabilities/keep/test.sh
E01D_BUILD=1 VICEHOOK_SRC=<local pin mirror> capabilities/keep/observer/test.sh   # + cross-build, Wine load
capabilities/keep/observer/build.sh                      # package under .build/keep-observer/package
```

| File | Role |
|---|---|
| watch.h | Portable core: lock-free bounded MPSC ring, Collector (watch, drain, stop) and journal parser. It reuses the E01b filter and Correlator. |
| plugin.cpp | Windows glue: watchers, script fiber, unload handler and log |
| build.sh, wintest.cpp/.sh | Cross-build against the pin, import checks, package, and a Wine load/unload with a stand-in host |
| test.cpp, test_observer.py | Threads, loss, stop/reload, journal, 14 fixtures and the live re-run |
| connect.lua, test_connect.lua | Replay verdicts into the E01c reservation, ledger and counter |

## nativeWatch against the needed signals

| Signal | Observable | Notes |
|---|---|---|
| Catch screen on/off `0x17C0A88F751A05B8` | yes | Argument 0. Repeated closes are vanilla. |
| Prompt create `0x80354D9FD1E3C19F`, ped and handle | yes | Action, ped cells 3–4, handle in `ret[0]`. Arguments are copied before the call. |
| Done callback `0x19FD7C058006B8CD` | registration only | The callback firing is script code, not a native. The flag after it is the only trace. |
| Ped flags `0x0F456975F69039B3` (32, 16, 8, `1<<11`) | yes | Release and the dinner Keep flag. |
| Task clear, UI, entity clean-up | yes | Pointer contents are not read. |
| Landing | no (not a watched native) | Read from the Club hook's `landings.txt`, and only for this process session. |
| Player ped | no | `PLAYER_PED_ID` cannot be watched. Identity comes from the Throw Back prompt, as in E01b. |
| Calls by ViceHook or plugins | no | Hidden by design. This includes the Club's own prompt work. |
| Mission | diagnostic only | The game's Keep prompt, plus `getFlowState` logged as `flow` lines. Neither grants anything. |

## Safety and loss

- **Watcher threads** read two atomics, copy cells and return. No native call, lock, allocation or file access happens there. The script fiber drains up to 512 events per frame, reads the journal every 250 ms and the flow every 500 ms, and appends the log.
- **Queue loss** (assumes successful log writes)
  - A full ring, watchers still in flight at stop, and the 8 MB cap each write `dropped N`.
  - Fewer than 10 watchers writes a header-only `observers k/10`.
  - A reload writes a new segment header, so an open screen stays unknown.
- **Unload:** the handler stops collection and drains up to all 4096 queued events. ViceHook drops the watchers and waits for in-flight calls before unloading (`watchersDrop`, `g_inWatch`).
- **Imports:** only `scriptRegister/Unregister/Wait`, `nativeWatch`, `unloadHandlerRegister`, `getPadState`, `getFlowState`, `getGameVersion` and `logLine`, plus KERNEL32. `build.sh` fails on anything else. With `V02_DLL` it also checks them against the tested Club DLL's exports (sha256 `9f8b40fc…`).

## Evidence · 17 December 2026 (offline)

- **Threads:** 4 × 60,000 calls with a concurrent drain. Every call came out as a line or a counted drop, with no duplicates. Overflow reported `dropped 905` exactly.
- **Live re-run:** the private E01b VODKA capture (two releases), pushed through the watcher path, gives the 78 non-overlay lines byte-identical and the same verdicts. The capture is not committed. Use `E01D_LIVE`.
- **Fixtures:**
  - releases: release and repeated close;
  - the synthetic positive: mission-keep;
  - negatives: flag without the game's prompt, task clear;
  - stale identity: no-session landing, another ped's Keep;
  - reordering: callback after the flag, close before the flag;
  - simultaneous prompts: two Throw Backs, two Keep prompts;
  - lost records, a second close and a reload mid-screen.

  Only mission-keep is a stow-signal.
- **E01c connection:** a release becomes the authority's final `CANCEL release`. Mission evidence makes that landing vanilla on the native path and refused on the phone, even with injected stow. The next free-roam landing is unaffected. Unknown verdicts change nothing, and no replay row is ever stow evidence. This surfaced an E01c bug: the native mission check never received the landing (`local auth` scoping). It is fixed, with a regression case.
- **Build:**
  - `.asi` sha256 `a42c44d6…`, the same across two builds.
  - Under Wine in a private prefix, the stand-in host loaded it and got 10 watchers. 2000 calls from four threads were kept and one release was logged once.
  - After unload nothing was logged, and replay gives `release`, segment intact.
- **Regression:** root `./test.sh` passes.

## Missing boundary

No observable signal grants a free-roam keep. The done callback itself cannot be watched. A stow after a mod-held release has no candidate native. The strongest passive alternative is implemented here: the game's own Keep prompt, its callback registration and flag `1<<11` for the screen ped, bound to a fresh landing of this session in an intact segment. It is a mission diagnostic only. `connect.lua` turns it into mission evidence, which can only block.

## Next trial: natural dinner mission (owner gameplay)

1. Start from the V02 isolated default on a disposable save, at the "Catch some fish for dinner" mission when the owner reaches it naturally.
2. Stage only `package/mods/ClubKeepObserver.asi` and `keep-observer.on`, after checking SHA256SUMS. Check ViceHook.log for `observing, 10/10 watchers`.
3. Land a fish and choose the game's Keep once. Optionally do one free-roam B release for comparison.
4. Close the game, then copy `keep-observer.log` privately and run `replay.py`.
5. A pass needs a `stow-signal` with `mission=evidence`, flag 32 off and the segment intact.
6. Remove both files and restore as in V02.

A pass confirms only the mission control. Free-roam Keep stays off.

## Prior art

Searches for `nativeWatch` users found only GTA V's Native Watcher (ScriptHookV, unrelated) and the VISE wiki (MIT, no watch API). The design follows ViceHook's own `nativeWatch` contract and its in-tree phone watcher (MIT). No code was copied, so NOTICE.md is unchanged. The package ships the ViceHook licence and notice.
