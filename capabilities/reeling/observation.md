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

With exclusive rights, require both vodka-fishing and fishing-debug services inactive and neither vodka.exe nor larp.exe running before staging, restarting or restoring. Set the isolated originals aside intact. Make a link-free disposable data copy and a fresh mods directory with stock ViceHook.dll and F04b.asi only. Verify both hashes against a pre-stage manifest. Use the existing guarded watched launcher with CLUB_PHONE=0. Confirm F04b start in ViceHook.log. Use manual play only. Keep the same location, lure and frame cap across three casts per mode. Pause reeling during a fight, briefly retrieve before a bite and release normally. Record any losses without forcing them. After normal exit archive the local log, restore both directories and verify original hashes.

Each row contains monotonic milliseconds, game timer, local player/task epoch, Hold setting, phase, direction bits, rod byte, getter success, signed output, task speed, coefficient, candidate line length and right-stick magnitude. An epoch changes on a different player reference or task address. It is neither a cast ID nor save identity. No addresses or raw player IDs are logged. Absent fields use -1 or NaN. No fishing task means roughly one heartbeat per second. During a task the script samples once per ViceHook tick with one bounded log line, capped at 60,000 rows. SDK logging may add timing overhead. No landing observer, worker thread or persistent handle.
