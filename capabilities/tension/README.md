# F05 · Reading tension as a fishing skill (offline prototype)

This is a standalone, optional display model. Experience changes how much of the line tension a player can read. Gameplay does not change. A basic angler sees whether the line is rising, easing or steady. An experienced angler sees the same direction sooner, with a strength indication, a level bar and the recent peak. Everything runs offline in Python 3.10+ with the standard library. There is no game, launcher, service, port, controller, save, persistence, Club or phone binding. Reeling, fish pull, struggle and break rules stay untouched. There are no bonuses. This is a standalone demo, not an integration.

## Run it

```sh
./capabilities/tension/test.sh                        # 43 synthetic tests
python3 capabilities/tension/demo.py                   # synthetic fight, rank 0 beside rank 4
python3 capabilities/tension/demo.py --interruptions --ranks 0,2,4 --html .build/tension/demo.html
python3 capabilities/tension/demo.py --landings 9,10,25,50,100   # F04 trial landing counts to ranks
python3 capabilities/tension/demo.py --play 1          # animate the timeline in real time
# private replay, output stays under ignored captures/
python3 capabilities/tension/replay.py <F02-probe logs> --json captures/F05/replay.json
python3 capabilities/tension/demo.py --log <F02-probe log> --fight 2 --ranks 0,2,4 --html captures/F05/fight.html
```

| File | Role |
|---|---|
| [display.py](display.py) | Pure cue model. `TensionCue(rank).feed(Sample)` returns a `View`. `at(wall)` hides a stale view between samples. |
| [replay.py](replay.py) | Runs every rank over identical rows from private logs. Uses the [F04c parser](../reeling/response.py). Reports coverage, delay, flicker, counterexamples and releases over observed segments only. Lists excluded fights with a reason. |
| [demo.py](demo.py) | Side-by-side text timeline and a self-contained HTML/SVG page |
| [synthetic.py](synthetic.py) | Deterministic synthetic fights in the F02 log format. No game data. |
| [test_display.py](test_display.py), [test_tension_replay.py](test_tension_replay.py) | Synthetic tests |

## What the cue shows

The only input is rod tension, read by the F02 probe from rod extension +0x98. Values run from 0 to 1 in 0.01 steps. The `Sample` type has no button, stick or processed-input field, so the cue cannot derive tension from input. A test enforces this.

| Rank (F04 landings) | Tier | Trend window | Minimum hold | Player sees |
|---|---|---|---|---|
| 0 (0–9) | basic | 900 ms | 600 ms | ▲ RISING / ▼ EASING / ■ STEADY |
| 1 (10–24) | basic | 750 ms | 500 ms | same, quicker |
| 2 (25–49) | practised | 600 ms, plus a 1.5 s drift window | 400 ms | adds 1–2 chevrons for rate |
| 3 (50–99) | experienced | 450 ms, plus 1.2 s | 300 ms | 1–3 chevrons and an open level bar `▮▮▮▮` with its value |
| 4 (100+) | experienced | 300 ms, plus 1.2 s | 250 ms | adds the recent peak over 5 s (`╎` and "peak 44 1.8s ago") |

- Direction comes from a least-squares slope with hysteresis. A rank-0/1 cue calls a direction at 0.06 units/s and returns to steady below 0.03. From rank 2 it calls one at 0.05 units/s and returns below 0.025. Tiers with a drift window also report slow drifts of at least 0.025/s. Chevrons describe rate only. They hold for the same minimum time and fall to one when the latest rate disagrees with the held direction.
- **No implied break threshold.** The cue has no zone, colored band, tick at 0.5, countdown, "safe" range or prediction. The bar has no frame or marks. Full width is the field's own maximum of 1.0, not a known breaking point. Tests reject threshold words in every rendered view and in the SVG.
- **Not color-dependent.** Each state is a word plus a distinct shape. The HTML uses shape, size and hatching. Color is decorative and adapts to light and dark schemes.
- **Rank changes apply from the next cast**, as in F04. Invalid ranks raise. The demo maps landing counts with the F04a `rank_for`.

### When it hides

| Condition | Reason shown | History |
|---|---|---|
| Not hooked (phase ≠ 9), including landing, loss or cast exit | not-hooked | cleared, rank re-read |
| Unsupported build or probe boundary, hold setting other than 0 or 1 | unsupported | cleared |
| Epoch change (reload), hold-setting change, game clock reversed | reset | cleared, new cast |
| Game timer stands still while the wall clock runs | paused | cleared |
| Game or wall step above 150 ms | gap | cleared |
| No sample for over 150 ms between frames (`at`) | stale | none |
| NaN | no-data | cleared |
| Outside 0–1, or a jump above 0.10 per tick (observed maximum 0.03) | ambiguous | cleared |
| Not enough clean history for the window | warming | none |

## Prior art and reuse · 15 December 2026

| Source (pinned) | Mechanism | Evidence limit | Decision |
|---|---|---|---|
| [ragetools/vi-natives a8b3491](https://github.com/ragetools/vi-natives/blob/a8b349159fd28da7a86da203204b39dc5d92173c/natives/OBJECT/_SetFishingRodLineTension.md), no licence | Names 0x73406ED11F4030B6 `_SET_FISHING_ROD_LINE_TENSION`. Notes that the fishing script raises a 0–100 value by 2 or lowers it by 3 per update and passes value/100 to +0x98. | Static analysis rated medium confidence. Says nothing about breaks. | Corroborates the F02 field and 0.01 quantization. The synthetic generator follows this step rule. No text or code copied. |
| [EasyFishing 5356af6](https://github.com/Koma431/GTA6-EasyFishing/blob/5356af64d990539f43f6754773cb7d843b0d31d6/EasyFishing.cpp), MIT, v1.0.0, unchanged | Patches tension and the broken-line flag. No display. | Its names are research leads. Disabling snaps is a gameplay change. | Not loaded and nothing reused. A display must never replace or mask its writes. |
| [ViceHook baeb45c](https://github.com/0x000NULL/vicehook/tree/baeb45c9808c0c88f282f239c06ed4e7868732cb), MIT, release 0.9.1 | Unchanged since F04c. No fishing or tension API. ViceMenu has an overlay. | — | A later in-game adapter would use the stock 0.9.0 script fiber and overlay. Not needed here. |
| [VISE e3be05e](https://github.com/letilav0/VISE/blob/e3be05ee3bf494edc08623b4a35f9392225013b2/docs/re-shards/sweep-veh-obj-systems-1.0.2.1.md), MIT | Lists the same native with ABI `h,f32->` | Signature only | Cross-check only |
| [HUD Meters 30cb76d](https://github.com/bwcon/vice-hud-meters/tree/30cb76dd0de067a740991187e19d73565c8cb6b5), GPL-3.0 | ViceHook meter that appears when a hidden score changes, hides after 6 s and slides away for game menus. It flashes green or red, while icons and a cracked face carry the level. | README and media reviewed, not run. A different value. | Adopt the ideas of showing the meter only when relevant, moving away from game menus and pairing every state with a shape. No GPL code in the MIT core. |
| [KeepMyHUD 3e3b89f](https://github.com/neocromicon/KeepMyHUD/tree/3e3b89fd29b8d798356ed1cf1684a41f1750ec0e), MIT | Per-element HUD visibility and settings | Not about fishing | A later adapter must coexist with HUD changes. Nothing reused. |
| [RDI Advanced Fishing](https://www.gta5-mods.com/scripts/rdiadvancedfishing-rdimods) (GTA V) | Advertises a visual tension bar | Listing only, no source or licence reviewed | Reference for the genre. Rejected as a source. |
| [Xbox Accessibility Guideline 103](https://devdocs.xbox.com/gaming/accessibility/xbox-accessibility-guidelines/103) | Do not convey information by color alone. Add redundant cues. | Guidance, not a study | Applied: words, shapes, hatching and chevrons |

GitHub repository and code searches covered GTA6/GTA VI fishing, fishing tension, ViceHook (30 most recently updated), ScriptHookV fishing, RDR2 fishing mods and fishing HUD tension. A web search covered GTA 6 fishing tension mods and accessible tension meters. No GTA VI mod displays rod tension. No public tension dataset or source for a tension HUD with rank-based detail turned up. Stardew Valley's Fishing Info Overlays is distributed on Nexus without a confirmed source repository and was not used. Nothing is imported, so NOTICE.md is unchanged.

## Replay of the private captures

The replay used F02 sessions 1 and 2 and F04c session 1. These are the only F02-probe logs with tension and a full pad. Raw logs, the derived JSON and HTML pages stay in ignored `captures/`. F04b logs have no tension and were not used. Ten hooked fights were included: eight button fights of 12.5–73.0 s and two stick fights of 7.5 and 12.1 s. All were landed. Tension peaked between 0.08 and 0.44. Each fight was a single observed segment with 210.1 s observed in total. No fight was excluded. There were no gaps, pauses, clock reversals, NaN values, jumps or unsupported rows. In the real data the cue hid only while warming up. Interruption handling is therefore covered by synthetic tests only.

**Observed segments.** A fight is one hooked cast. Only maximal runs where both clocks advance by 1–150 ms per step and tension is a finite value in 0–1 count. Gaps, pauses, reversals and unreadable values end a segment. The replay counts breaks between observed segments separately from the number of invalid samples. That time is unobserved and is never counted as hooked time. No reference swing, delay, flicker, contradiction or release crosses a segment end, and segments never become extra fights. Fights from F04b logs (no tension field), unsupported hold settings or without any valid tension are listed as excluded with a reason.

| Rank | Coverage of hooked time | Rise cue delay, upper bound median / max (ms) | Ease cue delay, upper bound median / max (ms) | Swings missed (rise/ease) | Direction changes / min | Changes < 500 ms | Chevron changes / min | Time contradicted |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| 0 basic | 97.3% | 584 / 2,021 | 761 / 1,668 | 3 / 3 | 24.3 | 0 | — | 0.52% |
| 1 basic | 97.7% | 447 / 1,815 | 659 / 1,561 | 2 / 3 | 25.4 | 0 | — | 0.24% |
| 2 practised | 98.1% | 300 / 853 | 574 / 1,015 | 0 / 2 | 26.3 | 19 | 4.6 | 0.32% |
| 3 experienced | 98.6% | 206 / 527 | 411 / 898 | 0 / 0 | 27.4 | 24 | 24.3 | 0.16% |
| 4 experienced | 99.0% | 122 / 643 | 112 / 573 | 0 / 0 | 26.3 | 23 | 32.3 | 0.03% |

Definitions are in [replay.py](replay.py). A reference swing is a move of at least 0.04 in the raw series. Its onset is the first row after the last row at the turning value. The upper delay bound is cue row minus the row before the onset. The lower bound is about one tick less. Rank 4 has lower bounds of 62 ms median for rises and 57 ms for eases. A missed swing ended before the cue showed its direction. All missed swings were 0.04–0.11. A contradiction is a shown direction while tension moved at least 0.03 the other way over the previous 300 ms.

- **Experienced views read the same fights faster.** On the hardest fight (peak 0.44, medium lure) the rise was signaled after at most 371–455 ms at rank 0 and 55–66 ms at rank 4. The ease after the struggle took 937 ms at rank 0 and 104 ms at rank 4.
- **Counterexamples.** Basic tiers still showed RISING after tension had fallen 0.03–0.06 at the end of a struggle, until the ease registered. This happened in fights 3, 4, 6, 7 and 10, for 1.1 s in total at rank 0. Rank 4 had one 58 ms EASING while the line rose 0.04 during 1 Hz tapping in the 73 s fight. The longest rank-0 rise delays, up to 2.0 s, came from slow rises of about 0.03–0.04/s. Faster ranks catch these with the drift window.
- **Flicker is the cost of speed.** Ranks 0 and 1 never changed direction within 500 ms. Ranks 2–4 did so 19–24 times in 3.5 minutes, mostly between pulses of slow tapping. Rank 4 changed chevrons about once every 2 s. Holds are cut short only by hiding.
- **Button tail versus stick, measured separately.** Five button releases lasted at least 600 ms while tension was rising. Taps within 600 ms do not count. A release span ends at the next press, an unknown pad or a segment end. In every case tension kept rising after the player's hands were off, by 0.07–0.18 (median 0.10). The **first decrease** in tension was measured for 4 releases, with bounds 1,371–1,615 ms (lower) and 1,431–1,663 ms (upper). One release was censored when the fight ended. This matches the F04c latched tail. The cue stop is the first row where the cue was shown with a direction other than rising. A hidden cue censors the measurement and never counts as a stop. At rank 4 it was measured for 3 releases, with upper bounds of 1,663–1,948 ms. One was censored by a press and one by the fight end. Lower tiers often switched to STEADY earlier, with upper-bound medians of 818–869 ms over 4 measured releases, because the latched tail rose slowly. No stick release qualified, so stick release behavior is **untested** here. The synthetic test shows the expected distinction: the button tail kept rising for more than 1 s, while the stick stopped within 300 ms.

Cost: 12 µs per sample at rank 0 and 22 µs at rank 4 in CPython on the development machine. Probe ticks are 48–67 ms apart.

## Limitations

- Ten fights from one owner, one spot and one controller, with small and medium lures. **No large lure** and no break, snap or escape were observed. One 73 s fight supplies 35% of the 210 s of hooked time. Two stick fights, no qualifying stick release and raw setting 2 untested.
- Tension at +0x98 is an interpretation of a script-written field on build 1794606036. It is corroborated by F02 behavior and the ragetools note, not by documentation. The cue says nothing about how close a break is. The relationship between tension and breaks is unknown.
- Releases are few: 5 qualifying button releases and no stick release.
- Times are bounded by the script tick (≤ 67 ms) and exclude render and display latency. Thresholds, windows and holds were chosen by hand from these ten fights and are not validated against any held-out data. The fights also served as tuning data, which flatters the results.
- The replay measures readability proxies, not whether players catch more fish. Interruption handling, mode changes and missing data are tested only with synthetic data.

## What a later adapter must respect

Read tension only and never write it. Read it on the script fiber with the F02 fingerprints and fault guard, and fall back to hiding. Draw outside landing observers. Keep one cue per player task, clear it on every condition above, apply the rank at cast start from trusted F04 history and offer an off switch. Coexist with EasyFishing and HUD mods by never masking their writes. Show nothing when another mod disables snapping, because the cue then means even less.

## Smallest next test

A matched large-lure trial on the disposable VODKA profile when the live slot is free. The same angler plays alternating casts with the cue hidden, at rank 0 and at rank 4. Use the same spot, lure and hold setting. Log with the unchanged F02 probe and run this replay. Compare natural losses, landing time and owner-reported readability. Include one stick session with at least three hooked fights and a hands-off window during a struggle. Do not force breaks or change gameplay.
