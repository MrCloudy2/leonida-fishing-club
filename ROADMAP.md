# Leonida Fishing Club roadmap

The goal is a fishing career you can play alongside the story. Contracts should pay for a licence, a legal catch should be worth taking to a buyer, and discovering a new species should teach you how to catch it again.

[Internal build](README.md) · [Task briefs](TASKS.md) · [Integration notes](docs/integration.md)

## 0.3.1 · Early alpha

Checked items describe implementation. See [evidence by branch](docs/state.md) for live coverage. Source is public. No binary has been released.

- [x] Automatic landing events with model, weight and duplicate suppression.
- [x] Two local phone apps with a shared fish emblem and dedicated loading screens.
- [x] Overview, 35 catalogue slots, hidden discoveries, four sorts, habitat and lure tips, top weights and catch history.
- [x] Passive contracts, optional timed challenges, XP and the solo Five-Fish Cup.
- [x] Three licence tiers paid from Club rewards, expiry and a dedicated Cooler tab with six, nine or twelve slots. Only licensed keeps are enabled.
- [x] Experimental exact wallet claims with receipt checks.
- [ ] Verify a purchase, expiry, full and blocked claims, and save/reload in live gameplay. Verify mission exclusions before broadly enabling rewards.

## 0.4 · Understand the fight and protect progress

**First priority** — link successful payload delivery to game-side application for the same operation. [S04](tasks/S04.md) distinguished a canceled menu action from a load but could not establish that link. Defer repeated menu trials until new evidence is available. Review the migration before changing live state. The local Keep demo makes this more urgent than adding a buyer.

**Fight research question** — does releasing the reel change the fish's behaviour, line tension, or both? Capture the first struggle, pause, recovery and loss reason on matched casts. Separate a line snap from a fish crossing under the boat. Keep uncertain results labelled. [Research protocol](research/README.md)

- [ ] Use [F01](tasks/F01.md) to classify fights from the live baseline. Verify player-only scaling and cleanup before enabling boosts. Reward practice while preserving tension and loss. Verify save ownership before persisting ranks.
- [ ] Measure time to calm, reel input, steering and tension cues. Test whether later bursts shorten or lengthen. Only show a fatigue meter if a stable signal survives another session.
- [ ] Identify when species and weight are chosen. Record lure, water, time, weather and fishing area. Estimate species rarity and weight distributions with sample counts. Avoid treating only landed fish as all bites.
- [ ] Scope the ledger to save and character, recover incomplete payments safely and test game-time jumps.
- [ ] Compare matching warm-cache fishing sessions on LarpCity and VODKA using frame times, memory, swap and input responsiveness. Keep both supported until the results justify a change.

**Exit test** — no duplicate credit on reload, no reward on a lost cast, and a documented distinction between observed mechanics and hypotheses.

## 0.5 · A reason to visit the docks

- [ ] Introduce the Club after reading *Off the Hook* and unlocking fishing spots. Send a one-time invitation after the magazine closes. Use first catch for returning saves. Explore a Club contact for invites and results.
- [ ] Replace the simulated keep action with a native Keep / Release decision. Preserve story and quest requirements. Add A Keep beside B Throw Back only while the normal landing prompt is active. Keep A visible with a lock and reason when blocked. Verify stow animation separately from screen closure.
- [ ] Add a legal fish buyer and tackle counter at a fishing supplier, with the same cooler upgrades as the app. Sell only eligible entries, once per receipt. Test pricing by species, weight and local demand.
- [ ] Add better lures and location-based commissions. Give active missions an optional delivery leg, destination, remaining time and clear failure conditions.

**Exit test** — earn a licence through contracts, buy it, legally keep a fish, unload it at a dock, buy a lure, save and reload without duplicating money or inventory.

## 0.6 · Risk, competition and discovery

- [ ] After a high-tier licence becomes relevant, introduce a black-market fish dealer by phone. Only opting into the contact unlocks unlicensed keeping. Mark those fish permanently and offer 60% of the legal price at a separate dock.
- [ ] Prototype infrequent witnessed poaching reports. Log simulated reports first. No report without an actual observer, no repeat rolls and no interference with missions.
- [ ] Add species and area competitions, personal records, entry rules and payouts. Keep the existing solo cup available.
- [ ] Validate an additional species against a known catchable fish. Expand the guide only after selection, rendering, fighting, releasing and saving work. Consider original models later.
- [ ] Stabilise the reusable phone API with a versioned format, example third-party app and controller tests. Keep Club purchases separate from generic app navigation.

## Independent capabilities

- The [standalone marker](tasks/M01.md) works on VODKA. Test route preservation and coexistence before 0.5 dock navigation. Review ownership and removal before integrating a supplier. The dock transaction must work without the marker.
- Start [original model feasibility](tasks/A01.md) early. Existing-species research can proceed separately. Require original geometry, distinct entity registration, rigging and animation before scaling up custom species.
- Investigate native stow and interruption before completing Keep. Extend to cutscenes, custom equipment and audio when a concrete interaction needs them. A reusable prompt API follows a second working use case.
- Review each standalone result before scheduling its own Club integration and regression tests.

## Before public release

Require a clean-source build, documented upgrade and rollback, third-party notices, save isolation, a compatibility matrix and a playtest checklist. Ship no personal state, diagnostic traces, game archives or copied game assets. Public source availability does not imply a supported binary release.
