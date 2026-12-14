# Working on Leonida Fishing Club

Read [README.md](README.md), then pick the assigned ID in [TASKS.md](TASKS.md). The mod is for offline story mode. A clean checkout is sufficient for the standard tests. The live game and saves live outside Git.

1. State the task ID, what you will change and how you will verify it. Use one branch per task. Check the existing working tree and preserve other people's edits.
2. Keep research captures local under ignored captures/. Never commit game data, personal saves, process IDs, machine paths or raw traces. Use small synthetic regression fixtures.
3. Start with `./test.sh`. Also run `./test.sh --phone` for changes to app files, phone code or sorting. See [development](docs/development.md) for the Windows builds. If you have only source, mark live checks pending.
4. Keep hot callbacks bounded. Never do file I/O in a landing observer. Pair each event to its entity and game session. Distinguish a bite, landing, release, loss and mission fish.
5. Preserve old ledger versions and the first three lines read by the wallet bridge. Keep wallet changes explicit, session-bound and idempotent. Never replay a payment whose result is unknown.
6. Do not interrupt a running game or swap its DLLs without a requested test restart. Use a disposable save copy for any game-state test. Keep the primary profile untouched.
7. Report changed files, commands and results, evidence, remaining uncertainty and the smallest useful playtest. Update the roadmap only for verified milestones. Do not merge or publish a release as part of a research task.

## Coordination

The owner controls assignment and may authorize the coordinator to dispatch work. Work on one assigned brief. The coordinator maintains [state](docs/state.md), priorities and integration decisions. Use the base in the brief, especially for unmerged research. Keep shared Lua changes serial.

Before every assignment, the coordinator compares a fresh context with the best available existing worker, including workers from other tasks. Record the choice and one short reason in the dispatch note. Estimate how much the worker must read or rediscover, including any likely repeat compaction. Check the latest handoff, relevant evidence and recent work first. Treat compaction as a signal to check what survived. Reuse a worker for a focused follow-up when useful context remains. Prefer fresh context when the brief and artifacts are sufficient and the old history adds little. Keep worktree continuity separate from context choice. Preserve pending edits, evidence and exclusive testing rights. This decision does not itself authorize a launch or provider change.

Before designing a feature or investigating game internals, survey existing implementations. Start with [research leads](research/prior-art.md), then check current GTA VI repositories, releases, mod lists and discussions. Follow videos back to source. Use comparable RAGE work if needed. Record links, revisions, actual mechanisms, differences, evidence quality and the decision to adopt, adapt or reject. Document unsuccessful searches and continue the investigation. Verify assumptions locally. Never copy unlicensed code or proprietary assets.

On the maintainer's CachyOS machine use the existing isolated launcher and its service and process checks. For VODKA phone sessions this is the sibling vodka-test/play-phone.sh. Verify the staged package matches the tested commit first. If busy, defer. External contributors use their own isolated setup.

Follow [contribution and evidence rules](CONTRIBUTING.md). Update the relevant research notes and report back. Standalone demonstrations need separate integration and regression testing.

## Reuse across all assignments

Actively seek and reuse compatible features from other mods where they improve the assigned work. Follow [the reuse workflow](CONTRIBUTING.md#reusing-other-mods) and [component licences](NOTICE.md). Include the licence decision and pinned source in every survey. Verify coexistence with the original mod and fall back safely if both would control the same behaviour.
