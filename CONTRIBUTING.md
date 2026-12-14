# Contributing to the early alpha

Read [AGENTS.md](AGENTS.md) and [the board](TASKS.md). Start from the specified base. Use one branch per task and keep unrelated experiments separate. Return a branch and commit for local review or open a focused pull request against that base. Preserve third-party attribution and document the provenance of new dependencies.

## Evidence to include

- Give the objective, changed files, integration points, prior-art decision and durable findings.
- List commands and outcomes separately for compilation, [offline tests](docs/development.md) and live checks. Include failures, untested cases, rollback and the smallest remaining test.
- For gameplay include commit, game build, port, installed modules and switches, disposable profile setup, inputs, expected and actual results, repetitions and sanitized evidence references. Keep private captures local.
- Identify any change to saved state, controls, performance or other mods. Explain compatibility with old data and behaviour after an interrupted write.

The coordinator reviews evidence and records integration on the board after merge. Offline success leaves live behaviour pending. A prototype on one port proves only the observed cases. Source visibility and binary releases are separate decisions.

## Reusing other mods

For every assigned feature, look for a working implementation first. You may reuse a compatible library, integrate a supported API, or adapt the smallest useful part of a mod. No separate approval is needed for routine compatible reuse within scope.

1. Pin the source URL and revision. Read its licence, notices and file-specific exceptions, including separate terms for data, fonts, artwork and dependencies. A public download alone gives no permission to copy.
2. Record the upstream files, author, differences, licence and destination in NOTICE.md. Preserve all required notices in source and packages, including the complete MIT notice for substantial MIT code. Record modifications and supply source where required. Keep GPL phone changes in the GPL component. Avoid importing incompatible code into the MIT core.
3. If rights are missing or unclear, use documented behaviour to design an independent implementation or ask for permission before copying. Continue work on separable parts. Never bundle game assets or require an unreviewed download.
4. Test supported builds, conflicts, disable and rollback. Report what was reused, why and how to reproduce it. Update research notes even when rejecting an approach.
