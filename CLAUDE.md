# Working on Leonida Fishing Club

Read [README.md](README.md), then pick the assigned ID in [TASKS.md](TASKS.md). The mod is for offline story mode. A clean checkout is sufficient for the standard tests. The live game and saves live outside Git.

1. State the task ID, what you will change and how you will verify it. Use one branch per task. Check the existing working tree and preserve other people's edits.
2. Keep research captures local under ignored captures/. Never commit game data, personal saves, process IDs, machine paths or raw traces. Use small synthetic regression fixtures.
3. Start with `./test.sh`. Also run `./test.sh --phone` for changes to app files, phone code or sorting. See [development](docs/development.md) for the Windows builds. If you have only source, mark live checks pending.
4. Keep hot callbacks bounded. Never do file I/O in a landing observer. Pair each event to its entity and game session. Distinguish a bite, landing, release, loss and mission fish.
5. Preserve old ledger versions and the first three lines read by the wallet bridge. Keep wallet changes explicit, session-bound and idempotent. Never replay a payment whose result is unknown.
6. Do not interrupt a running game or swap its DLLs without a requested test restart. Use a disposable save copy for any game-state test. Keep the primary profile untouched.
7. Report changed files, commands and results, evidence, remaining uncertainty and the smallest useful playtest. Update the roadmap only for verified milestones. Do not merge or publish a release as part of a research task.
