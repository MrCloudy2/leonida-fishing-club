# Contributing to the early alpha

Read [AGENTS.md](AGENTS.md) and [the board](TASKS.md). Start from the specified base. Use one branch per task and keep unrelated experiments separate. Return a branch and commit for local review or open a focused pull request against that base. Preserve third-party attribution and document the provenance of new dependencies.

## Evidence to include

- Give the objective, changed files, integration points, prior-art decision and durable findings.
- List commands and outcomes separately for compilation, [offline tests](docs/development.md) and live checks. Include failures, untested cases, rollback and the smallest remaining test.
- For gameplay include commit, game build, port, installed modules and switches, disposable profile setup, inputs, expected and actual results, repetitions and sanitized evidence references. Keep private captures local.
- Identify any change to saved state, controls, performance or other mods. Explain compatibility with old data and behaviour after an interrupted write.

The coordinator reviews evidence and records integration on the board after merge. Offline success leaves live behaviour pending. A prototype on one port proves only the observed cases. Source visibility and binary releases are separate decisions.
