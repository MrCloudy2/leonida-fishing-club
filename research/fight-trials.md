# F02 · Fatigue and line tension trials

Read-only live trials on the guarded disposable VODKA setup, 14 December 2026. Probe [trial.cpp](../capabilities/reeling/trial.cpp), analysis [fight_trials.py](fight_trials.py). No automated fishing, input, writes to game memory, setters, EasyFishing or boosts.

## Result in one paragraph

Two signals replicated across two separate game sessions. **Rod +0x98** behaves like line tension. It rises only while the player reels during a struggle and falls to zero within about 0.5–1 s after release or after the struggle ends. **Rod +0x94** behaves like a per-burst pull strength. It is constant within a struggle burst, exactly halves in the following calm and returns at exactly 0.900× the previous burst value at each later burst. This held in 12 of 12 burst transitions, including a 7-burst, 73 s fight (0.9^k to four digits), a deliberate 3–6.6 s pause and small and medium bait. Its decay is a per-burst schedule, not an effort-driven fatigue. Pause and reel casts decay identically. Struggle onsets follow a fixed cadence of about 12 s from the hook. No line broke. Tension peaked at 0.44, below the game's 0.5 shake threshold. The line-break cue therefore remains **untested**. This data cannot rule out threshold, accumulated or collision rules.

## Prior art and licence decisions · 14 December 2026

| Source (pinned) | Mechanism | Decision |
|---|---|---|
| [EasyFishing 5356af6](https://github.com/Koma431/GTA6-EasyFishing/blob/5356af64d990539f43f6754773cb7d843b0d31d6/EasyFishing.cpp), MIT, unchanged since F01, release v1.0.0 | Comments name `SET_FISHING_LINE_TENSION` and `SET_FISHING_ROD_FLAGS` (bit 1 `m_bLineBroken`) and patch both. They also name tunables for tension shake (0x9AA2D04), struggle drag, angle escape and maximum distance. | Adopt the **names and addresses as research leads only**. Every address was re-derived offline from the local image before use. No code, patch bytes or configuration copied. Trainer never loaded. |
| [ViceHook HEAD baeb45c](https://github.com/0x000NULL/vicehook/tree/baeb45c9808c0c88f282f239c06ed4e7868732cb), latest release 0.9.1, MIT | No named fishing tension, flag or pull natives. Pad snapshot API unchanged. | Keep stock 0.9.0 SDK and DLL, as in F04b. |
| [sixm TASK.md 65b1486](https://github.com/traidy2222/sixm/blob/65b1486fbe53ed86def3d902f5647bc3adee2d54/crates/larp-mod-api/natives/reference/TASK.md), GPL-3.0; [VITA natives-data.js 9cbc4e2](https://github.com/ySKELLETONX/VITA/blob/9cbc4e2cfdeee22c56a80ecaa98b339ab41bc7b5/docs/developers/natives-data.js), MIT | Unnamed signatures for the tension and flag setters, at a different runtime's addresses. | Cross-check of the IDs only. Nothing imported. |
| [Darner trainer.rs faa983a](https://github.com/tyr0nsur/Darner/blob/faa983a4d42605e5db58643c9bb80a0bc545415d/crates/darner-hle/src/trainer.rs), GPL-3.0 | Labels 0x13271B19…, 0x73406ED1… and 0xD24BF2C8… as weapon soot, dirt and rust. | **Conflicts** with EasyFishing. Reject the labels for this use. The fishing task resolves the same extension for its rod and the live behaviour below follows the fight. The weapon labels may describe the same extension on other weapons. No code reuse (GPL). |

GitHub repository searches for GTA6 or GTA VI fishing, ViceHook fishing and fishing tension returned no further fishing mods. Code search for the native IDs returned only the four listings above. No public tension or fatigue dataset was found.

## Offline derivation (owner-supplied Xbox Series 1.0.2.1 image, timestamp 1794606036)

- Native 0x73406ED11F4030B6 resolves the entity, then extension hash 0xF8C4FCF4, and stores its float at **+0x98**. Native 0x0F456975F69039B3 sets or clears bits 0–11 of the dword at **+0x2C**. The fishing task's own rod lookup (RVA 0x2C5EAB0, used by F04b) resolves the same extension. The F04b "rod byte" is therefore the low byte of this flag word, and bit 3 is the struggle candidate.
- Natives 0x13271B19192BEE83 and 0xD24BF2C8F2E87588 store floats at **+0x94** and **+0x9C** on the same extension. No native write to +0x98 or +0x9C turned up in the fishing task code. One native path copies another object's field into +0x94. The task copies +0x94 into its own state.
- The task's update (function at RVA 0x2C6B7F0) compares +0x98 with the shake tunable. Above it, it adds a squared, noise-modulated rod shake. This is the only native consumer of +0x98 found. The break decision itself is in the game script, which sets the flag bit.
- Read-only tunables at probe start, both sessions: shake 0.5, struggle drag 1, angle escape 1, maximum distance 1.0, maximum-distance time 1000 ms, reel coefficient 0.75. EasyFishing's comments assume 500 ms for the time.

The probe adds three fingerprints to F04b's eight: the tension setter, the flag setter's bit writes and the shake comparison. The first launch failed closed on a whole-function fingerprint of the flag setter. Its thread-local prologue differs at run time. The fingerprint now starts after that prologue and the probe logs each failed check.

## Setup and procedure

Probe source at commit 2c43810 (also the staged build), F02.asi SHA-256 `df5d6dc268011eb0bdb8ddeec04ea5fa07adf6205756e550c4dd79c3222a4252`, stock ViceHook 0.9.0 `09a195f4…1541`. CachyOS, Proton Experimental, VODKA ad61e45734ef, Series S mode, watched launcher with CLUB_PHONE=0. Only ViceHook.dll and F02.asi staged. Both services were inactive and no game process ran before staging. The isolated data and mods were moved aside intact and their hashes recorded. A link-free disposable copy was played. One row per script tick (median 53–56 ms, p95 ≤ 66 ms, maximum 67 ms between hooked samples, no gaps over 150 ms) carries monotonic time, game timer, epoch, setting, phase, rod flags, getter, task speed, line, tension, +0x94, +0x9C and raw pad. The pad has buttons, both triggers and both sticks.

The owner played every cast by hand on a Steam Controller in gamepad mode at the F04b spot. Button mode (raw setting 1) used tapped X. Stick mode was not repeated.

| Session | Fights | Bait (owner) | Conditions | Outcomes |
|---|---:|---|---|---|
| 1 | 2 | Not confirmed (pull similar to small bait) | Normal tapping. Then X held until the bite, with a 2.3 s no-reel span at the hook. | Both landed |
| 2 | 5 | 1 small, 4 medium | Small tap. Medium tap. Medium with 3 s no-touch at the hook (6.6 s measured). Medium tap. Medium slow tap about 1 Hz (73 s, 7 bursts). | All landed. One instant cancel before the first fight. Title crashed on the last catch screen |

The crash was a title int3 at `larp-image+0x8F67E7`. The identical address appears in three earlier sessions without F02, including one with only ViceHook and ViceMenu. Its logged stack contains no ViceHook or plugin frame. Treat it as pre-existing. The trace before it was complete.

Two earlier launches produced no fights. One failed closed on the fingerprint above. In the other, the controller re-enumerated after launch and the game lost the pad, so the probe read no pad. A relaunch fixed it. Both logs are retained privately.

## Measurements

```sh
python3 research/fight_trials.py captures/F04b/run2.log captures/F02/session1.log captures/F02/session2.log --output captures/F02/analysis
```

| Measure | Session 1 | Session 2 | F04b archive |
|---|---|---|---|
| Fights without gaps | 2 | 5 | 6 (no tension or pad) |
| Burst k+1 / burst k pull (+0x94) | 0.900, 0.900 | 10 of 10 at 0.900 | — |
| Calm / burst pull | 0.500, 0.500 | 10 of 10 at 0.500 | — |
| First-burst pull range | 0.128–0.135 | small 0.147, medium 0.215–0.240 | — |
| Burst onsets after hook (ms) | 0, 12,042–12,055 | 0, 12,027–12,091, then 23,938 / 35,696 / 47,436 / 59,289 / 71,279 | 0, 12,004–12,076, 24,091 |
| First burst length (ms) | 4,588–4,731 | 4,999–5,829 | 4,062–4,888 |
| Maximum tension | 0.21 | 0.44 | — |
| Tension to zero after struggle ends (ms) | 802, 901 | 538–2,806 (higher start, longer) | — |
| Release with tension, half / zero (ms) | none isolated (continuous tapping) | 5 halved in 178–795, 4 reached zero in 470–768, 11 resumed before halving | — |
| Largest tension rise between two non-reeling struggle samples | 0.01 | 0.02 | — |

In the 73 s fight, complete burst lengths shortened from 5,752 to 5,462, 5,200, 5,065, 5,020 and 5,021 ms. Calms lengthened from 6,275 to 6,969 ms. Each burst and the following calm summed to 11.7–12.2 s. Tension is quantized in 0.01 steps. The non-reeling rises above are one-sample lags at tap boundaries. The 6.6 s no-touch interval kept tension at 0 throughout the first burst.

## Interpretation and what is ruled out

- **Tension (+0x98).** It is a fast signal tied to current reeling against a struggle. It does not persist into later bursts. Each burst starts near 0 regardless of earlier peaks. This rules it out as a fatigue store.
- **Persistence candidate (+0x94).** It persists across bursts with an exact geometric 0.9 decay per burst and a 0.5 calm factor. Its starting value depends on the fish or bait. The decay did not depend on reeling. Pause and slow casts matched reel casts. That rules out effort-accumulated fatigue for this field. It fits a scripted struggle schedule. The F04a/F04 skill model should not treat player effort as tiring the fish through this field. Whether something else integrates effort remains open, for example landing time from line length.
- **Struggle timing.** Onsets are clock-driven at about 12 s per cycle from the hook, not triggered by input. Burst length shortens slightly and calm lengthens with burst index. That evidence comes from one long fight only.
- **Line-break cue.** Untested. No broken flag, escape or snag occurred in 13 hooked fights (7 new, 6 archive). Tension never crossed the 0.5 shake threshold, so neither a threshold, an accumulated overload nor a separate collision rule can be confirmed or ruled out. The analyzer classifies a future broken-flag sample against the preceding tension history (synthetic tests only).

## Limitations

- One owner, one spot and one controller. Button mode only in new sessions. Stick and raw setting 2 untested. 7 new fights. Bait unconfirmed in session 1. One long fight supplies all burst-index trends beyond the second burst.
- Tension and pull are interpretations of script-written fields on build 1794606036. They are not documented semantics. Darner's weapon labels show the extension is shared. Reading these fields is safe only under the probe's fingerprints and fault guard.
- Timing error is at most one script tick: ≤ 67 ms between samples, median 53–56 ms. The release analysis treats button presses within 400 ms as continuous reeling and needs ≥ 600 ms without input for a pause. Faster tapping or longer holds would change which edges qualify.
- Screenshots are private, coarse context only. No frame-synchronized video, no second observer.

## Restoration

After the game exited, the scripted restore ran once. It moved the probe directories aside and returned the original mods and data. Both pre-stage manifests verified and F02.asi was absent. Services inactive. Slot released. Private logs, analysis, screenshots and the checkpoint remain under ignored captures/F02/.

## Smallest next test

A break or escape needs ordinary play that drives tension above 0.5. Candidates are heavier bait, a larger fish or steering against the run. Natural losses only, no forced breaks. Log with the same probe. Pair it with one stick-mode session to confirm the 0.9 schedule is independent of control mode.
