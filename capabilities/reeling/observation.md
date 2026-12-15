# F04b · Read-only reel observation

This opt-in experiment samples the current player's fishing task with a standalone ViceHook plugin. No bonuses, patches, controller injection, other trainer, save integration or progression. The game runs vanilla fishing logic. Replay applies arithmetic only to an offline copy.

## Sources and interpretation

Rechecked 14 December 2026 against [F04a research](research.md). The latest [EasyFishing release](https://github.com/Koma431/GTA6-EasyFishing/releases/tag/v1.0.0) and HEAD remain [5356af6](https://github.com/Koma431/GTA6-EasyFishing/blob/5356af64d990539f43f6754773cb7d843b0d31d6/EasyFishing.cpp), MIT, copyright 2026 EasyFishing Contributors. Use its named tunable, phase hypotheses and reel routine as research leads. Never load the trainer, even toggled off. Its grouped restoration and reassertion confound baseline measurements. Original probe code, no imported patch bytes or implementation. Future substantial reuse requires its complete MIT notice and root attribution.

[Latest ViceHook release](https://github.com/0x000NULL/vicehook/releases/tag/v0.9.1) points at 55c9e14. [HEAD SDK](https://github.com/0x000NULL/vicehook/blob/25fd98476d9fa805b3528c2c5a54b5f934b97f46/sdk/inc/natives.h) and the [tested 0.9.0 SDK](https://github.com/0x000NULL/vicehook/tree/c4f35328796b0b5119c0e2b1412a7839b10870fe/sdk) expose the setting and an unnamed entity plus Any getter. Use the existing 0.9.0 script fiber, SDK queries, pad snapshot and log. ViceHook is MIT. Handler IDs selected from ScriptHook VI NativeDB via ViceHook, CC BY 4.0, see [notices](../../NOTICE.md). No SDK or binaries bundled. Searches of public listings and discussions for the getter and fishing phases found no stronger phase or ownership contract.

Local offline inspection of the owner-supplied Xbox Series 1.0.2.1 image matched native 0x790A5E6474E3089F to the candidate routine. Its wrapper takes both entity cells and a pointer to a float. The routine resolves the supplied ped and fishing task, initializes the output to zero and reports a signed task speed for inward or outward flags. The same task also exposes a packed phase. A nearby input calculation multiplies by a shared coefficient after phase-dependent processing. A separate path consults the rod's bit 3 before applying non-struggle pull. These are build-specific interpretations. The probe checks timestamp, image size, function fingerprints and required natives, then fails closed on a mismatch or exception.

## Reproduce

Run from the root with the [existing cross-build environment](../../docs/development.md) and VICE_SDK set to the extracted ViceHook 0.9.0 SDK directory.

```sh
./test.sh --phone
./capabilities/reeling/test.sh
./capabilities/reeling/build-observer.sh
sha256sum .build/F04b.asi
python3 capabilities/reeling/replay.py captures/F04b/run2.log
# Only for a confirmed free-roam recording
python3 capabilities/reeling/replay.py captures/F04b/run2.log --free-roam
```

With exclusive rights, require both vodka-fishing and fishing-debug services inactive and neither vodka.exe nor larp.exe running before staging, restarting or restoring. Set the isolated originals aside intact. Make a link-free disposable data copy and a fresh mods directory with stock ViceHook.dll and F04b.asi only. Verify both hashes against a pre-stage manifest. Use the existing guarded watched launcher with CLUB_PHONE=0. Confirm F04b start in ViceHook.log. Use manual play only. Keep the same location, lure and frame cap across three casts per mode. Pause reeling during a fight, briefly retrieve before a bite and release normally. Record any losses without forcing them. After exit archive the local log, restore both directories and verify original hashes.

Each row contains monotonic milliseconds, game timer, local player/task epoch, raw SDK Hold setting, phase, direction bits, rod byte, getter success, signed output, task speed, coefficient, candidate line length and right-stick magnitude. An epoch changes on a different player reference or task address. It is neither a cast ID nor save identity. No addresses or raw player IDs are logged. Absent fields use -1 or NaN. No fishing task means roughly one heartbeat per second. During a task the script samples once per ViceHook tick with one bounded log line, capped at 60,000 rows. SDK logging may add timing overhead. No landing observer, worker thread or persistent handle.

## Replay rules

The CLI defaults to no bonus. Explicit free-roam confirmation permits an offline counterfactual only. Adjacent samples must have the same valid setting, epoch, hooked phase 9 and finite positive coefficient within the probe's plausibility range. Both clocks must advance by 1–150 ms. A malformed record, restart, pause, transition, absent rod, unknown flag combination, missing pad observation, broken-line bit or missing field prevents projection. Heartbeats outside fishing are intentionally sparse and appear as gaps. Do not count them as dropped fight samples.

Require successful inward getter results matching positive task speed at both endpoints, direction 1, rod byte 0 or 8 and a strictly decreasing candidate line value. For setting 0 also require right-stick magnitude of at least 16,384 at both endpoints. This conservative half-axis threshold separates the near-center and large-deflection observations here. It is not a measured game dead zone. The line filter deliberately excludes opposed or stationary observations. It selects a subset of reeling and would bias any estimate of speed or difficulty. A rising line with idle input is a payout candidate. It cannot identify the cause. The sign of a negative player command alone cannot establish fish pull.

For eligible intervals replay the later getter value once at rank 0 and once at rank 4 using the F04a curve. The signed value is already processed. Never multiply by the shared coefficient a second time. No clamping, interpolation, time integration, hypothetical fish response or persistent progress. All other finite inputs pass through unchanged at both ranks. A missing input produces no comparison. Block indices group contiguous phase-9 observations by mode and epoch for inspection, not authoritative cast IDs. Review the gap counts before interpreting blocks.

## Local evidence · 14 December 2026

Probe commit `137e2aa`, SHA-256 `483d25e4b5d3bd1395069e5f0a2b6156a056b634ff762f8923608a21d3620daa`. Stock ViceHook 0.9.0 SHA-256 `09a195f4ca558cf93ac284f2efb161a5bd6958c11a4fde89c2e689f049151541`. CachyOS, Proton Experimental, VODKA ad61e45734ef-20261212201213, Series S mode, Xbox 1.0.2.1 / 1794606036. The watched launcher sets LARP_TRAINER=1 for plugin loading. No ViceMenu, EasyFishing, Club or other ASI staged. No automated game input. Log and game-window screenshots remain private under ignored captures/F04b/. Screenshots give coarse visual context without frame synchronization.

- Run 1 closed after 21 startup observations with no fishing task. Preserved run1.log. Rechecked backup and staged hashes before the second launch.
- Run 2 used the same disposable setup. The owner confirmed the same location, lure and frame cap. The first button-mode cast showed the lure prompt in phase 8 (first.jpg), Reel In in phase 9 (sample-1-9-0.jpg and sample-1-9-8.jpg), then the catch presentation and Throw Back in phase 11 (landing1.jpg). Phase 11 initially retained a positive getter sample, then the getter became inactive while the raw speed field stayed nonzero. The phase gate matters even when speed looks plausible.
- The owner confirmed multiple misses without a hookup in the second mode. Phase 8 returned directly to 4 once on button and six times on stick. These are non-hooked returns, with no confirmed post-hook loss or line break. A visible pause menu (sample-1-8-4.jpg) coincided with a gap of 1,600 ms wall time versus 34 ms game time. Neither task lifetime nor a missing sample identifies loss. A transition out of 9 ends eligibility immediately. A result screen alone does not identify the release button or when the fish returns to water.

- Closed the isolated window at the owner’s request. Both services were inactive and the process checks clear before restoring the original isolated mods and data. Original SHA-256 checks passed and the probe was absent. Live slot released.

### What the setting measures

The SDK name suggests a Boolean, but the local getter passes through values 0, 1 or 2 and maps larger values to 0. Treat the setting as an enum with an ambiguous fallback. The owner described the first set as press to reel. The visible X prompt and raw 1 support button input. A settings frame showed Fishing **Hold 2/3** during the switch (setting.jpg). The subsequent value 0 coincided with the right-stick prompt (sample-0-8-0.jpg) and large stick deflections. Do not equate 0 with proven physical stick activity or infer press duration from the setting.

### Observed signals in run2.log

| Setting | Hooked blocks | Hooked rows | Positive / zero / negative | Rod bit 3 set | Idle pairs with line increasing | Positive pairs with line increasing |
|---|---:|---:|---:|---:|---:|---:|
| Button (1) | 3 | 905 | 825 / 80 / 0 | 426 | 58 | 11 |
| Stick (0) | 3 | 1,203 | 689 / 499 / 15 | 498 | 213 | 1 |

All six blocks progressed from 8 to 9 to 11. The maximum within-fight wall interval was 79 ms. The candidate coefficient read 0.75 on all 11,765 valid readings. Median stick magnitudes during inward samples per fight were 1,526 / 1,615 / 1,471 for button and 35,742.5 / 34,592 / 35,198 for stick. In phase 8 the getter was positive on 569 button and 1,613 stick samples and negative on 34 stick samples before any hooked phase on those casts. Each of the six phase-11 blocks began with one residual positive sample. Neither sign alone identifies a fight.

The observed splash and rod bit 3 in sample-1-9-8.jpg support a struggle candidate. In the first fight, zero input coincided with line lengthening from about 26.0 to 28.5. In the two main sets 124 idle lengthening pairs also occurred with bit 3 clear. Do not equate this bit with all resistance or infer fatigue. A zero getter can coexist with line movement in either direction.

### Does controller data add anything?

Use the player task and native getter as the primary detector. The CLI counts candidate intervals again with all pad checks disabled, keeping the memory and timing rules identical. This diagnostic never changes the projection. It found 810 button and 678 stick intervals. The pad check excluded zero button and seven stick intervals. Five positive stick-mode rows were below the threshold, affecting adjacent pairs. All 825 positive button-mode rows were below it. A universal stick threshold would discard every button-mode positive. The seven disputed intervals could reflect processed motion after release or valid input near center. This recording cannot distinguish those cases. Keep the extra check conservative in replay and avoid making physical controls a dependency of a future adapter without stronger evidence. Raw setting 2 was untested and remains excluded.

### Offline projection only

| Setting | Eligible intervals per fight | Mean rank 0 | Mean rank 4 |
|---|---|---:|---:|
| Button (1) | 267 / 251 / 292 | 0.943641 | 1.13237 |
| Stick (0) | 239 / 183 / 249 | 0.988693 | 1.18643 |

Without free-roam confirmation the replay classified all 1,481 otherwise eligible intervals as unverified, with no projection. These are pooled sample means of the same selected signed inputs at 1.00× and 1.20×. Every excluded interval has zero bonus. Values above 1 are mathematical outputs. Actual saturation, catch time and loss probability remain unknown. Different initial line lengths, fish, pauses and sampling rates preclude a controlled comparison of mode performance.

### Integration decision

Keep live scaling disabled. The getter is entity-scoped and selected using the current player. It reports processed task activity, including lure and outgoing commands, without proving that the human is actively driving each frame. The coefficient is shared. Stable readings cannot demonstrate exclusive ownership, detect another writer setting the same value or guarantee cleanup on reload, script stalls, a lost entity or process interruption. S02 did not establish reliable save lineage or load completion. No persistent rank or automatic free-roam classification is justified.

The next discriminating trial is a separate read-only capture with synchronized physical button edges or stick angle, matched neutral intervals during calm and struggle, and a second non-player task if available. Compare the getter with physical release and line response across mode changes, pause, loss and cast exit. Verify any candidate input path is scoped to the current player and hooked interval before proposing a write. Require ownership and pre-unload cleanup independently. Leave EasyFishing absent.

[F04c](response.md) ran this comparison. Button input matched physical X edges, with a 1.2–1.7 s latched tail after release. Stick input follows rotation, not deflection. Only two hooked stick fights were recorded, so scaling stays disabled.
