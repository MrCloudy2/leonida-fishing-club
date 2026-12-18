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

## 0.4 · First playable career

Follow the [sequential implementation briefs](tasks/LOOP.md) and [buyer economics](docs/fishing-progression.md#two-repeatable-order-tracks). Each step inherits the previous playable build.

- [ ] LOOP1. Start empty, borrow a quick boat, track water, land a real fish, decide how to keep it, sell to a temporary buyer and go again. Disposable trials may simulate retention and balances with explicit labels.
- [ ] LOOP2. Play one legal and one dealer order, skip or repeat indefinitely, and earn strong dealer income without doing orders. Add purchased leads, harvest tags and dealer-only catches.
- [ ] LOOP3. Verify ownership, mission state, genuine keeps, licences, payment and restart behaviour. The trial does not qualify as a production build until these pass.

## 0.5 · Upgrades and locations

- [ ] LOOP4. Tune faster boats, lure access, cooler upgrades and fishing assistance. Refine the temporary sites and expand the waterfront network. Reuse Dot and buyer orders for introductions and dealer meetups.

## Later expansion ideas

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
