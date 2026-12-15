# E01b · Live landing and retention trial

**Opt-in research trial. Passive. Not wired into the Club, the release build or the E01a controller.**
It records what the game does around a catch screen so a later native Keep can tell a genuine stow
from a throw, a task clear, a despawn or a screen close. It never decides anything in game.

| File | Role |
|---|---|
| [observer.h](observer.h) | C++17, no I/O. Watched natives, the hot-path filter, a fixed ring and the tick-side correlator (session, landing, screen, ped tag, pad edges, overlay edges). |
| [adapter.inc](adapter.inc) | Windows glue included into the Club's ViceHook by the trial build only. Observers copy cells and return; the ViceHook tick drains, draws the optional lock text and appends `keep-trial.log`. |
| [prepare.py](prepare.py), [build.sh](build.sh) | Trial build from the pinned ViceHook and MinHook revisions. Runs the root prepare.py unchanged, then writes trial copies of observer.inc and bridge.inc into `.build/keep-trial/out`. Reproducible (`/Brepro`). Installs nothing. |
| [replay.py](replay.py) | Classifies each screen in a log as `release`, `stow-signal` or `unknown` and lists consistency checks. |
| [test.cpp](test.cpp), [test_replay.py](test_replay.py), [test.sh](test.sh) | Synthetic native sequences through the real filter, ring and correlator, written as fixture logs and classified by replay. |

```sh
capabilities/keep/trial/test.sh                  # offline, C++17 and Python 3
CLUB_ENV=… capabilities/keep/trial/build.sh      # Windows trial package under .build/keep-trial/package
python3 capabilities/keep/trial/replay.py captures/E01b/session/keep-trial.log
```

The trial is active only with `keep-trial.on` beside the Club `main.lua`. Its first line `lock=no-pass` or
`lock=full` draws an informational line on ViceHook's overlay while the catch screen is open:
"Keep locked: … (E01b trial, B still releases)". Anything else draws nothing.

## What it does not do

No native call, ped flag write, prompt creation or deletion, input injection, release hold, file I/O in an
observer, inventory, progression or payment change. The informational lock is overlay text, not a game
prompt, so the A and B bindings are exactly vanilla. A game prompt on A would bind the button
(research/natives.md on the private branch) and was deliberately not created.

## Signals watched

| Native (our label) | Recorded | Use |
|---|---|---|
| `0x17C0A88F751A05B8` catch screen on/off | always | screen boundaries, overlay lifetime |
| `0x80354D9FD1E3C19F` create prompt | Throw Back and Keep actions always, others inside a window | screen ped; a Keep action (`0x1837D675`) created by the game is mission evidence |
| `0x00F6E2618E1D85F7` delete prompt, `0x19FD7C058006B8CD` set done callback | inside a window | prompt clean-up, game Keep wiring |
| `0x0F456975F69039B3` ped flag | flags 8, 16, 32 and `1<<11` always, others inside a window | 32 on = release request; 32 off = proxy for control return; `1<<11` = the dinner mission's Keep flag |
| `CLEAR_PED_TASKS_IMMEDIATELY` | always | a task clear is never a stow |
| `0x48F7582B86E94FA9`, `0x94A25E5BB1EDF88E` UI send/post | inside a window | release-frame UI messages |
| `SET_ENTITY_AS_NO_LONGER_NEEDED`, `DELETE_ENTITY` | inside a window | entity clean-up (pointer argument not read) |
| raw pad A/B (tick, read-only) | inside a window | B to release latency, A presses |
| Club tracker landing sequence (tick) | always | landing binding |

A window runs from screen on to 10 s after screen off. Ped cells stay in the process. The log carries
only `screen-ped`, `other-ped`, `?` or `-`. The ring holds 4096 events and counts drops instead of
overwriting. The log stops at 8 MB.

## Replay rules

The log is split strictly into segments, one per `E01B1` header, so a game session never mixes with
another. A segment is intact only with a valid header (hex session, observers 10/10, a known lock), no
ring drops and no unparsed lines. Screens never span segments.

- **release** needs flag 32 on for the screen's ped. Releasing is the vanilla path, so it is still
  reported in a damaged segment, with `segment-not-intact` under checks.
- **stow-signal** is the only positive stow verdict and fails closed. All of these must hold, otherwise
  the screen is unknown and `refused` lists every failed condition:
  1. the segment is intact;
  2. the screen opened exactly once in this segment and binds a unique fresh landing of this segment (seen at most 15 s
     before, not used by another screen, the same landing on every event up to the closure);
  3. exactly one Throw Back prompt, bound to the screen ped, and none for another ped;
  4. a Keep action prompt (`0x1837D675`) that the game made for the screen ped, with its done callback,
     before the flag;
  5. the `1<<11` flag on for the screen ped after that prompt;
  6. the first close follows the flag in event order, even on tied ticks;
  7. no release for any ped and no Keep flag for another ped.

  It still needs a live positive control before anything depends on it.
- Everything else is **unknown**, with the reasons seen: task clear, entity clean-up, the flag without a
  game Keep prompt, screen closed or no outcome. Elapsed time and a missing release never count.
- **Mission** is `evidence` when the game offered its Keep prompt and `unknown` otherwise. A missing
  Keep prompt never proves free roam.
- `flag32_clear_ms`, the first clear of flag 32 after the release, is only a **proxy for control
  return**. Control itself is not observed.
- Checks: segment not intact, duplicate release, release for another ped, conflicting or repeated
  Throw Back, overlay shown after the screen closed or never removed, no fresh landing, a landing that
  changed during the screen, unused landings. Repeated screen-off calls are vanilla and only counted
  (`screen_off_calls`), never flagged.

The correlator binds the screen ped to the first Throw Back on a screen. A later Throw Back for a
different ped is logged as `other-ped` and never rebinds.

Offline fixtures cover a B release with recast, A then B, no lock, task clear, despawn, screen close,
60 s with no outcome, the flag without a game Keep, another ped, a conflicting Throw Back, a duplicate
close without a landing, ring overflow, a stale overlay and a synthetic mission-shaped stow. The
synthetic stow is mutated one condition at a time (24 cases, including the five review mutations:
landing removed, Keep prompt for another ped, truncation before the close, a second session header
and a drop before the flag), and every mutation is refused. This is replay logic only, not a live claim.

## Prior art refreshed (15 December 2026)

| Source | Revision | Mechanism | Licence | Decision |
|---|---|---|---|---|
| [ViceHook PR #29](https://github.com/0x000NULL/vicehook/pull/29) peds, blips and the mission flag | merged as [37941fd](https://github.com/0x000NULL/vicehook/commit/37941fdaac886e4600dca92c5c42ed78e609539c), note `docs/research/peds-blips-mission-flag.md` | One VODKA session: `SET_MISSION_FLAG` true then false had no visible effect on map missions; name inferred. | MIT (docs) | Reject the mission flag as mission evidence. Use the game's own Keep prompt on the screen instead. Nothing copied. |
| [ViceHook PR #45](https://github.com/0x000NULL/vicehook/pull/45) `nativeWatch` | merged as [b5d37f2](https://github.com/0x000NULL/vicehook/commit/b5d37f2535c4f66d6ce86541b2248974f10dc60c), after the 0.9.1 release; main at [d637051](https://github.com/0x000NULL/vicehook/commit/d63705171535e75aede55a30ebcf7c2916a08893) | SDK export: a plugin watcher runs after each game-script call to a native, using the tracer's slots. Up to four per native. | MIT | Adapt later. It would let this observer ship as a plain .asi without a modified ViceHook. Not in the pinned 0.9.0 runtime, and the runtime is not upgraded here, so the trial keeps the Club's tracer hook. |
| ViceHook [c4f3532](https://github.com/0x000NULL/vicehook/tree/c4f35328796b0b5119c0e2b1412a7839b10870fe), MinHook [9fbd087](https://github.com/TsudaKageyu/minhook/tree/9fbd087432700d73fc571118d6a9697a36443d88) | pinned as in scripts/build-release.sh | Base of the Club's modified ViceHook. | MIT, BSD-2-Clause | Reuse unchanged through the root prepare.py. Notices ship in the trial package. |
| ViceHook #46, #47, #49, #50 (phone app, map markers) | merged 15 December 2026 | Plugin phone tiles and map markers. | MIT | Not relevant to stow evidence. Noted for P02 and M01. |
| Private e01-native-keep | 2b1ebf1 (read with git show only) | Store prompt on A, B injection, held release and immediate task clear. | project | Not used. Its task clear is exactly what the replay must not call a stow. |

No public GTA VI mod was found that distinguishes a stow from a throw. The searches in
[research/prior-art.md](../../../research/prior-art.md) stand.

## Live results · VODKA 0.7.5, 15 December 2026

One session on disposable copies of the data, Proton prefix, runtime and shader cache. Runtime 0.7.5
(926b76cb0a93-20261215054955), Club ViceHook built from this folder (reproducible, sha256 `d1d4e65e…`)
with the Club Lua files from this commit, ViceMenu 0.9.0, no phone DLL, fresh Club state (no pass) and
`lock=no-pass`. Guarded launcher, offline story save copy. The owner landed two fish, pressed A twice on
the first catch screen, released both with B and recast. No mission was started.

| | Screen 1 | Screen 2 |
|---|---|---|
| Observers | 10/10 | |
| Landing → screen on | 4.64 s | 4.68 s |
| Throw Back prompt for the screen ped | yes | yes |
| Game Keep action `0x1837D675` (mission status) | none (unknown) | none (unknown) |
| A presses on the screen | 2, no flag, screen or prompt change beyond the periodic null delete | 0 |
| B → release (flag 32 on) | 41 ms | same tick |
| Release frame | Throw Back deleted, 3 UI sends, screen off, UI post, screen off, flag 32 on | identical |
| Flag 32 cleared (proxy for control return) | 3.99 s | 4.00 s |
| After the flag 32 clear | flags 16, 32, 8 off, UI post, third screen off, rod prompts (LT `0x3FD59E76`, RT `0xCA2A4B00`, X `0x8C03BE3C`, `0x2FAE7160` and others) created | identical |
| Task clear, entity delete or no-longer-needed in the window | none | none |
| Overlay | on 1 ms after screen on, off 1 ms after the release frame | identical |
| Replay | release, checks ok | release, checks ok |

Ring drops 0, unparsed lines 0, unused landings none. Each landing bound to exactly one screen. The game
calls screen off twice on the release frame and once more with the flag 32 clear, so repeated
screen-off calls are vanilla and the replay only counts them (the first replay flagged them as duplicates,
which was wrong). While the first screen stayed open the script called
prompt delete with a null handle about every 1.3 s. Owner report: all normal. The lock text was readable
but should move a little. **For the next trial, move the overlay** (it sits at 0.875–0.915 of the height,
centred) and confirm the new position live; it is unchanged here because a move could not be checked
without another session. No first-chance exceptions in play.log this time. Teardown Result=success.

Restoration: all four original trees matched their pre-trial manifests (hashes, file sets and links),
play.log and sessions/latest were restored, the game folder listing was unchanged and the installed
ViceHook.dll is the original. The slot is released.

## Evidence and gaps

- **Release is directly observable**: flag 32 on for the screen's ped on the same frame as the screen
  close, after a B edge. Flag 32 clears about 4 s later, together with the rod prompts; this is a proxy
for control return, not a measurement of it.
- **No positive stow control.** The owner started no mission and no natural vanilla stow occurred, so `stow-signal` is
  only checked on a synthetic fixture. Nothing in two releases resembles a stow. A task clear never
  happened in vanilla, so the prototype's immediate task clear is a mod artifact, not stow evidence.
- **Fish disposal is not visible** through `SET_ENTITY_AS_NO_LONGER_NEEDED` or `DELETE_ENTITY` within
  10 s of the screen close. The fish is cleaned up some other way or later.
- **Mission state stays unknown**: no game Keep prompt on either screen, which does not prove free roam.
  PR #29 found `SET_MISSION_FLAG` without visible effect, so the game's own Keep prompt is the only
  mission evidence used, and only as positive evidence.
- **Not exercised**: the full-cooler lock text, a stale view, reload, loss before landing and LarpCity.

### Next discriminating experiment

Play the "Catch some fish for dinner" mission once on a disposable save with this trial unchanged, when
the owner reaches it naturally. Expect a game Keep prompt (`0x1837D675`) with a done callback on the
catch screen. Choose Keep once. The stow signal is confirmed only if flag `1<<11` turns on for the screen
ped, flag 32 stays off and the screen closes. Compare the release frame and the flag 32 clear with the
table above. Do not repeat free-roam B casts. They add nothing new.
