# Coordinator handoff · 14 December 2026

Early alpha, public source only. No binary release. At takeover the private remote had only main at 0e3f9f8, no open issues or PRs. Two clean local development tips share that base. The separate Larp checkout has a local Wine rendering fix and is outside this integration.

| Baseline | Evidence | Limits |
|---|---|---|
| main · 0e3f9f8 | Landing reports on LarpCity and VODKA. VODKA rendered 0.3 phone frames. Offline C++, Lua, four Python tests and phone suite passed at takeover. | 0.3.1 has simulated phone Keep. Wallet, full controller flow, time changes and mission exclusions need live checks. |
| e01-event-probe · b6869c4 | Included in the Keep branch. Six reported VODKA releases share the catch-screen and release sequence. | Diagnostic only. No independent merge needed. |
| e01-native-keep · 2b1ebf1 | Five reported VODKA catches. A Store above B, cooler write and recast without a throw demonstrated. Offline suite including seven Python tests and phone checks passed. | Local, opt-in, unmerged. No verified stow animation or Larp parity. No new game run or Windows build during takeover. |

## Boundaries worth preserving

- Xbox Series 1.0.2.1, timestamp 1794606036. The modified ViceHook observes both entity cells, correlates a model with a bone query and weight within 250 ms of the bone, and suppresses repeats for ten seconds. The bridge flushes a 32-event history outside the observer. Session and sequence identify events, not saves.
- Club/main.lua owns progress and validation. The [phone](../phone/README.md) renders local views. A ticket authorizes a request against a view, not a durable catch or receipt. The wallet checks build, image size and code signatures. Keep build-specific offsets in wallet.inc. Preserve the ledger header.
- On the Keep branch read research/natives.md and research/e01-keep.md. The B callback did not surface through ordinary queue polling. Script-fiber prompts must die with the screen. The mission label is unavailable in free roam. Hiding a prompt does not grey it. Current A simulates B for closure and interrupts the hold. The game still treats the fish as released.
- The prototype logs success even if opening action.txt fails and starts closure without Lua acknowledgement. Release suppression checks a short time window and flag but does not bind the call to the captured ped. Treat both as integration blockers. A stale ticket, simultaneous B, or mission must never lose a fish or consume unrelated input.

## Decisions and next review

[PR #1](https://github.com/MrCloudy2/leonida-fishing-club/pull/1) merged at 7b8b130. Nine ledger tests passed. Accept the installation-wide lock on uncertain claims for the simulation. The synthetic checkpoint receipt cannot authorize real payouts. S02 merged in #4 at 1eac0e3. Seven manual loads matched the slot read. Backups can mimic reads. Lucia, lineage, completion and transaction inclusion remain unverified. S03 merged in #5 at 9f61b67. Replay yielded 13 candidates, ten ambiguous backup reads and no real confirmations. S04 merged in #8 at 8ab5dbe. Cancellation read headers only. Confirmation read slot 7 once and the world changed. No shared operation token tied delivery to game-side application. Keep automatic ownership and payment recovery blocked. See research/identity/S04.md. The interrupted trial was excluded. All 90 manifest entries matched after restoration and the testing slot is free.

[PR #2](https://github.com/MrCloudy2/leonida-fishing-club/pull/2) merged at f84f832. The [marker demo](../capabilities/markers/README.md) passed offline checks and cross-build. VODKA logs support objective movement, removal and recreation. Scale zero failed. Store icons, active routes, coexistence and ownership across reload remain open. No Club integration.

Keep [E01](../tasks/E01.md) on the local prototype. Require a visible locked A with the reason, preserve B and verify cleanup. Keep shops behind both gates. Review [independent leads](../research/prior-art.md) before commissioning capabilities. Show the owner a prompt API draft before any upstream PR. Update this page at handoff with new tips, evidence and unresolved risks.

## Source publication

The owner authorized public main on 14 December 2026. Keep local research branches separate. The original core uses MIT and phone/ uses GPL-3.0-only. See [notices](../NOTICE.md) and [binary release gates](../ROADMAP.md#before-public-release). Before publication the remote held only main, with no releases, Actions runs or artifacts. A pattern scan of the 94 historical file blobs through 4d29483 found no common credential or home-path matches. This was a limited review.

F04a merged in #3 at 2023841 with 18 passing simulator tests. F04b merged in #6 at f69ce2c. Six VODKA fights yielded 810 button and 671 stick intervals under conservative replay. The coefficient is shared. No live scaling. F01 merged in #7 at 498bcfb. All 13 archival segments lacked independent annotations. Use the five-minute pilot in research/fight-events.md when the live slot is free. Preserve ordinary loss conditions. Its proposed balance needs playtesting. All agents may adapt compatible features under the [reuse workflow](../CONTRIBUTING.md#reusing-other-mods).


## Current assignments

E01a merged in #9 at c311a58 after five review fixes. The offline C++ controller and Lua authority pass fault and replay tests. Before native integration verify stow evidence, ownership, mission exclusion, durable replay protection and the 500 ms exit window. Test phone actions racing a delayed release. No live activation.

[F02](../research/fight-trials.md) merged in #10. Seven button-mode fights across two sessions reproduced a tension signal and a 0.9 pull ratio across 12 burst transitions. No confirmed breaks. Stick trials and independent loss annotations remain open. F04c has completed its live trials. Automate routine work and reserve owner prompts for gameplay.

### Dispatch · 15 December 2026

- F04c uses a fresh chat with the F02 checkout. The short handoff and captures cover the setup, and the long prior chat predates the merged analysis corrections. Compare physical input and processed reel response across release, calm, struggle and stick use. No scaling.
- S05 uses a fresh chat with the S04 checkout. The latest chat focused on Keep and the S04 report isolates the missing evidence. Trace request identity through delivery and world activation offline, test ambiguity and define the smallest diagnostic needed. No port edits or game access.

S05 merged in #11 after six review fixes. The [offline validator](../research/identity/S05.md) found no supported load confirmations across 28 story reads. Three read-to-world associations lacked independent evidence. Persistence and payment recovery still require verified delivery, world activation and save lineage. The next offline step is to test request correlation across the port and title boundary.

F04c merged in #12. Button input stayed active for 1.2–1.7 seconds after release in 38 measured cases. Three measured stick releases took at most 59 ms. See [input response](../capabilities/reeling/response.md). No live scaling. The VODKA upgrade followed these trials.

The owner prioritizes easier late-game fishing with large lures. Prototype [F05](../tasks/F05.md) first to compare rank-based tension cues. Keep faster reeling open pending player-only input and cleanup evidence. Break timing remains unverified. No new gameplay benefits are active.

### Parallel offline assignments · 15 December 2026

- F05 starts fresh using the short F04c handoff and corrected replay. The previous input researcher is busy verifying the runtime. The upgrade held game access during this assignment.
- C01 starts fresh. The catalogue and prior art provide the species evidence needed for an independent audit. The save researcher’s history has little overlap.
- P01 starts fresh. The phone fixture and SDK brief give a smaller starting point than the Keep transaction history. Keep app registration and invitation experiments isolated from production.

P01 merged in #13. The [phone SDK prototype](phone/README.md) passed 32 offline tests including reserved folder and action replay regressions. The invitation uses installation-wide state. Magazine events, mission and phone blockers, profile ownership and live controls still need evidence. An alias can occupy a default tile read-only. No DLL integration.

C01 merged in #14. The [catalogue](../research/catalogue/README.md) validates all 35 Club keys. Six species have recorded landings. Local spot and lure assignments remain unverified. Keep both lure conflicts marked and bluefin out of production.

F05 merged in #15. The [offline tension prototype](../capabilities/tension/README.md) compares five ranks on ten recorded fights. Higher ranks reacted sooner but changed direction more often. Parameters were tuned on these same fights. A matched large-lure trial and qualifying stick releases are still needed. No live HUD, XP writes or break predictions.

### Next offline assignments · 15 December 2026

- F03 reuses the C01 researcher for knowledge of overlapping capture sets and their evidence limits. Use a new branch from current main.
- F05b starts fresh. The merged Python oracle includes review corrections and the next work is native rendering, a different implementation from the replay.
- S06 starts fresh. The merged S05 contract supersedes the earlier validator context. The new work concerns port-side instrumentation and buffer lifetimes.

All three assignments completed offline.

F03 merged in #16. The [selection replay](../research/selection/README.md) found ten eligible trace landings across two sessions. At a one-second cutoff, recent sightings identified four species correctly versus six for the most common species in the training data. All eight traced weights first appeared at landing. Keep landing-only rewards. Future trials need synchronized phase, species and weight observations across independent sessions.

F05b merged in #18. The [native cue](../capabilities/tension-native/README.md) matched the Python model on ten archived fights at all five ranks. Re-enabling requires a supported non-hooked sample. Nothing is installed. Live placement, readability, repaint cost and large-lure benefits remain unverified.

S06 merged in #17. Both pinned Larp builds reproduced the [delivery diagnostic](../research/identity/delivery/README.md). Overlapping header writes invalidate bindings. A simulated title recycling identical bytes at the same address still produced a false confirmation on both builds. A pointer and digest cannot establish ownership. Require independent title-side request identity and activation evidence before enabling persistence or payments. No live port changes.

## VODKA verification · 15 December 2026

The default test runtime is 0.7.5 (926b76cb0a93-20261215054955) with ViceHook 0.9.0. The live slot is free. On disposable copies the controller, one landing, Club phone and Catch Log worked. A warm relaunch reached free roam in 31 seconds. Both gameplay and relaunch shut down cleanly. The original saves, Proton prefix and mods matched the pre-upgrade manifests. Primary saves were not loaded. The previous runtime and cache remain available for local rollback.

Allow for an A press on the title screen. Seven handled first-chance exceptions at ViceHook.dll+0x719b6 occurred around the landing. The same signature was seen on 0.7.0. It did not recur on the warm relaunch. Check it on future landings. Earlier research still describes its original builds. The standalone tension display was not installed or tested here.

## Dispatch · 15 December 2026

- F05c alone holds the live slot. Reuse the native cue worker for its recent adapter, build and replay context. Check the merged re-arm fix before staging.
- P02 is offline. Start fresh with the merged SDK and explicit integration notes. The earlier prototype history adds little to host testing.
- A01 is offline. Start fresh because the model conversion work is independent of the prior fishing experiments. Defer all game loading and rendering checks.

## Owner priority change · 15 December 2026

The first playtest now covers legal retention, the shop, passes, cooler and wallet collection. A Club quest or introduction comes before new species. F05c stopped before staging or launching. The live slot is free. Preserve its untested draft privately.

- E02a replaces A01. Reuse the newly started worker on a separate branch because only a short survey preceded the change and a clean base is available. The shop brief supersedes the earlier model assignment.
- Continue P02 with the existing worker to keep host integration context and test the actual Club actions.
- Next integrate the shared shop and app rules with one ledger. Validate the first-pass earning path, catch eligibility, stow and save isolation before the owner playtest. Keep uncertain wallet claims locked.

## E01b dispatch · 15 December 2026

E01b holds the only live slot. A fresh worker can read the merged controller and the private prototype notes directly. The previous live worker's context is largely about the paused tension display. Verify release and cleanup first, and keep real inventory disabled until stow, ownership and mission evidence are available.

E02a merged in #19. The offline shop model covers licences, cooler upgrades and supplier sales. The first Shore pass is affordable after ten qualifying catch-and-release landings in the single-species fixture. Persist the landing guard, session history, receipts and inventory together before enabling any sale. No in-game shop or wallet test yet.

P02 merged in #20. Phone host tests exercise the Club Lua app with synthetic inputs, time and wallet. Licence and Cooler actions, focus and write failures passed offline. Check controller flow, file delivery and rendering on a disposable profile before claiming live support. Wallet collection still uses the existing separate claim flow.

## Offline dock integration · 15 December 2026

- E02b reuses the shop worker. Its recent replay and migration fixes carry directly into the ledger adapter. Read the extra validation merged in #19.
- E02c reuses the phone host worker. Its controller and Lua test harness experience transfers to the counter without revisiting the full phone history.
- Both start on new branches after #20. The common interface is the merged E02a state and receipt. Each tests independently with injected dependencies. E01b retains exclusive live access.

E02b merged in #21. The offline ledger tests cover migration, pending claims, mismatched revisions, write failures and readback. The production Club writer still drops shop metadata. Route all saves through one writer before enabling transactions. E01b released the live slot after two verified releases. No genuine stow was observed.

E01b merged in #23. Two disposable VODKA releases showed flag 32 within 41 ms of B. Its first clear at 3989 and 3996 ms is a proxy for control return. Mission status remains unknown. The replay now rejects ambiguous prompt order, repeated openings, duplicate landings and late callbacks. Its only positive stow example is synthetic. Keep inventory writes disabled until there is independent evidence. The revised observer has only been checked offline. Adjust the informational overlay position before the next trial.

E02c merged in #22. An offline counter upgrade passed through the E02b ledger and survived reload. Replaying the same quote charged nothing. Missing acknowledgements require reconciliation before another purchase. The production writer, in-game counter location, controller mapping, mission and save identity and genuine stow evidence remain open.

## Supplier integration dispatch · 15 December 2026

- E02d alone holds the live slot. Reuse the last VODKA trial worker for its current staging and restoration knowledge. Start from the merged counter on a new branch. Use a fresh disposable setup.
- E02e owns the shared Lua changes. Start fresh with the merged ledger and counter tests. The earlier shop worker has several rounds of superseded migration and review history.
- M02 starts fresh. The small SDK adapter needs the merged upstream headers and local M01 notes. The old marker experiment predates the new API.

M02 merged in #24. The optional marker adapter resolves the new ViceHook exports when available. The pinned 0.9.0 runtime has no such exports. Shop transactions remain independent of marker availability. The host must invalidate ownership after unexpected loads. Live coexistence and route checks remain open.

E02e merged in #25. The packaged Club script routes linked profiles through the shared ledger. Its 22 offline integration cases include mixed-owner backlogs, owner uncertainty at startup, missing anchors, claims and interrupted saves. A managed catch needs ownership and mission evidence for that landing. Unknown or changed ownership holds the linked profile for this session. The installed ViceHook lacks these providers and continues to use legacy mode. Counter binding and live verification are pending.

### E02d supplier counter · 2026-12-15

The owner verified placement, Use, a single synthetic $10 sale, cancellation and walk-away closure in ViceMenu on VODKA 0.7.5. Both isolated attempts restored the original trees. The live slot is free. The first launch stalled before Lua ran, with cause unknown. The second used the Club-built ViceHook with its trial features inactive. The keyboard trial had no persistent balance or Club integration. Next connect the counter to the single Club writer and verify a fixed location and controller interaction before production.

### V01 dispatch · 2026-12-16

Use a fresh migration worker. The E02d worker knows the launcher but the recorded handoff covers both launches, and the new work requires an independent comparison of upstream with the Club patches. V01 alone holds the live slot. Further assignments await verification and explicit owner direction.

### V01 migration verified · 2026-12-16

The isolated VODKA 0.7.5 default now uses the Club build of ViceHook 0.10.1 and matching official ViceMenu. Controller, menu, both phone apps, one landing and warm restart passed. Only one hook may be present under Wine. See [verification and limitations](../research/vicehook.md). The live slot is free. Further assignments await explicit owner direction.

### Dock integration dispatch · 2026-12-17

E02f starts fresh. The E02c worker knows the controller, but its earlier phone work predates the merged E02e owner checks. The current binding contract and packaged tests are shorter to read than restoring both histories. E02g starts fresh because E02d used a different runtime and keyboard input. V01 and M02 now document the relevant APIs. E02g alone may run the game. E02f owns the shared Lua path.

### E02f · 2026-12-17

The packaged counter and phone passed shared-ledger tests with injected evidence. Commit-time game clock loss refuses a pass. A brief owner mismatch holds the session. The live host, location, owner, mission and stow evidence remain open. No runtime changes.

### 2026-12-17 · E02g and V02

Key Lento trial verified controller navigation, cancellation, one synthetic upgrade and marker removal. A focus interruption left a dot until reload. Keep this isolated until cleanup and input ownership are resolved. V02 reuses the V01 worker because it already knows the custom patches and reversible deployment. Assess new Lua APIs before choosing the integrated host.

Prefer one worker per playable outcome across implementation, tests and a guarded trial. Split work where shared writers, live access or unresolved evidence require it. Keep reports brief. Next target is a walk-up shop that shares pass, cooler, sale and reload state with the phone on a disposable profile. Keep test evidence separate from production eligibility.

### V02 · 2026-12-17

The isolated runtime and launcher package now use Club ViceHook 0.13.0 and the matching menu. [Verification](../research/vicehook.md) covers a landing, both apps and a warm restart. The counter ships dormant. Keep native landing detection and phone rendering. Test the Lua shop UI with the software overlay and verify focus, marker cleanup and receipts before enabling it. Live slot released.

### Playable supplier dispatch · 2026-12-17

E02h starts fresh with V02 deployment evidence and the merged E02f/g contracts. Replaying two migration histories would cost more than reading those handoffs. E01c starts fresh because the E02f worker knows the counter but the native reservation protocol is the main new work. QUEST01 starts fresh because the P02 worker's host and counter history adds little to writing the quest. Only E02h owns shared Club edits and game access.

### Key Lento supplier · 2026-12-17

The disposable supplier verified cancellation, a Shore pass, nine slots, a two-fish sale and phone synchronization. The replay retained three receipts, $245 and an empty cooler. The fixture stays separate from the release. Licensed Keep integration and Dot’s first delivery quest pass offline. Next verify actual ownership, mission exclusion and stow before enabling live retention, then connect the quest to the dock and phone.

### 2026-12-17 · First delivery and Keep evidence

Reuse the QUEST01 worker for the live supplier integration because it retains the dialogue, adapter and receipt edge cases. Reuse E01c offline because its native test harness and evidence boundary carry directly into E01d. Fresh workers would both need to reconstruct those contracts. Only QUEST02 owns shared Lua and the live slot.

### QUEST02 · 2026-12-17

The Key Lento trial verified decline, interruption, acceptance, one $10 sale, the chart and reload without repeated rewards. The original installation was verified and the live slot released. Review fixed D-pad Right accepting an offer and the stale decline button after a phone reply. Both fixes passed packaged offline tests. The invitation can appear during loading and one unexpected shop pause remains unexplained. Production still needs reliable save, mission and stow evidence.

### Native storefront dispatch · 2026-12-17

N01 starts fresh. E02g used an older hook and a different rendering path. The current supplier and V02 handoffs cover the live setup more cheaply than restoring that history. N02 starts fresh because QUEST02 covered dialogue and the new task needs independent input arbitration. N03 starts fresh because the M02 worker predates the Lua marker API and its lifecycle. Only N01 touches the shared Club, packaging or game. All three use key_lento as the trial identifier.

## N04 dispatch

Fresh context. N02 covered input arbitration, but the new work centers on supplier layout and three merged modules. Reading their short handoffs and the N01 screenshot costs less than restoring the input review history. N04 owns shared shop edits. Live slot remains free.

## N04b · Live controller trial

Reuse N04 in its clean worktree on a new branch from main after #39. The same worker has the layout, fixtures and input tests in context. A fresh worker would need to reconstruct all three. Exclusive live slot for a guarded disposable controller test of the drawn storefront. Check tabs, prompts, cancellation, walk-away, receipts, phone balance, rendering and performance. Preserve the originals and return the slot after verified cleanup.

N04b finished on disposable data and released the live slot. The controller trial used Club credit. The next requested design uses game cash or bank for sales and purchases, reserves Club credit for quest rewards withdrawable at shops, raises prices and moves the counter to a building or dock. Payment proof, exact prices and placement remain open. See the [trial notes](../capabilities/storefront/README.md) for the GPU failure.

## E04 and N05 dispatch

E04 starts fresh. The ledger worker covered older credit rules and the relevant receipt and wallet contracts are short. N05 starts fresh on normal Claude. N03 has useful registry context but predates the controller and storefront changes. Reading its contract and the N04b trial handoff avoids replaying the old marker investigation. N05 alone owns live access and shared Club edits. E04 tests payments independently against the merged baseline.

E04 tested higher prices and the payment journal offline. Live story money remains disabled. The controller distinguishes cash owed from wallet confirmation. A missing or torn verification file blocks submission. A matching rollback of all local records still requires wallet-side evidence. See [payment limits](../capabilities/payments/README.md) before any integration.


N05 verified the Isla clubhouse entrance on a disposable profile. Four receipts left $45 Club credit and 12 cooler slots across three restarts. The first launch hit the previously observed title assert +0x8f67e7. The measured position stays private. A second site was tested offline only. Real money stays off and the live slot is free.

## LOOP1 dispatch

Fresh normal Codex Astra 6.3 Medium owns the build and exclusive live slot. The N05 worker used another provider and covered just the supplier. The merged fixture, short trial handoff and LOOP1 brief cover the useful context without replaying prior investigations. Batch legal, off-book and negative checks in one controller outing. Automate the warm restart where possible.

LOOP1 completed an isolated VODKA 0.7.5 trial. A real landing supplied a simulated cooler entry and a sale paid $776 in story cash. The 35 areas were free in this trial. The early large lure grant failed. Cleanup matched the original files, listings and links. Review removed the one-off memory scan, model lookup probe, stack dumps and automatic trace startup from the trial build. Rebuild before another test. No production activation. See [handoff](../tasks/LOOP1-handoff.md).

## LOOP2 dispatch

Fresh normal Claude Opus 5.5 High owns the complete LOOP2 branch and sole live slot. The existing LOOP1 worker used Codex. The earlier Claude shop worker predates the cash trip and phone changes. Reading the short handoff and current trip code avoids replaying the long research thread. Keep this worker through integration and review fixes.
