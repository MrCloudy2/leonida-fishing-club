# Task board

**Current work** · VODKA 0.7.5 is the verified test default. Prioritize [one complete trip](docs/fishing-progression.md#first-playtest--the-sport-tax) with temporary shops before expanding individual features. The shared ledger passed offline tests. The supplier counter passed offline tests. The Club build of ViceHook 0.13.0 passed the V02 live trial. The live slot is free. N01 verified the native alert page with keyboard controls on a disposable profile. QUEST02 verified Dot’s first delivery on a disposable supplier profile. E02h verified the dock loop with disposable inventory. E02d verified a sale with synthetic credit in game. The shared Club save path passed offline tests. M02 passed offline tests. E01b observed two releases and no verified stow. Save ownership remains unverified. Automate routine testing and request owner input only for actual gameplay.

Read [AGENTS.md](AGENTS.md), [handoff](docs/state.md) and the selected file. Use main unless the brief specifies a local branch. Record results using [CONTRIBUTING.md](CONTRIBUTING.md).

## Core and supporting work

| Brief | Status | Needed for |
|---|---|---|
| [N05 · Physical tackle shop](tasks/N05.md) | [Isla trial](capabilities/locations/README.md) · one live site | Clubhouse door |
| [E04 · Game money and prices](tasks/E04.md) | Simulation verified · live payments disabled | Payments and progression |
| [N04 · Full-service tackle shops](tasks/N04.md) | [Controller trial](capabilities/storefront/README.md) · GPU error unresolved | Shop menu and navigation |
| [N01 · Native tackle shop](tasks/N01.md) | Keyboard trial passed · pad pending | Native storefront |
| [N02 · Contextual interaction](tasks/N02.md) | Offline tests passed · LT unverified | Browse and Talk |
| [N03 · Multiple suppliers](tasks/N03.md) | Offline tests passed · sites disabled | Locations and markers |
| [QUEST02 · Play Dot’s first delivery](tasks/QUEST02.md) | [Merged #35](capabilities/quest/README.md) · live fixture | Dock and phone quest |
| [E01d · Keep observer for V02](tasks/E01d.md) | [Merged #34](capabilities/keep/observer/README.md) · offline verified | Stow evidence |
| [E02h · Playable Key Lento supplier](tasks/E02h.md) | Merged #33 · live fixture | Dock loop |
| [E01c · Licensed Keep through sale](tasks/E01c.md) | Merged #32 · offline | Inventory integration |
| [QUEST01 · First delivery](tasks/QUEST01.md) | Merged #31 · offline | Quest preview |
| [V01 — ViceHook 0.10.1](tasks/V01.md) | [Merged #27](research/vicehook.md) · verified on VODKA 0.7.5 | Runtime migration |
| V02 — ViceHook 0.13.0 | [Merged #30](research/vicehook.md) · verified on VODKA 0.7.5 | Integrated supplier |
| [S01 — Save isolation and payment recovery](tasks/S01.md) | [Merged #1](https://github.com/MrCloudy2/leonida-fishing-club/pull/1) · offline only | 0.4 ledger design and migration tests |
| [S02 — Read-only identity probe](tasks/S02.md) | [Merged #4](https://github.com/MrCloudy2/leonida-fishing-club/pull/4) · incomplete identity evidence | Before production ledger changes |
| [S03 — Load evidence replay](tasks/S03.md) | [Merged #5](https://github.com/MrCloudy2/leonida-fishing-club/pull/5) · offline replay | Load completion validation |
| [S04 — Confirm a selected load](tasks/S04.md) | [Merged #8](https://github.com/MrCloudy2/leonida-fishing-club/pull/8) · completion unproven | Save ownership |
| S05 — Trace load completion | [Merged #11](research/identity/S05.md) · no verified activation | Save ownership |
| [S06 — Save delivery diagnostic](tasks/S06.md) | [Merged #17](research/identity/delivery/README.md) · activation unverified | Save ownership |
| [E01 — Real keep and release](tasks/E01.md) | Prototype only · final integration requires S01 implementation | 0.4 legal retention |
| [E01a — Keep acknowledgement](tasks/E01a.md) | [Merged #9](https://github.com/MrCloudy2/leonida-fishing-club/pull/9) · offline only | Before native Keep activation |
| [E01b — Live landing and retention evidence](tasks/E01b.md) | [Merged #23](capabilities/keep/trial/README.md) · stow unverified | Safe Keep and Release |
| [E02a — Legal supplier and fish sales](tasks/E02a.md) | [Merged #19](capabilities/shop/README.md) · offline only | First playable dock loop |
| [E02b — Shared Club and shop ledger](tasks/E02b.md) | [Merged #21](capabilities/shop/ledger/README.md) · offline only | Recoverable sales and purchases |
| [E02c — Supplier counter](tasks/E02c.md) | [Merged #22](capabilities/counter/README.md) · offline only | Local shop interaction |
| [E02d — Live supplier counter](tasks/E02d.md) | [Merged #26](capabilities/counter/trial/README.md) · live synthetic sale | In-game shop controls |
| [E02e — Shared Club save path](tasks/E02e.md) | [Merged #25](capabilities/shop/ledger/README.md) · offline only | Durable purchases and inventory |
| [E02f — Counter and Club ledger](tasks/E02f.md) | [Merged #28](capabilities/counter/host/README.md) · offline verified | Shared shop and phone balance |
| [E02g — Controller and marker trial](tasks/E02g.md) | [Merged #29](capabilities/counter/dock-trial/README.md) · live synthetic upgrade | Walk-up supplier |
| [E02 — Docks, tackle and deliveries](tasks/E02.md) | Blocked by E01 and S01 integration | Later dock expansion |
| [E03 — Witnessed poaching](tasks/E03.md) | After E01 and dealer consent | 0.6 log-only witness trials |
| [F01 — Reel, struggle and recovery](tasks/F01.md) | [Merged #7](https://github.com/MrCloudy2/leonida-fishing-club/pull/7) · offline normaliser | Deferred cast dataset |
| [F02 — Test for fatigue and line tension](tasks/F02.md) | [Research merged #10](research/fight-trials.md) · break cue open | Deferred fight research |
| [F03 — Species selection and weight](tasks/F03.md) | [Merged #16](research/selection/README.md) · early prediction unproven | Deferred selection research |
| [F04a — Offline skill prototype](tasks/F04a.md) | [Merged #3](https://github.com/MrCloudy2/leonida-fishing-club/pull/3) · simulation | F04 rank and adapter tests |
| [F04b — Reel input observation](tasks/F04b.md) | [Merged #6](https://github.com/MrCloudy2/leonida-fishing-club/pull/6) · six baseline fights | Before native scaling |
| F04c — Match physical input to reel response | [Merged #12](capabilities/reeling/response.md) · scaling deferred | F04 scaling decision |
| [F04 — Earned reel speed](tasks/F04.md) | After F04a · persistence requires verified ownership and mission checks | Deferred skill trials |
| [F05 — Read tension as a fishing skill](tasks/F05.md) | [Merged #15](capabilities/tension/README.md) · offline only | XP-assisted fishing |
| [F05b — Native tension cue](tasks/F05b.md) | [Merged #18](capabilities/tension-native/README.md) · offline only | Large-lure trial |
| [F05c — Large-lure tension display trial](tasks/F05c.md) | Paused · preserve partial work | XP display decision |
| [C01 — Field guide and additional species](tasks/C01.md) | [Merged #14](research/catalogue/README.md) · offline audit | 0.6 species validation |
| [P01 — Magazine introduction and phone SDK](tasks/P01.md) | [Merged #13](docs/phone/README.md) · offline only | 0.5 invitation and 0.6 app API |
| [P02 — Phone host integration](tasks/P02.md) | [Merged #20](docs/phone/README.md) · live checks pending | App registry and navigation |
| [Q01 — Port and release checks](tasks/Q01.md) | Ready · repeat on candidate build | Port comparison and release checks |

## Independent capabilities

| Brief | Start | Required by | Standalone deliverable |
|---|---|---|---|
| [M01 · Map marker](tasks/M01.md) | [Merged #2](https://github.com/MrCloudy2/leonida-fishing-club/pull/2) · standalone VODKA demo | 0.5 dock navigation | One owned, movable marker with reload and teardown evidence |
| [M02 · Optional shop marker](tasks/M02.md) | [Merged #24](capabilities/markers/README.md) · offline only | Dock navigation | One optional marker with a tested fallback |
| [A01 · Original model](tasks/A01.md) | Deferred until after the first quest | Before original species production | Import feasibility report and reversible geometry demo if supported |

M01 needs route, coexistence and ownership checks before integration. A01 live loading is deferred. Commission separate integration briefs after standalone review. See the [roadmap](ROADMAP.md) for animation, entity and audio dependencies.

## Integrated baseline

0.3.1 includes the landing observer, local apps, contracts, licences, simulated cooler and experimental claims. See [verification by branch](docs/state.md). Native Keep remains local.
