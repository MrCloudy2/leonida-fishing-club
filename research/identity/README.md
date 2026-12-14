# S02 · Read-only save identity

**Keep production persistence and claims blocked.** On this VODKA build,
confirmed manual loads consistently read the selected slot's payload. Save As
produced a different event. Jason's inventory matched the editor's expected
owner. Neither the file events nor the native samples prove story lineage,
successful deserialization or inclusion of a transaction.

## Research and reuse · 14 December 2026

Rechecked the four upstream heads from [S01](../../docs/s01.md). No changes
at survey time. No third-party code or data imported.

- [Save editor, fe2e831 §10](https://github.com/0x000NULL/gta6-save-editor/blob/fe2e83188332f0baa2a2cf1fd152085545ef09f6/research/pso/findings/save.md#10-header-and-clock)
  and [inventory mapping](https://github.com/0x000NULL/gta6-save-editor/blob/fe2e83188332f0baa2a2cf1fd152085545ef09f6/editor.tmpl.html#L882-L883),
  MIT. Compare ASAV header bytes and inventory constants. A copied payload
  can retain the original slot. Section 6 describes content GUIDs shared
  across story milestones. No evidence they uniquely identify a playthrough.
- [ViceHook 0.9.1 SDK](https://github.com/0x000NULL/vicehook/blob/25fd98476d9fa805b3528c2c5a54b5f934b97f46/sdk/inc/natives.h)
  and [0.9.0 Lua interface](https://github.com/0x000NULL/vicehook/blob/c4f35328796b0b5119c0e2b1412a7839b10870fe/docs/lua-api.md),
  MIT core, ScriptHook VI NativeDB CC BY 4.0 as in [notices](../../NOTICE.md).
  Use the stock Lua interface. Found player and persistent-character queries,
  but no documented active save getter. Save operation status takes an
  argument with no proven connection to the last completed load. Never
  queue an operation. Model-switch autosave guards cannot supply identity.
- [Kerosene, fa6cc9a](https://github.com/ACDevkit/Kerosene/blob/fa6cc9adc9f4b1e6673873126b0fb9be2789e404/src/wallet.cpp#L547)
  and [ViceJobs, 2c44755](https://github.com/Picerus/ViceJobs/blob/2c44755d205e347b232689787ab38dcac12d7032/bank/src/plugin.cpp#L227-L256),
  MIT code, ViceJobs landmark data CC BY 4.0. Purse checks and transfer
  histories don't identify a loaded slot. Exclude both from the test.
- [Larp xgamesave.rs](https://github.com/gamingwithhomie/larp/blob/71b50182c96b20ceb3c339f70a3d10c846db5501/crates/larp-hle/src/modules/xgamesave.rs)
  (GPLv3, local source tree 0fef5865). The container reader resolves a
  version and reads requested blobs by index. This suggested observing
  directory events independently. VODKA is a fork, so verify empirically.
  Searches of public mod listings, releases and discussions found no
  corroborated slot or ancestry API. No SARC signal found in the default
  port log. [Switch controls](https://gtadojo.com/guides/how-to-switch-characters)
  and [mission order](https://www.gtafinder.com/missions) explain the dimmed
  partner option. These are secondary sources.

## Reproduce

From the repository root on Linux with Python 3 and Lua 5.4 run

```sh
./test.sh
python3 -m unittest discover -s tests/ledger -v
./research/identity/build.sh
(cd research/identity && lua5.4 test.lua)
python3 -m unittest discover -s research/identity -v
```

1. Reserve exclusive testing. Check both vodka-fishing and fishing-debug user
   services are inactive and neither vodka.exe nor larp.exe is running before
   every stage, restart and restore. Use only a disposable isolated data tree
   without links. Set the isolated originals (data and mods) aside intact.
   Work on a full independent copy. Never use a primary profile.
2. Use fresh mods with stock ViceHook.dll and ViceMenu.asi 0.9.0, updates and
   gameplay options off. Copy .build/S02/scripts and SHA256SUMS into mods.
   Verify stock hashes and run `sha256sum -c SHA256SUMS` there before each
   launch. Installing scripts/Identity opts in. Keep its private seed the same
   across runs. Don't stage Club, wallet, phone, prompt or other plugins.
3. Start `python3 research/identity/observe.py watch "$DISPOSABLE_DATA"`
   before launch. Wait for ready. Keep output under ignored captures/.
   Use the isolated guarded launch-watched.sh with CLUB_PHONE=0. Confirm one
   Lua mod running and S02 start in ViceHook.log. Use Game → Save Game and
   Load Game via normal controls. Use the sequence below, waiting for visible
   gameplay after each load. Record decisions separately from menu browsing.
4. Close normally, wait for the service and process to exit and stop the
   watcher with Ctrl+C **before** copying any snapshots. Between runs copy
   the complete disposable tree. For rollback use a fresh copy of the
   earlier whole tree while stopped. Never edit individual files.
   Run `python3 research/identity/observe.py compare "$FIRST" "$SECOND" "$THIRD"`
   on the stopped copies in chronological order. Output columns are step,
   actual container number, blob label, embedded slot byte, auto flag,
   per-slot history, progress label and directory generation. Labels are
   local to one comparison. Unknown includes a missing previously seen slot,
   ambiguous version or invalid prefix. This is no integrity verifier.
5. After shutdown remove the test directories from service, restore the
   untouched original directories, compare data with the baseline and check
   the probe is absent. Retire temporary copies. Keep all logs, screenshots,
   labels and seeds private. Release the live slot.

Lua polls at most four times per second, emits changes or a two-second
heartbeat and labels gaps over one second on resumption. While callbacks
are paused discard stale samples immediately. Candidate columns are player
character hash, persistent-character hash, inventory, model and expected
editor match (J/L/-). Question marks mean unavailable. Seeded equality
labels are local diagnostics with possible collisions, never durable IDs.
The Linux watcher uses monotonic time and the game log uses wall time.
Correlate by ordered test steps. Treat dropped events, watcher restarts,
multiple readers, menu-only activity and missing transitions as unknown.

## Observations

Three guarded runs on CachyOS, Proton Experimental, VODKA build
ad61e45734ef-20261212201213, Series S mode, Xbox 1.0.2.1 / 1794606036,
ViceHook and ViceMenu 0.9.0, Identity only, CLUB_PHONE=0 and LARP_TRAINER=1.
Live probe **abcfd45ea1bfecbbf53fe0720c4a59e6f72e29a7**. The subsequent
offline comparison adds progress and version columns, missing-slot reporting
and error handling. No change to the live Lua. Local references are
run1, run2, run2b and run3 (.events and .log) and compare.txt under captures/.

| Trial | Expected | Observed |
| --- | --- | --- |
| 1 · start, Save As A, load A twice | Auto, new destination, same manual source twice | Two startup payload reads of 15. New container and destination 8. Each confirmed load read 8 once. |
| 2 · restart A, Save As B, load B then A | A persists, B separate, A unchanged | Startup read 8 twice. Saving B produced new container and destination 9 without a payload read. Load read 9 then 8. |
| 2b · overwrite A, load an older mission, return to A | Same destination, different older source, later A | Destination 8, Don Gone payload 6, then payload 8. Older and later saves both showed 20% in the menu. |
| 3 · restart with trial 1 tree, load auto | Restored A then auto | Startup read 8 twice. Manual autosave selection read 15 once. Gameplay resumed after each. |

The run 2 watcher stopped between A's return and the overwrite. Re-established
coverage before the next menu action. No inference across that gap. In run 1
the stopped-game backup caused a burst of reads across every slot before
the watcher exited. Excluded these events. A reader alone can mimic a load.

| Field | Result and limit |
| --- | --- |
| Header vs payload | Menu enumeration read blob 1 across slots. All seven confirmed manual loads read blob 0 at the selected container. Startup repeated reads for one load. Neither read count nor last opened file is a load generation. |
| Container and header | Manual 6, 8, 9 matched +0x15c with +0x152 zero. Autosave 15 matched with flag one. No new automatic write observed. B was a normal Save As. Exact byte duplication across slots was synthetic only. |
| Checkpoint | A changed from version 1 to 2 with a different SHA-256 of blob 0, then returned to the exact earlier bytes and version 1 on restoration. B had distinct bytes at version 1. The autosave stayed byte-identical across snapshots. Equality can detect a known return only with independent history. |
| Lineage | +0x154..157 matched on both A versions, B and auto. Don Gone differed. This groups progression but cannot disambiguate branches, new stories or unseen checkpoints. No account or lineage key established. |
| Lead and inventory | All 91 candidate log lines across three processes gave the same player hash, model and inventory labels. The visible Jason matched c0000003. Persistent-character query yielded no usable value. The partner menu showed Lucia dimmed and RB did not switch. Lucia/c0000002 and return pending natural progress past Coffee Break. No downloaded saves or progression changes. |
| Transition quality | Loading, fade and heartbeat gaps appeared. Some candidate samples appeared before the intro finished. The first run even showed candidates before a fade. Never treat a candidate or a gap alone as completion. |

All offline commands passed. No LarpCity run, payment, game-state mutation by
the probe, save editing or production integration. Original isolated mods and
data restored, data compared byte-for-byte, services inactive, slot released.

**Next experiment.** On a naturally eligible disposable profile repeat
Jason → Lucia → Jason twice, then reload as each lead. Compare the player
hash and inventory pair through transitions. Independently correlate a
port-level successful payload read and a game-side load-complete signal with
a canceled load, a failed load and a real autosave. Require an authenticated
association with a specific story and checkpoint before persistence. None of
these observations proves ancestry or inclusion of a particular transaction.
