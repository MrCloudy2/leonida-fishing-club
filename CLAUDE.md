# Leonida Fishing Club · agent handoff

Offline GTA VI story mode, early alpha. Read [AGENTS.md](AGENTS.md), [task board](TASKS.md), [project state](docs/state.md) and the assigned brief. Follow the latest owner assignment. Use the task board and latest assignment for the current round. This file alone never grants live access.

## Resuming work from another model

Confirm the prior worker has stopped before editing. Use the same task worktree. Check `git worktree list`, `git status -sb`, `git rev-parse HEAD`, staged and unstaged diffs, untracked files and any existing GitHub PR. Read the local `captures/<task>-handoff.md` if present. If the branch predates this guide, use `git fetch origin` and `git show origin/main:CLAUDE.md` without switching branches.

A brief's fresh-branch instruction applies only on first start. Preserve uncommitted changes and ignored evidence. Never reset, clean, force-push or duplicate an existing assignment. If the PR is already merged, report that and stop. If only review remains, leave it to the coordinator. Resume at the first unfinished acceptance criterion. Reproduce uncertain results and clearly separate prior observations from new checks.

## Current assignments

Read the selected brief in tasks/ and any local checkpoint before resuming. Automate routine setup, menus, capture and verification. Use a Requires input prompt only when the owner must perform gameplay. Wait for the answer before proceeding with dependent steps. Never infer live access from an earlier assignment.

## Returning work

Keep a short local checkpoint under ignored captures/ with branch, commit, pending edits, evidence paths, test outcomes, next action, uncertainties and PR. For live work include the stage, backup, restoration procedure and slot status before changing the setup. Keep private details out of Git. Push the assigned branch explicitly by name and update its existing GitHub PR or open one against main. Include [the evidence report](CONTRIBUTING.md). Implementation agents do not merge.
