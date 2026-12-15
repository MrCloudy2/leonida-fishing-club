# F04c · Physical input versus processed reel response

This offline replay joins the controller with the game's processed reel input and line response. It also includes one short read-only stick trial on the guarded disposable VODKA setup. Nothing writes to the game. There is no scaling, no progression, no automated fishing, no forced loss and no EasyFishing. The replay is [response.py](response.py) and its synthetic tests are in [test_response.py](test_response.py).

## Result

| Input path | Fights | Verdict |
|---|---:|---|
| Button (raw setting 1) | 8 | **Supported, observational only.** Each processed onset followed a physical X edge within one tick. There were no false positives in matched neutral windows. The 38 fully observed releases left a latched tail of 1.2–1.7 s. |
| Stick, full vector (raw 0, F02 probe) | 2 | **Insufficient.** Clockwise rotation usually coincided with inward input. Holding the stick still gave mixed results. Three observed releases took ≤ 59 ms. Only two hooked fights. |
| Stick, magnitude only (raw 0, F04b) | 3 | **Insufficient by construction.** Magnitude alone cannot show rotation. On 162 of 901 deflected ticks the processed input was zero. |
| Raw setting 2, any non-player task | 0 | Untested |

**Scaling: no-go.** The evidence supports a narrower hooked inward path that a later adapter could target. It cannot show that the path belongs exclusively to the player. Ownership, mission exclusion and cleanup remain blocked as in [F04b](observation.md#integration-decision).

## Prior art and reuse · 15 December 2026

| Source (pinned) | Finding | Decision |
|---|---|---|
| [EasyFishing 5356af6](https://github.com/Koma431/GTA6-EasyFishing/blob/5356af64d990539f43f6754773cb7d843b0d31d6/EasyFishing.cpp), MIT, release v1.0.0, unchanged | Reel scaling via the shared coefficient | Not loaded, nothing copied. Its single-coefficient write cannot separate the tail, stick direction or fish pull measured here. |
| [ViceHook baeb45c](https://github.com/0x000NULL/vicehook/tree/baeb45c9808c0c88f282f239c06ed4e7868732cb), MIT, release 0.9.1, unchanged since F02 | Pad snapshot API unchanged | Stock 0.9.0 DLL and SDK as in F02 |
| [ragetools/vi-natives a8b3491](https://github.com/ragetools/vi-natives/blob/a8b349159fd28da7a86da203204b39dc5d92173c/natives/TASK/_GetFishingReelInput.md), no licence | Names 0x790A5E6474E3089F `_GET_FISHING_REEL_INPUT`, with task flags +0x3C0 bits 0x40/0x80 and value +0x808. Also lists `_GET_HOOKED_FISH_STATE` (task +0x3CC). | Independent corroboration of the F04b derivation only. No text or code reused. The hooked-state field is a lead, not read here. |
| [VISE e3be05e](https://github.com/letilav0/VISE/blob/e3be05ee3bf494edc08623b4a35f9392225013b2/docs/re-shards/graphics-script-tasks-1.0.2.1.md), MIT | ABI tables for the hold setting, the hooked-state getter and the bait setter. No input semantics. | Cross-check of signatures only |
| [cartier_gta6_fishes](https://github.com/wellcosta-dev/cartier_gta6_fishes), no licence | FiveM inventory icons | Unrelated |

GitHub searches for GTA 6 / GTA VI fishing, ViceHook fishing, the getter's ID and the hold setting found nothing further. No public input-response dataset was found.

## Method

Each row is one script tick from the F02 probe ([trial.cpp](trial.cpp)) or the F04b probe ([observe.cpp](observe.cpp)). The game timer orders events. The wall clock detects stalls.

- **Physical input.** Button mode uses XInput X from the pad snapshot. Stick mode with F02 vectors counts a tick as active when the right stick is deflected at least 16,384 at both ends and turns at least 5° in the tick. It is *held* when deflected without turning and *neutral* below 8,000. F04b logged magnitude only, so deflection is the best available proxy there.
- **Processed input.** The signed getter output is classed as inward (direction bit 1, positive), outward (bit 2, negative) or zero. **Line response** is the per-tick change of the candidate line value. Calm and struggle come from rod flag bit 3.
- **Timing uncertainty.** An edge first seen at row i happened in (t[i−1], t[i]]. A lag is therefore reported as a lower and upper bound, never a point. A wall or game gap above 150 ms, a probe restart, an unknown pad, or a change of epoch, mode or phase ends the measurement. Nothing is interpolated.
- **Windows.** For each hands-off tick the replay bounds the time since the last physical input. Under 2 s is a *tail*. At least 2 s is a *steady* neutral window. A run with no input yet is *never*. A held or unknown stick makes the window unknown. *Matched neutral* compares tail and steady rows only within the same fight and the same calm or struggle state.
- **Player-only path test.** The test contradicts the path if any of these occur: a processed onset while the player is known hands-off at both ticks, any nonzero processed input in a steady neutral window, a processed rise more than 250 ms after the last input, an onset later than 250 ms, a release tail of 2 s or more, or more than 5% of active ticks without a response after 250 ms. Support requires at least three fights with observed boundaries, three releases measured through zero, a coupled onset, complete pad and getter samples and steady windows. Logs are numbered in argument order to distinguish identical filenames. *Supported* only means the observed processed input is explained by the observed player's physical input.

## Evidence used and excluded

| Source | Used | Excluded and why |
|---|---|---|
| F02 session 1 and 2 (button, full pad) | 7 fights, all landed | attempt0 (failed closed), attempt1 (pad lost), `*-live` partial copies (duplicates) |
| F04b run 2 | 3 stick fights, magnitude only | 3 button fights with no button state logged. run1 had no fishing task. |
| F04c session 1, new | 2 stick fights and 1 button control, all landed, complete pad | Two stick casts got no bite. Raw setting 2 was never selected. |

## Live trial · 15 December 2026

Run on base commit 589091b. The probe was `F02.asi` built from unchanged [trial.cpp](trial.cpp) (last changed in 2c43810), SHA-256 `ae0eab91f2e056c5169fbf7eb85d7cc5a248640411cb8107d0c2ce6d69b88b22`, with stock ViceHook 0.9.0 `09a195f4…1541`. The build is not byte-reproducible, so its hash differs from the F02 binary. The setup was CachyOS, Proton Experimental, VODKA in Series S mode, Xbox 1.0.2.1 / 1794606036, and the watched launcher with `CLUB_PHONE=0`. All 11 fingerprints passed. Tunables matched F02 (shake 0.5, reel coefficient 0.75).

Before staging, both services were inactive and no game process was running. The isolated data and mods matched the post-F02 manifests. New F04c stage and restore scripts set the originals aside intact, hashed them and played a link-free disposable copy with only ViceHook and the probe. The old restore scripts were not run. The game started directly in free roam, so no menu automation was needed. Launch, probe check, live phase and pad monitoring, window close, log capture, restore and hash verification were scripted. The owner played by hand on a Steam Controller with the small lure. A local timer page cued four phases: rotate, hands off, held still, reverse.

| Cast | Setting | Result |
|---|---|---|
| 1 | stick | Hooked. Rotate, release and hold pattern. Landed (12.1 s). |
| 2 | stick | No bite |
| 3 | stick | Hooked. Normal rotation. Landed (7.5 s). |
| 4–6 | stick | No bite (phase 8 or 13 back to 4) |
| 7 | button | Hooked. Tap and pause control. Landed (33.1 s). |

The log has 8,528 rows with no fault, no limit and no crash. Hooked ticks had a median of 48.5–51 ms and a maximum of 67 ms. The window was closed after the owner confirmed. The restore script ran once. Both directories matched the pre-stage manifests, which are identical to the pre-F02 manifests. The probe was absent and the slot was released. Logs, the replay output and the cue page are private under ignored captures/F04c/.

## Measurements

```sh
python3 capabilities/reeling/response.py captures/F02/session1.log captures/F02/session2.log \
  captures/F04b/run2.log captures/F04c/session1.log
```

### Button mode (8 fights)

| Measure | Result |
|---|---|
| Processed onset after an X edge | 45 of 45 measurable within one tick. Bounds 0 to 38–119 ms, median upper bound 59. 380 further presses arrived while the input was still positive. |
| Physical input without response after 250 ms | 0 of 906 ticks. The 14 zero ticks are first-tick latency. |
| Processed onset while hands-off | 0 |
| Release to processed zero | 38 uncensored releases. Lower bound 1,209–1,585 ms, upper bound 1,333–1,682 ms, medians 1,277 / 1,391. A re-press cut 385 releases first. |
| Shape after release | Input ramps about 0.1 per tick while held, is lifted to a 0.3 floor, holds about 1 s, then decays to 0 |
| Release to line no longer shortening | Medians 1,262–1,375 ms. Minimum 0–61 ms when a struggle lengthened the line at once. |
| Tail rows with inward input | 1,717 of 2,104 |
| Matched neutral, calm | tail inward 651 of 845, steady inward **0 of 165** |
| Matched neutral, struggle | tail inward 711 of 892, steady inward **0 of 334** |
| Line rate in units/s (calm / struggle) | Pressing −1.57 / −1.57. Tail with input −1.02 / −0.85. Steady neutral −0.01 / +0.08. |
| Hook carry-over | 3 of 8 fights entered the hook with positive input from a lure-phase press |

### Stick mode with vectors (2 fights)

| Measure | Result |
|---|---|
| Clockwise rotation | inward on 209 of 211 ticks |
| Deflected, not rotating | zero on 42 of 50, inward 7, outward 1 |
| Not deflected | zero on 116 of 116 |
| Processed onset | 4 measured, upper bounds 49–104 ms. Two more began as the stick entered deflection, with rotation unmeasured (one −0.92, one +0.22). |
| Release to processed zero | 3 uncensored, upper bounds 47–59 ms. No latch. |
| Steady neutral false positives | 0 of 43 (struggle only, no calm steady window) |
| Line rate, rotating (calm / struggle) | −1.91 / −1.85 units/s |
| Lure phase, not hooked, diagnostic | Counter-clockwise outward on 81 of 83 ticks, clockwise inward on 689 of 710. Held stick: inward 336, zero 274, outward 10. |

A held stick usually produced zero input while hooked, with eight exceptions in 50 ticks. During lure retrieval a held stick often kept reeling. It may smooth input or treat slow turns differently. The 5° threshold is an analysis choice, not a measured game rule.

### Stick mode with magnitude only (3 F04b fights)

8 deflection edges had no response, 3 produced outward input and 2 inward. On 162 of 901 deflected ticks the input was zero for longer than 250 ms. Steady neutral false positives were 0 of 35. These numbers reject deflection as the control and cannot test the path.

### Can a fish take line?

Zero processed input at both ends of a hooked tick:

| Input path | Calm: pairs, lengthening, total | Struggle: pairs, lengthening, total |
|---|---|---|
| Button | 344, 0, 0 | 523, 263, +19.5 |
| Stick, vector | 59, 0, 0 | 100, 61, +4.5 |
| Stick, magnitude | 225, 121, +0.5 | 262, 88, +8.9 |

The button and vector captures showed increases only during struggles. The older magnitude-only captures also had 121 small increases during calm periods, totaling 0.508 units. These totals sum positive changes and do not measure net payout. It could be line length or rod-to-fish distance. In either case it moves without the player. No escape, snap or broken flag occurred in any of the 16 hooked fights.

## Owner design intent · 15 December 2026

During the trial the owner clarified F04's goal. Experience should make fishing easier overall, especially late game with large lures. The mechanism is open: faster player reeling, a later line break, an on-screen tension display or a combination. This finding stays neutral among those options. It describes only the input path a reel bonus would scale. A read-only tension display would build on the F02 tension field instead. A later break first needs an observed natural break. The coordinator owns the choice.

## What a future adapter must respect

This describes evidence, not an implementation:

1. Scale only inward processed input in phase 9 for the current player's task. Leave outward, zero, lure and post-hook phases vanilla. Leave fish pull, struggle schedule, tension, payout and escape alone.
2. Gate on a physical press or rotation seen during the hooked phase. Input carried over from the lure phase must not count.
3. Decide explicitly whether the button tail counts. It is a delayed result of the player's own press, but the player's hands are already off for up to 1.7 s. Stick input has no tail.
4. Keep stick direction. Counter-clockwise input pays out and must never be amplified as reeling.
5. All existing F04b and S01 blockers still apply: shared coefficient, no ownership tag, no cleanup on reload or interruption, missions and save identity.

## Limitations

- One owner, one spot and one controller. The new trial used a small lure. The pooled F02 data also include medium and unconfirmed bait. Only two hooked stick fights, and no steady calm window in stick mode. One long button fight provides most calm steady rows.
- Lags are bounded by the script tick (≤ 67 ms here). The game's own input frame is not observed, so a one-tick offset between pad snapshot and processing cannot be resolved.
- The definitions of rotation, deflection and windows are analysis choices. A different threshold would move a few ticks between held and active.
- Only the player's task was observed. No NPC or second fishing task existed, so a non-player writer to the same field cannot be excluded. Raw setting 2 is untested. The owner reported a third Hold option, presumably that one.
- The tension and pull fields were logged but not analysed here. See [F02](../../research/fight-trials.md).

## Remaining evidence before any scaling go

1. At least one more stick session with three or more hooked fights, including a calm hands-off window, reverse rotation and a held stick while hooked. Use the same probe and replay. Any bait and spot will do.
2. Raw setting 2, two fights, same protocol.
3. A natural loss or break, still unobserved. Do not force one.
4. A second fishing ped, or proof that the input field is per task, before claiming an exclusive player path.
5. The F04b and S01 ownership, mission and cleanup gates.

## Reproduce

```sh
./test.sh --phone
./capabilities/reeling/test.sh
./capabilities/reeling/build-trial.sh && sha256sum .build/F02.asi
python3 capabilities/reeling/response.py <private logs> [--events new-file.jsonl]
```

The synthetic tests cover parsing of both probes, gap and pause splitting, lag bounds, the latched button tail, a ghost writer, a tail longer than the steady window, insufficient fights, lure carry-over, an unknown pad, a gap inside a release, rotation versus held stick, reverse rotation and magnitude-only stick data.
