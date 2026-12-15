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

## 0.4 · First playable dock loop

This is the next owner playtest. Use the existing fish, one supplier and the Club app. The checklist describes the target build.

- [ ] Start with an empty ledger. Earn XP and Club credit through contracts while releasing every fish. Show the cost and remaining requirements for the first pass.
- [ ] Buy a seven-day pass at the shop or in the app. Both must show the same balance, coverage and expiry. Upgrade the cooler from six to nine to twelve slots.
- [ ] At landing, enable Keep only with confirmed permission for that catch and space in the cooler. Explain a locked Keep. Preserve Release and story interactions. An expired or insufficient pass, unknown eligibility or a full cooler must never add a fish. Verify actual stow before recording it.
- [ ] Inspect the catch in the app, visit the supplier, review the offer and sell it once. Cancelling leaves the fish untouched. Confirming removes exactly the sold fish and credits the Club balance once.
- [ ] Claim earnings into the current character's wallet once. Verify balances, passes and inventory after save and reload. Test interrupted claims, another slot and a character switch. Block uncertain payments and prevent cross-save progress.

Build [the shop rules](tasks/E02a.md) and [phone controls](tasks/P02.md) in parallel. Then connect the Club ledger, native Keep and dock interaction. Verify save ownership, mission exclusions and stow evidence before enabling real transactions. Use disposable profiles for integration tests. A simulated Keep or a test balance alone does not pass this milestone.

## 0.5 · First Club quest

After the dock loop passes, introduce a Club contact and a short first-delivery quest using the same supplier. Test accepting, declining, interruption, resuming and receiving the reward once. Prefer a short skippable introduction at the dock if the engine supports reliable cleanup. Complete the story introduction before expanding the catalogue or importing models.

## 0.6 · Later expansion ideas

- [ ] After a high-tier licence becomes relevant, introduce a black-market fish dealer by phone. Unlicensed keeping remains disabled unless the owner explicitly revisits that rule. Mark those fish permanently and offer 60% of the legal price at a separate dock.
- [ ] Prototype infrequent witnessed poaching reports. Log simulated reports first. No report without an actual observer, no repeat rolls and no interference with missions.
- [ ] Add species and area competitions, personal records, entry rules and payouts. Keep the existing solo cup available.
- [ ] Validate an additional species against a known catchable fish. Expand the guide only after selection, rendering, fighting, releasing and saving work. Consider original models later.
- [ ] Stabilise the reusable phone API with a versioned format, example third-party app and controller tests. Keep Club purchases separate from generic app navigation.

## Deferred research and supporting work

Resume fight telemetry, earned reel speed, tension cues, species selection, lure upgrades and port comparisons separately. None is required for the first dock playtest.

- The [standalone marker](tasks/M01.md) works on VODKA. Test route preservation and coexistence before adding navigation. Review ownership and removal before integrating a supplier. The dock transaction must work without the marker.
- Resume [original model feasibility](tasks/A01.md) only after the dock loop and story introduction. Require original geometry, distinct entity registration, rigging and animation before scaling up custom species.
- Investigate native stow and interruption before completing Keep. Extend to cutscenes, custom equipment and audio when a concrete interaction needs them. A reusable prompt API follows a second working use case.
- Review each standalone result before scheduling its own Club integration and regression tests.

## Before public release

Require a clean-source build, documented upgrade and rollback, third-party notices, save isolation, a compatibility matrix and a playtest checklist. Ship no personal state, diagnostic traces, game archives or copied game assets. Public source availability does not imply a supported binary release.
