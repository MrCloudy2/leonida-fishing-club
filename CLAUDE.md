# Leonida Fishing Club · agent handoff

Offline GTA VI story mode, early alpha. Read [AGENTS.md](AGENTS.md), [task board](TASKS.md), [project state](docs/state.md) and the assigned brief. Follow the latest owner assignment. The examples below describe the S03/F04b round only. This file alone never grants live access.

## Resuming work from another model

Confirm the prior worker has stopped before editing. Use the same task worktree. Check `git worktree list`, `git status -sb`, `git rev-parse HEAD`, staged and unstaged diffs, untracked files and any existing GitHub PR. Read the local `captures/<task>-handoff.md` if present. If the branch predates this guide, use `git fetch origin` and `git show origin/main:CLAUDE.md` without switching branches.

A brief's fresh-branch instruction applies only on first start. Preserve uncommitted changes and ignored evidence. Never reset, clean, force-push or duplicate an existing assignment. If the PR is already merged, report that and stop. If only review remains, leave it to the coordinator. Resume at the first unfinished acceptance criterion. Reproduce uncertain results and clearly separate prior observations from new checks.

## S03 · save evidence analyst

Continue [S03](tasks/S03.md) on `feature/s03-load-evidence`, under research/identity/ only. Read docs/s01.md and research/identity/README.md. Seven selected payload reads matched manual loads, but a backup also generated reads. Build and verify the offline replay classifier against negative controls. Identify independent evidence needed for completion. Keep synthetic signals distinct from observed events.

Use synthetic fixtures and existing isolated logs only. No game, process inspection, saves, staging or runtime access. Run `./test.sh`, `python3 -m unittest discover -s tests/ledger -v`, `python3 -m unittest discover -s research/identity -v`, `(cd research/identity && lua5.4 test.lua)` and the new replay checks. Report false confirmations and unresolved cases.

## F04b · reel input investigator

Continue [F04b](tasks/F04b.md) on `feature/f04b-reel-observation`, under capabilities/reeling/ only. Read [F04](tasks/F04.md), capabilities/reeling/research.md and the S02 findings. The five-tier progression is simulated. Measure vanilla behaviour and compare ranks zero and four offline on the same inputs. No bonus writes, automation, payments or production changes.

Before any live work verify exclusive assignment, prior worker status, launcher guards, isolated backup and staged build. If the previous session might still be running or restoration is outstanding, reconcile it with the coordinator first. Do not start a second game, replace files mid-session or overwrite a backup. Reuse valid captures. Run `./test.sh --phone`, `./capabilities/reeling/test.sh` and probe checks. Document observed versus projected results and restoration before releasing the slot.

## Returning work

Keep a short local checkpoint under ignored captures/ with branch, commit, pending edits, evidence paths, test outcomes, next action, uncertainties and PR. For live work include the stage, backup, restoration procedure and slot status before changing the setup. Keep private details out of Git. Push the assigned branch explicitly by name and update its existing GitHub PR or open one against main. Include [the evidence report](CONTRIBUTING.md). Implementation agents do not merge.
