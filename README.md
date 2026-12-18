<p align="center"><img src="phone/club.svg" alt="Sunset and a leaping fish" width="104"></p>

# Leonida Fishing Club

A story-mode fishing mod for **GTA VI on LarpCity and VODKA**. Land fish, fill a field guide, beat your best five-fish round and earn rewards through Club contracts. The Club and Catch Log run on the in-game phone.

**EARLY ALPHA · public source · 0.3.1 internal test build · no binary release** · Xbox Series 1.0.2.1 · ViceMenu 0.18.0

[Roadmap](ROADMAP.md) · [Task board](TASKS.md) · [Contributing](CONTRIBUTING.md) · [Branch evidence](docs/state.md) · [Mod survey](research/prior-art.md) · [Build and test](docs/development.md) · [Phone app API](phone/README.md) · [Fishing research](research/README.md)

![Six screens from the offline renderer showing Overview, sorted Species, fish details, Cooler, Cup and Quests](docs/club.png)

*Offline render with sample catches. The Club tracks its own records, so the game's lifetime records may differ.*

## Cash trips (first alpha, trial build)

The core loop works end to end in the `CLUB_TRIP` trial build: find a fish, fight it, store it, sell it for story cash. Tested live on VODKA 0.7.5, 18 December 2026.

<p align="center"><img src="docs/images/store-prompt.jpg" alt="Northern Red Snapper landed with the native STORE A and THROW BACK B prompt" width="49%"> <img src="docs/images/fight-readout.jpg" alt="Fight readout showing REEL, fish energy, line tension and line out" width="49%"></p>

* **Native Store prompt.** A landed fish shows the game's own catch screen with **Store (A)** next to Throw Back (B). Store records a simulated keep in the six-slot Club cooler. Physical stow is unverified. Use only a disposable save because sales change story cash.
* **Fight readout**, on by default in the trial. It shows **REEL** or **STOP REELING**, a fight counter, a countdown to the next fight, line tension with the 50 % shake mark, fish energy and line out. Afterwards it reports LANDED, LINE SNAPPED or FISH GOT AWAY. Fish fight in windows: about 5 s of struggle roughly every 12 s, each one weaker than the last. Reel in the calm and ease off during a struggle.
* **Real story cash.** Selling at the shop or the dealer pays the takings straight into your wallet through the game's own transaction. Each species has a listed price of 6× the field guide value, plus $2 per pound and a 25 % bonus above the challenge weight. The black-market dealer pays 25 % more. The first live sale paid $776.
* **Catalogue with fishing areas.** Every species lists its cash price and a purple map area to fish in. Navigation uses the native map.
* **Phone Overview** shows cash on you, cooler fill, last catch, fishing XP and your gear. *Navigate* can spawn a fast boat (Dinghy or Speeder) into the water ahead of you. *Large lure test* requests a Large Saltwater lure, but the game discarded the early grant.
* **What bites here.** While the lure is out, a panel lists the fish the game just spawned for your lure, the other fish swimming nearby that another lure would bring, and every species the game's spawn map allows at your spot.
* **Shop and black market** sit at temporary pins until real vendors are placed.

A Monte Carlo model (`capabilities/trip/balance.py`) puts a six-fish trip at about $400 for small fish and $2,000–2,800 for large ones, or roughly $0.5–5k per hour.

**Known issues.** On Wine the overlay draws over other windows placed on top of the game (ViceHook overlay design). Big fish still play their own hold-and-throw animation after Store. The Large Saltwater lure cannot be granted early. The game accepts the give and drops it, and the shop padlock is a story-progress check (Cal's fishing challenges). See research/fish/README.md. VODKA 0.7.x can crash mid-play with a GPU "device removed" error (VODKA issues #1050/#4086/#3923). Fixes are open upstream but not merged. The line snaps when tension reaches 100 %. Live tests confirmed it, and the readout counts down to that point.

## Your first trip

1. Open **Fishing Club** on the phone. Home shows your last three fish, XP, unclaimed rewards and licence.
2. Land a fish and release it as usual. The detector records it automatically when it comes out of the water. A bite or a lost fish earns nothing.
3. Open **Species**. Discovered fish come first. Pick one to see your latest and biggest catches, where to try again, a suggested lure and the licence tier for keeping it.
4. Visit **Quests** to accept a three-day species challenge. Your passive contract keeps running alongside it. **Cup** scores your single heaviest fish every five landings.
5. The separate **Catch Log** keeps your last ten catches. No manual tracing is needed.

| Control | Controller | Keyboard |
|---|---|---|
| Change tabs | D-pad left / right | Left / right |
| Move through species or available actions | D-pad up / down | Up / down |
| Cycle alphabetical, latest, biggest and most caught | X | X |
| Details or select an action | A | Enter |
| Confirm a selected purchase or action | A again | Enter again |
| Back or cancel | B | Escape |

If the icon is missing, try F11 with the phone open. For Club details and wallet claims, open ViceMenu → Lua mods → Leonida Fishing Club. This test profile uses **End**. Other profiles may use F4.

## Rewards and licences

Each recognised catch earns 10 XP. Rewards come from contracts. First Cast pays $75 for three fish, Mixed Bag pays $120 for two different species, and Heavy Lifter pays $150 for one fish of at least five raw pounds. Then the sequence repeats. The optional challenge pays $125 for the requested species within 72 in-game hours.

| Licence | XP required | Cost from pending rewards | Term |
|---|---:|---:|---:|
| Shore | 100 | $75 | 7 game days |
| Coastal | 250 | $200 | 7 game days |
| Offshore | 500 | $450 | 7 game days |

Buy or upgrade your licence on Home. Upgrades start a new term at full price. Reserve some pending rewards before claiming cash. A full wallet claim leaves no Club credit for a licence.

## Cooler

Open **Cooler** within 90 real seconds of landing a fish, before the next catch. Choose **Keep this fish** with A and confirm with A again. A grey button tells you which licence to buy or whether the cooler is full. The Club checks the licence again on confirmation. New unlicensed keeps are blocked. Existing illicit entries retain their original status.

Use up and down to select an upgrade or discard the first fish without payment. Six slots are free. Nine slots cost $100 in pending rewards and the final upgrade to twelve costs another $200. Upgrades survive licence expiry.

**Keeping is simulated.** The original Throw Back animation still plays. On main, A works inside the app only. An unmerged prototype adds a native Store prompt. Vendors and dealer introductions remain planned.

## Install on a test profile

1. Close the game. Back up the entire test save and mods directory. Use a separate story-mode profile. The Club currently shares progress across characters and save slots in one installation.
2. Use Xbox Series 1.0.2.1 (timestamp 1794606036). Build the [test package](docs/development.md) or use a trusted Club build. This repository contains source only.
3. Copy the package's mods directory over the test profile's mods directory. This replaces ViceHook.dll with the Club build and installs the official ViceMenu.asi 0.18.0. Keep the existing ViceMenu.ini. Check every loaded mods folder for duplicate hooks, including renamed copies. Use only one. Verify its hash after other installs. The [official installer](https://github.com/0x000NULL/vicehook/releases/tag/v0.18.0) can replace custom builds. Disable the previous CatchMonitor, manual traces and other phone renderers. Preserve the Club state files when updating.
4. Enable native mods and set `CLUB_PHONE=1` in the launcher environment. On Linux use the port's supported Proton launcher. Allow the pipeline cache to warm up.
5. Check `mods/ViceHook.log` for “ViceHook 0.18.0 (dev a822b7b Club)”, “Club ready” and “automatic landings ready”. Check `logs/club-phone.log` for “local phone apps started”. If troubleshooting, leave CLUB_PHONE unset to run the detector and ViceMenu without the phone renderer.

**Experimental wallet claims** request the full pending amount for the current character. Only test on a backed-up save in free roam with enough room under $20,000. Confirm the before/after balance and save the game. An uncertain payment locks further claims for review. Keep club.txt, receipt.txt and ViceHook.log together. The game and Club save independently, so rolling back a save can lose a payment or change a deadline.

To uninstall, close the game and restore the old mods directory. Keep a copy of mods/scripts/Club first. Removing the mod cannot undo an already saved game transaction.

## How fish spawning works

We have fully reverse engineered how the game decides which fish can be where. The rule comes from the game's own data and its fishing script, not from guesswork.

1. **Ambient fish.** The population streamer fills the water from popstream zones: polygons and cylinders in `americascommon/default/popstream*`. Each zone carries spawners. Each spawner names a desired-ped entry (`ai/desiredpedinfoanimals.zmt`) holding time windows and weighted model sets (`ai/ambientpedmodelsets.zmt`). Each set lists metapeds (`base/data/metapeds.zmt`), and each metaped is a fish model. The spawner type acts as a depth layer: shallow, mid water/bottom, deep/offshore or a mixed reef set. Time of day changes how many fish spawn, never which species.
2. **Bites.** When you cast, the fishing script (`shared.story000`) reads the models of the ambient fish already near the lure. It then spawns more of the species whose lure class matches yours. So a fish can only bite where its zone puts it in the water, and only on its lure class.

All 38 fish models are covered: 288 zones, 66 named water areas and 1,876 spawners. Predictions match live evidence. At the Key Lento pier the map gives Parrotfish, Snook, Permit, Spanish Mackerel, Spadefish and a reef mix. Those are the species the sonar saw before the cast, the script cloned and the streamer loaded. Every species spawned in live tests (125 spawns at the pier, 20 on the island reef) is in the map's list for that spot.

**Interactive spawn map.** [`research/spawn/habitat.py`](research/spawn/habitat.py) rebuilds everything from your own extracted game files and writes `habitat-map.html` from the [viewer](research/spawn/map.html). Open it in a browser to pan and zoom the whole map and see every zone coloured by depth layer. You can filter by species or lure. Click any point to list what can spawn there, with weights, time windows and zone ids. The generated map and `habitat.txt`, which feeds the in-game panel, contain game coordinates and stay outside Git. See [research/spawn](research/spawn/README.md).

**How heavy a fish is.** The game rolls the weight when the fish bites, between two bounds taken from the species range. In the species hotspot the roll is 75–100 % of the range, at any time. At dawn (05:00–09:00) or dusk (17:00–21:00) game time it is 50–90 %. Everywhere else it is 0–50 %. A heavier fish also fights harder. Tier, weight range and fight values for every species are in [research/fish](research/fish/README.md), and the spawn map shows them on a card when you click a species.

## Current evidence

The detector has logged landings on both ports. VODKA loaded the 0.3 phone module and drew app frames. Offline tests cover navigation, migration, receipts, timed contracts, licence expiry and cooler capacity. Exact payouts, timing across story changes and the full controller flow still need live verification. A mission fish may count. An unfamiliar model or a different landing sequence can be missed.

## Licence and reuse

Original core code is available under [MIT](LICENSE). The [phone component](phone/LICENSE) is GPL-3.0-only. See [third-party notices and data sources](NOTICE.md) and [how to reuse features from other mods](CONTRIBUTING.md#reusing-other-mods). This is an independent, unofficial story-mode project.

## Credits

The Club uses [ViceHook and ViceMenu](https://github.com/0x000NULL/vicehook/tree/v0.18.0), [MinHook](https://github.com/TsudaKageyu/minhook/tree/v1.3.3), the [Larp phone renderer](https://github.com/aaddrruuss/larp-phone-mod) and its ReVIctory base. The modified phone component is GPL-3.0-only. The build includes its modified sources and notices. Story credit logic draws on [Kerosene](https://github.com/ACDevkit/Kerosene/blob/main/src/wallet.cpp) under [MIT](Kerosene-LICENSE). Model keys use the [ped catalogue](https://github.com/DurtyFree/gta-vi-data-dumps/blob/main/peds.json). See [guide sources and caveats](docs/integration.md#guide-quality). No original game files, saves or runtime caches are distributed.
