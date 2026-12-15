# F05b · Native tension cue prototype (offline)

A standalone C++17 port of the merged [F05 tension cue](../tension/README.md) with a native render path. The cue reads only line tension and returns a view. A separate layout step turns the view into a short list of rectangles and ASCII text in the form ViceHook's overlay draws. An offline rasterizer renders that list at game resolutions for previews and readability checks. Gameplay does not change. There is no game access, hook, installation, persistence, XP write, Club or phone binding and no break prediction. The opt-in Windows build produces an object file and a headless tool. It does not produce a plugin.

![Synthetic fight at 1920×1080: the same samples with the cue hidden, at rank 0 and at rank 4. Captions under a cell give the reason a cue is hidden.](preview-synthetic.png)

*Synthetic fight with a NaN sample, a pause, a gap, a jump and a reload, rendered at 1920×1080 over a procedural sky and water. Each cell is a crop around the panel. The left column and the captions are analyst annotations. A player sees only the panel.*

## Run it

```sh
./capabilities/tension-native/test.sh                  # native tests, sanitizers, differential, golden frames, clang++ cross-check
python3 capabilities/tension-native/compare.py         # hidden / rank 0 / rank 4 on the synthetic fight → .build/tension-native/compare/
python3 capabilities/tension-native/compare.py --log <F02-probe log> ... --fight 7 --out captures/F05b/fight7   # private logs, read-only
.build/tension-native/tool bench --ops .build/tension-native/synthetic.ops
./capabilities/tension-native/build-trial.sh           # opt-in Windows build (clang-cl, CLUB_ENV, VICE_SDK)
```

| File | Role |
|---|---|
| [cue.h](cue.h) | Data side. A `TensionCue(rank).feed(Sample)` returns a `View`, and `at(wall)` hides a stale view. A bit-for-bit port of display.py with fixed-size rings, no allocation after construction, no exceptions and no I/O. |
| [draw.h](draw.h) | Drawing side. `layout(View, w, h, Style)` returns a `DrawList` of at most 64 rect or text items in ViceHook overlay units. It never sees samples. |
| [hud.h](hud.h) | Connects a data source to a draw sink. `sample()` runs on the probe tick and `frame()` on every frame and reports whether the list changed. Includes the off switch. |
| [raster.h](raster.h) | Offline only. Software rasterizer with ViceHook-style edge rounding, an original 5×7 preview font, procedural backgrounds, luminance and contrast measures and a zlib-free PNG writer. |
| [tool.cpp](tool.cpp) | `ops` for the differential, `profiles`, `preview` (contact sheets, full frames and frame hashes) and `bench` |
| [differential.py](differential.py) | Compares Python and native views at every rank on synthetic, scripted and fuzzed streams |
| [compare.py](compare.py) | Offline comparison harness for synthetic or private logs. Writes derived counts and previews only. |
| [sink.cpp](sink.cpp), [build-trial.sh](build-trial.sh) | Opt-in. Replays a `DrawList` into ViceHook `drawRect`/`drawText`. Compiled to an object only. |
| [test.cpp](test.cpp), [test_native.py](test_native.py), [golden-frames.txt](golden-frames.txt) | Tests and 192 golden frame hashes |

## Data and drawing stay separate

```
probe tick (script fiber)                 every rendered frame
  Sample{timer, wall, epoch, mode,          Hud::frame(wall, w, h)
         phase, tension, supported}           └─ TensionCue::at(wall) → View
  └─ Hud::sample() → TensionCue::feed()       └─ layout(View, w, h) → DrawList ─→ sink: drawRect / drawText
```

`Sample` has no field for buttons or sticks, so the cue cannot derive tension from input. `layout` takes a `View` and the window size, nothing else. A later adapter supplies samples from the read-only F02 fields and replays the list into its overlay. Neither side reads or writes the game.

## What it draws

| Rank | Glyph (shape carries direction) | Word | Level | Recent peak |
|---|---|---|---|---|
| 0–1 basic | one large filled ▲ or ▼, or a ■ | RISING / EASING / STEADY | — | — |
| 2 practised | 1–2 stacked open chevrons ^ or v, or a ■ | same | — | — |
| 3 experienced | 1–3 chevrons | same | open bar and value, e.g. `30` | — |
| 4 experienced | 1–3 chevrons | same | open bar and value | 4-unit mark on the bar and `PEAK 44 1.8S AGO` |

- **Hidden means nothing drawn.** Every hidden reason (warming, gap, stale, paused, reset, no-data, ambiguous, unsupported, not-hooked, disabled, next-cast) gives an empty list, unless the analyst-only `Style::show_reason` is set. ViceHook then hides its overlay window. The hidden column of the comparison is the control condition with the cue switched off.
- **No color dependence.** Every item uses the same ink, 0xF4F3EE, on one dark 75% backdrop. Direction is a shape plus a word. Strength is the number of chevrons. The level is bar length plus a number. A test fails if any item uses another color.
- **No implied threshold.** The bar has no frame, track, ticks or zones. Full width is the field's maximum of 1.0. Text is checked against the F05 forbidden words (danger, break, snap, safe, limit, threshold, warn, %, 0.5).
- **Sizes scale with height.** Layout units are 1/1080 of the window height. Text body height is 26 px at 1080p, the XAG 101 console minimum (17.3 px at 720p, 52 px at 2160p). The panel is 340 units wide (18% of a 16:9 width, 13% of 21:9), right-anchored at 93% of the width and centred at 40% of the height. This keeps it clear of the minimap and ViceHook toasts (bottom left), subtitles (bottom centre) and the 5% title-safe border. Position and scale are `Style` fields.
- **Same view, same list.** `layout` is pure. `Hud::frame` reports whether the list changed, and ViceHook skips the repaint when a frame's list equals the previous one.

## Results · 15 December 2026

**Differential against the merged Python reference.** `test.sh` runs 45 streams: four synthetic F05 fights in both hold settings, clean and with every interruption, one scripted edge-case stream and 40 seeded fuzz streams. Together they hold 161,959 samples and 939,100 output lines over five ranks. Every line was identical, including levels, peaks and ages printed with `%.17g`. A run with 60 seeds also matched, with 1,402,790 lines. The fuzz covers gaps of 150, 151, 300, 2,000 and 60,000 ms, pauses, game and wall clock reversals, NaN, ±∞, −0.0, values outside 0–1, jumps of exactly 0.10 and just above, reloads, hold settings 0, 1, 2 and −1, phase changes, unsupported rows, valid and invalid rank changes mid-cast, `at()` queries 0–400 ms after a sample, 1–5 ms ticks and timers near 2⁴⁰. The rank tables are compared too.

- **One mismatch found and fixed.** In the first fuzz run a near-zero slope on fuzz seed 13 changed sign. CPython 3.12 and later sum floats with Neumaier compensation (Python/bltinmodule.c, `cs_add`). The native slope now uses the same summation order and compensation. The reference itself therefore differs on Python 3.10–3.11. The differential reports SKIPPED there rather than claiming agreement.
- **Private logs.** The F02 session 1 and 2 logs and the F04c session 1 log were read read-only. Ten hooked fights (eight button, two stick) gave 18,041 views per rank, all identical. The cue was shown on 97.2% (rank 0) to 99.0% (rank 4) of hooked samples and hid only while warming up, as F05 reported. Outputs stay in ignored `captures/F05b/`.
- **Second compiler and platform.** clang++ 23 views match, and clang++ renders the 192 golden frames byte-identical to g++ 16. The clang-cl build for x86_64-pc-windows-msvc, run under Wine with the MSVC runtime, also renders the golden frames identically. Its views matched Python on 7 streams (56,465 lines).

**Interruptions** (test.cpp, every rank): stale after 151 ms between samples, long gap (60 s), exact 150/151 ms gap edges, pause, game-clock reversal, wall clock standing still, NaN, ∞, below 0, above 1, a jump, reload, hold-setting change, unsupported setting 2, leaving the hooked phase and an unsupported build. Each hides the cue and draws nothing. History is cleared and the rank is kept or re-read exactly as in F05. **Rank change during a cast**: the cast keeps its rank through a gap and the new rank applies at the next cast. Invalid ranks are rejected. **Disable**: drawing stops in the same frame and `wants_samples()` turns false. **Re-enable mid-fight** stays hidden ("next-cast") until the cast ends, so a partial history or a mid-cast rank is never shown.

**Readability** (test.cpp, 17,086 checks): 8 resolutions were checked: 1280×720, 1280×800, 1600×900, 1920×1080, 2560×1080, 2560×1440, 3440×1440 and 3840×2160.

- Every item lies inside the 5% title-safe area. Text also stays inside it with a Segoe UI width estimate of 0.62 em per capital.
- Preview text stays inside the panel.
- Text body height is at least 26 px scaled to the height and never under 17 px. All text is ASCII, so the GDI fallback under Wine has every glyph.
- Ink against the brightest backdrop pixel inside the panel is at least 4.5:1 on white, black, mid-grey and the bright water scene (WCAG and XAG 102).
- Judged on luminance alone, more than 40% of inked glyph pixels differ between rising, easing and steady at ranks 0 and 4. Each additional chevron adds at least 25% ink.

**Frame cost.** Measured on an i9-11900 and the private 73 s button fight (fight 7, 1,310 samples), median of 300 runs. Frames are at 60 Hz.

| Rank | Cue per sample | Layout per frame | Items mean / max | List changes per minute |
|---|---:|---:|---:|---:|
| 0 | 0.2 µs | 0.08 µs | 6.9 / 14 | 34 |
| 2 | 0.4 µs | 0.07 µs | 6.0 / 16 | 43 |
| 3 | 0.3 µs | 0.22 µs | 8.5 / 18 | 203 |
| 4 | 0.6 µs | 0.34 µs | 10.3 / 27 | 558 |

Timings varied by up to 2× between runs on a busy machine. All are below a microsecond against a 16.7 ms frame and a 48–67 ms probe tick. The cost that matters in the game is the overlay repaint. ViceHook repaints when the list changes. That is about every 2 s at rank 0 and about 9 times per second at rank 4, because the level number and the peak age (0.1 s steps) change with the samples. Each repaint covers only the panel. The offline rasterizer needs 0.1–0.5 ms for a 1080p panel, which says little about Direct2D or GDI. Memory is 171 KB per `Hud`, mostly the fixed sample rings. Allocate it once on the heap.

## Visual limitations

- **Previews are not the game.** ViceHook draws text in Segoe UI semibold with DirectWrite, or with GDI under Wine. The previews use an original 5×7 bitmap font with different widths and shapes. ViceHook's `size` is the font em height, which is close to but not exactly the XAG body height. Antialiasing, gamma and HDR are not modelled. The backgrounds are procedural, not game frames.
- **Placement is unverified.** The game's own fishing prompts, reel meter, minimap state, photo mode, cutscene bars and other mods' HUDs (KeepMyHUD, HUD Meters, ViceMenu) have not been seen alongside the panel. The anchor is a guess away from known ViceHook and subtitle positions.
- **Repaints at rank 4 are frequent.** At about 9 list changes per second, the in-game repaint cost is unmeasured, especially on the Wine software path. If it shows, round the peak age to whole seconds. This would be a display change from F05 and needs a decision.
- No fade or animation, by design: it is deterministic, cheap and shows no false motion. Changes are abrupt. The F05 hold times already limit flicker.
- Triangles and chevrons are built from horizontal strips (4–12 per shape) because the overlay has no polygon primitive. Steps are visible above about 1440p.
- Players cannot yet scale text or move the panel. `Style` supports both, but no setting is wired.
- Rank semantics, thresholds and windows are F05's and inherit its limits: they were tuned on the same ten fights, include no large lure and have no known relation to breaks.

## Prior art and reuse · 15 December 2026

| Source (pinned) | Mechanism | Evidence limit | Decision |
|---|---|---|---|
| [ViceHook baeb45c](https://github.com/0x000NULL/vicehook/blob/baeb45c9808c0c88f282f239c06ed4e7868732cb/src/overlay.cpp), MIT, release 0.9.1 | GTA VI scripts have no drawing natives, so the overlay is a click-through layered window owned by the game window. It paints with Direct2D and DirectWrite, falling back to GDI where Wine's d2d1 lacks a D3D10 device, and repaints only the box around what is drawn. A frame's list is compared with the last and not repainted when equal. The window is hidden when the list is empty. Text uses Segoe UI semibold and is never under 6 px. Toasts sit bottom left from y 0.86 upward. | Source read, not run in game for this task | **Adopt the interface.** `DrawList` mirrors `drawRect`/`drawText` units and the soft-path edge rounding. Hidden draws nothing, an unchanged view gives an unchanged list, text is ASCII and the panel avoids the toast column. No code copied. |
| ViceHook 0.9.0 SDK `main.h` (local copy of the stock release), MIT | `drawRect(x,y,w,h,rgba)` and `drawText(utf8,x,y,size,rgba,align)`. Coordinates are 0..1 of the window and the list is cleared each frame. | Header only | `sink.cpp` compiles against it in the opt-in build. The SDK is not vendored. |
| [HUD Meters 30cb76d](https://github.com/bwcon/vice-hud-meters/tree/30cb76dd0de067a740991187e19d73565c8cb6b5), GPL-3.0, v1.0.3 | Meter shown only when relevant, with icons beside color. Unchanged since F05. | README only | Ideas kept as in F05. No GPL code in the MIT core. |
| [KeepMyHUD 3e3b89f](https://github.com/neocromicon/KeepMyHUD/tree/3e3b89fd29b8d798356ed1cf1684a41f1750ec0e), MIT, v1.0.1 | Per-element HUD visibility | Not about fishing | Coexistence check for the trial. Nothing reused. |
| [EasyFishing 5356af6](https://github.com/Koma431/GTA6-EasyFishing/blob/5356af64d990539f43f6754773cb7d843b0d31d6/EasyFishing.cpp), MIT, v1.0.0 | Patches tension and the broken-line flag. No display. | Unchanged since F05 | Nothing reused. Hide the cue when it is loaded (F05 rule). |
| [ragetools/vi-natives a8b3491](https://github.com/ragetools/vi-natives/blob/a8b349159fd28da7a86da203204b39dc5d92173c/natives/OBJECT/_SetFishingRodLineTension.md), no licence | Tension setter note (+2/−3 on a 0–100 value) | Static analysis | Unchanged since F05. No text copied. |
| [VISE e3be05e](https://github.com/letilav0/VISE/tree/e3be05ee3bf494edc08623b4a35f9392225013b2), MIT, v0.6.0 | Same native ABI listing as in F05 | Signature only | Cross-check only |
| [CPython v3.14.0 bltinmodule.c](https://github.com/python/cpython/blob/v3.14.0/Python/bltinmodule.c), PSF-2.0 | `sum()` over floats uses Neumaier's compensated summation since 3.12 | Read to explain the one differential mismatch | The native slope follows the published algorithm (Neumaier 1974) in its own few lines, so the summation order matches the reference. No CPython code is vendored. |
| [Xbox Accessibility Guidelines 101](https://learn.microsoft.com/en-us/gaming/accessibility/xbox-accessibility-guidelines/101), [102](https://learn.microsoft.com/en-us/gaming/accessibility/xbox-accessibility-guidelines/102), [103](https://learn.microsoft.com/en-us/gaming/accessibility/xbox-accessibility-guidelines/103) | Console minimum text body height of 26 px at 1080p (PC 18 px). Contrast of 4.5:1 for text and 3:1 for large text. Never rely on color alone. | Guidance, not a study | Applied and tested: 26 px body height, 4.5:1 for all ink and shape plus word |
| [RDI Advanced Fishing](https://www.gta5-mods.com/scripts/rdiadvancedfishing-rdimods) (GTA V) | Advertises a visual tension bar | Listing only | Genre reference. Rejected as a source. |

Searches on 15 December 2026 covered the following, using GitHub repository search sorted by update:

- "fishing tension": two unrelated hits, a make.fun game entry and a Minecraft camera mod.
- "vicehook overlay": no hits.
- "GTA6 fishing": no hits. The index misses EasyFishing.
- "vicehook": the 30 most recently updated repositories, including cop-blips, ViceJobs, LeonidaSub, Fight-Club-VI, Kerosene, Riptide and KeepMyHUD.
- GitHub code search for overlay `drawRect`/`drawText` users: only unrelated non-GTA results.
- A web search for GTA 6 fishing tension HUD overlays: only GTA V and San Andreas HUD mods, plus RDI Advanced Fishing.

No GTA VI mod draws rod tension. No public native tension HUD with rank-based detail turned up. Nothing is imported, so NOTICE.md is unchanged. The preview font, backgrounds and shapes are original to this task. No game asset, screenshot, font file or capture is in Git.

## Build requirements

- Tests: Bash, a C++17 compiler (g++ or clang++; `-ffp-contract=off` is set by test.sh) and Python 3.12 or newer with the standard library. Sanitizers and clang++ are used when present. No network, game or private data.
- Opt-in Windows build: clang-cl and lld-link with the x64 MSVC and Windows SDK libraries via `CLUB_ENV` ([development](../../docs/development.md)) and `VICE_SDK` pointing at the stock ViceHook 0.9.0 SDK. Wine is optional. It runs only the headless tool in a private prefix under `.build/`. Outputs: `.build/tension-native/win/tension-native.obj`, the draw sink with no entry point or link step, and `tension-native-tool.exe`. Neither is installable as a plugin.
- MSVC and clang-cl keep `/fp:precise` (set explicitly). Do not build the cue with fast-math or FMA contraction, or views drift from the reference.

## Rollback

Nothing is installed, staged or persisted, so there is nothing to undo in a game profile. Delete `capabilities/tension-native/` and `.build/tension-native/` to remove the prototype, and `captures/F05b/` to remove private derived outputs. No other file in the repository changes.

## What a later trial adapter must add

Use the F05 rules: read tension only, on the script fiber, with the F02 fingerprints and fault guard; never write it. In addition:

- Allocate one `Hud` per player task on the heap.
- Call `sample()` on the probe tick only while `wants_samples()` is true.
- Call `frame()` and replay the list with `sink.cpp` once per frame on the same fiber. Never draw from a landing observer.
- Take the rank at cast start from trusted F04 history.
- Wire an off switch to `set_enabled`.
- Hide everything when EasyFishing or another mod writes tension or the broken-line flag.
- Verify placement against the game's own prompts and coexisting HUD mods before any wider use.

## Smallest later large-lure trial

On the disposable VODKA profile, once the live slot is free and the owner authorises it:

1. Build a trial plugin from the unchanged F02 probe plus this `Hud` and `sink.cpp`. It must be read-only, have no input and write no XP.
2. Use one spot, one large lure and hold setting 1. Run at least 12 hooked casts, alternating hidden, rank 0 and rank 4 in a fixed order.
3. Then run one stick session of at least three fights with a hands-off window during a struggle.
4. Log with the probe and run `compare.py` on the log to confirm the in-game views match the reference.
5. Take one screenshot per rank at the native resolution to check placement and legibility against the previews.
6. Record natural losses, landing time, owner-reported readability, any visible overlay stutter and the ViceHook timing log.

Do not force breaks or change gameplay.
