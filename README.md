<p align="center"><img src="phone/club.svg" alt="Sunset and a leaping fish" width="104"></p>

# Leonida Fishing Club

A story-mode fishing mod for **GTA VI on LarpCity and VODKA**. Land fish, fill a field guide, beat your best five-fish round and earn rewards through Club contracts. The Club and Catch Log run on the in-game phone.

**0.3.0 · private test build** · Xbox Series 1.0.2.1 · ViceMenu 0.9.0

[Roadmap](ROADMAP.md) · [Pick a Claude task](TASKS.md) · [Build and test](docs/development.md) · [Phone app API](phone/README.md) · [Fishing research](research/README.md)

![Five screens from the offline renderer showing Overview, sorted Species, fish details, Cup and Quests](docs/club.png)

*Offline render with sample catches. The Club tracks its own records, so the game's lifetime records may differ.*

## Your first trip

1. Open **Fishing Club** on the phone. Overview shows your last three fish, XP, unclaimed rewards, licence and cooler.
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

Buy or upgrade in Overview. Upgrades start a new term at full price. Reserve some pending rewards before claiming cash. A full wallet claim leaves no Club credit for a licence.

**Keeping a fish is simulated.** After a catch, use Overview within 90 real seconds or before your next catch. The six-slot cooler is separate from the game inventory. The original throw-back animation still plays. A fish kept below its licence tier is marked illicit permanently. ViceMenu previews an illicit price of 60% of the legal value. Freeing the oldest slot discards that entry without payment. Buyers, police reports and true in-game retention are planned.

## Install on a test profile

1. Close the game. Back up the entire test save and mods directory. Use a separate story-mode profile. The Club currently shares progress across characters and save slots in one installation.
2. Start with ViceMenu.asi 0.9.0 and the matching supported game build. Build the [test package](docs/development.md) or use a trusted Club build. This repository contains source only.
3. Copy the package's mods directory over the test profile's mods directory. Keep exactly one ViceHook.dll, the modified version in the package. Disable the previous CatchMonitor, manual traces and other phone renderers. Preserve the Club state files when updating.
4. Enable native mods and set `CLUB_PHONE=1` in the launcher environment. On Linux use the port's supported Proton launcher. Allow the pipeline cache to warm up.
5. Check `mods/ViceHook.log` for “Club ready” and “automatic landings ready”. Check `logs/club-phone.log` for “local phone apps started”. If troubleshooting, leave CLUB_PHONE unset to run the detector and ViceMenu without the phone renderer.

**Experimental wallet claims** request the full pending amount for the current character. Only test on a backed-up save in free roam with enough room under $20,000. Confirm the before/after balance and save the game. An uncertain payment locks further claims for review. Keep club.txt, receipt.txt and ViceHook.log together. The game and Club save independently, so rolling back a save can lose a payment or change a deadline.

To uninstall, close the game and restore the old mods directory. Keep a copy of mods/scripts/Club first. Removing the mod cannot undo an already saved game transaction.

## Current evidence

The detector has logged landings on both ports. VODKA loaded the 0.3 phone module and drew app frames. Offline tests cover navigation, migration, receipts, timed contracts, licence expiry and cooler capacity. Exact payouts, timing across story changes and the full controller flow still need live verification. A mission fish may count. An unfamiliar model or a different landing sequence can be missed.

## Credits

The Club uses [ViceHook and ViceMenu](https://github.com/0x000NULL/vicehook/tree/v0.9.0), [MinHook](https://github.com/TsudaKageyu/minhook/tree/v1.3.3), the [Larp phone renderer](https://github.com/aaddrruuss/larp-phone-mod) and its ReVIctory base. The modified phone component is GPL-3.0-only. The build includes its modified sources and notices. Story credit logic draws on [Kerosene](https://github.com/ACDevkit/Kerosene/blob/main/src/wallet.cpp) under [MIT](Kerosene-LICENSE). Model keys use the [ped catalogue](https://github.com/DurtyFree/gta-vi-data-dumps/blob/main/peds.json). See [guide sources and caveats](docs/integration.md#guide-quality). No original game files, saves or runtime caches are distributed.
