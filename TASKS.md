# Claude task board

Copy this prompt into a Claude Code session attached to this repository. Change the ID to choose a different assignment.

> Read CLAUDE.md and TASKS.md. Take F01 on its own branch. Implement the deliverables, add regression tests, run the applicable checks and report observed results separately from hypotheses. Work offline where possible. If a live capture is essential, give me a short test script and the exact output needed. Do not restart the game or publish anything.

**Start with F01.** F01, S01, P01 and C01 can proceed independently in the listed areas. Assign each task to a separate checkout if editing concurrently. Keep changes to Club/main.lua serial. No task is currently assigned to an agent.

## F01 — Reel, struggle and recovery

**Owner area** — research/ and tests only. Read [the protocol](research/README.md).

Build a normaliser for time-stamped reel, steering, struggle onset, calm, landing and loss events. Start with synthetic event streams. Output one row per eligible cast for fights.py plus a separate count of excluded casts. Preserve repeated bursts for later analysis. Accept a timestamped mark for an obstruction under the boat.

**Done when** identical scenarios replayed at 20, 30 and 60 FPS give the same labels within one frame. Tests cover no bite, two bursts, deliberate pause, reeling through, line break, escape, boat obstruction and interruption. Supply a five-minute capture procedure. Do not equate any loss with a snap by default.

## F02 — Test for fatigue and line tension

**After F01.** Work in research/ and a separate opt-in diagnostics module. Trace only relevant game-script events on the debug profile. Carry the cast ID and monotonic time through the struggle. Compare a tension signal that falls quickly on release with a fatigue candidate that persists into later bursts. Check whether a line-break cue follows a threshold, accumulated overload, or a separate collision.

**Done when** a second session reproduces the signal, or a written negative result rules out specific candidates. Record sample counts, build, input mode, timing error and counterexamples. Keep guesses and probability estimates out of the player UI. No automatic reeling.

## F03 — Species selection and weight

**After F01.** Track when the first stable identity and weight appear relative to casting, hooking and landing. Use the existing landing event as ground truth. Compare water, lure, region and time. Include failed casts. Split normal, mission and record catches.

**Done when** predictions are timestamped before the reveal and scored against a held-out session. Report coverage and misses. If nothing reliable appears early, retain landing-only rewards. Publish aggregate distributions with sample counts and label proposed rarity separately from observed frequency.

## S01 — Save isolation and payment recovery

**Owner area** — new ledger fixtures and design under tests/ledger and docs/. Inspect Club/main.lua and wallet.inc. Identify stable character and slot identity. Model a pending, submitted, verified, blocked and ambiguous claim. Cover an earlier save loaded after payout, switching characters, a full wallet and a crash at each boundary.

**Done when** an offline migration test proves no duplicated reward, silent state loss or payment to the wrong profile. Document a reversible 0.3 migration. Propose the integration separately before changing the live transaction path.

## P01 — Magazine introduction and phone SDK

**Owner area** — phone/ and docs/phone. Prototype a generic app with a local fixture. Specify a one-time invitation triggered by reading Off the Hook, with a first-catch fallback for existing saves. Compare the magazine with an unrelated read and with discovering a hotspot by fishing.

**Done when** the demo can be registered without Club-specific code, normal phone controls return on close, and no unrelated app can trigger Club purchases. Document versioning, input, malformed files, duplicate app IDs, old saves and which triggers still need evidence.

## C01 — Field guide and additional species

**Owner area** — research/catalogue and docs/. Cross-check the 35 keys, habitat, lure and source confidence. Investigate Atlantic bluefin tuna alongside Yellowfin Tuna. Separate evidence for a model, label, spawn, selectable lure, fight, animation and landing. Check the conflicting amberjack and thread herring lure reports.

**Done when** a validator flags duplicate keys, missing guides and invalid tier/price rows. Produce a source table and a minimal new-species test plan. Do not add a quest target merely because a model exists.

## E01 — Real keep and release

**After S01.** Locate the release decision and mission exclusions. Show A Keep alongside B Throw Back only for ordinary landings. Disable A and explain the required licence or full cooler when blocked. Respect saved capacities of 6, 9 and 12 in a transaction with stable catch ID and legality fixed at retention. Keep the original release path available if the integration is unavailable.

**Done when** keeping, releasing, losing, expiring, full storage, double input and mission captures all have tests. One landing cannot produce two items. No mission item can be sold.

## E02 — Docks, tackle and deliveries

**After E01 and S01.** Build a supplier with the existing cooler upgrades and a separate illicit buyer in a simulated location fixture. Keep illegal retention disabled until a future dealer contact is explicitly accepted. Add a delivery contract and one better lure. Check proximity at hand-in, prevent expired deliveries and use a receipt for inventory and money.

**Done when** illegal entries are refused at a legal dock, the illicit preview rounds down to 60%, and reloading or retrying never duplicates cash or removes an unpaid fish. Bring location candidates to the user before attaching map markers.

## E03 — Witnessed poaching

**After E01.** Simulate one reporting opportunity per illegal keep. Require an actual observer facing the player with a clear view. Compare empty shore, occlusion, crowded dock, repeated NPC sightings and missions. Start with the design assumptions in [integration notes](docs/integration.md).

**Done when** log-only trials show no reports without a valid witness and no duplicate rolls. Keep live police consequences disabled until the false positives and mission behaviour have been reviewed.

## Q01 — Port and release checks

**Independent.** Compare like-for-like warm gameplay on VODKA and LarpCity. Fix the route, cap, resolution, upscaler, time of day and controller. Separate pipeline preparation, gameplay and app-open intervals. Use frame-time tails, RAM, swap and logged input misses alongside average FPS.

**Done when** a reproducible report shows the number and duration of comparable runs, acknowledges mismatches, and documents clean install, upgrade, disable and rollback. Never rank ports using the loading screen.
