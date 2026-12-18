# LOOP1 · Disposable practice trip

Run `capabilities/trip/test.sh` for the packaged replay or `./test.sh --phone` for the full suite.
The normal Club has no trip bootstrap. Build privately from the repository root with
`CLUB_RELEASE=... python capabilities/trip/build.py NEW_DIR ATLAS_JSON POINTS_JSON`.
For landing controls and sonar, first build a separate trial DLL using
`CLUB_TRIP=1 CLUB_BUILD=$PWD/.build/trip CLUB_ENV=... ./build.sh` and set
`CLUB_TRIP_DLL=$PWD/.build/trip/out/ViceHook.dll` on the packaging command.
Build the phone with `CLUB_BUILD=$PWD/.build/trip CLUB_ENV=... CLUB_PHONE_SRC=... phone/build.sh` and package with `CLUB_TRIP_PHONE=$PWD/.build/trip/phone/club_phone.dll` for catalogue actions.
Use the V02 release and a local atlas. Supply four private [x,y,z] triples named
`home` (Key Lento pier), `dock` (clear water beside Isla), `shop` (site 1)
and `dealer9` (dry ground near 9). The generated scripts contain coordinates.
Use only a guarded, independent V02 sibling, one trial per profile. Verify the
manifest before first use. Relaunch the same sibling without restaging to retain progress.

## Controller (LOOP2)

1. Hold LB, point at the lower-right Equipment slot and cycle RT to Fishing Rod (3 of 3 on this checkpoint).
2. Phone → Fishing Club. Left/right switch tabs, up/down pick a button, two A presses run it, B backs out.
   - **Overview**: cash on you and unpaid cash, cooler space, rank, the next objective with missing fish, buyer
     and payout, then the last catch. Track the Clubhouse, Dealer 9 or the home pier, mark the next fish's area,
     hide the marker, pay unpaid cash into the wallet.
   - **Orders**: one legal and one dealer order side by side, each with its buyer, bonus, delivered count and
     the fish still to catch. Accept, skip (free, new offer at once), mark the next fish's area or abandon (the
     second press confirms; partial bonus progress is lost, cash from earlier sales is never taken back).
   - **Cooler**: every fish with its class, price at its buyer and whether an order wants it, then recent sales
     and order bonuses.
   - **Licence**: permit, harvest tags, the dealer-only list and what sales are being saved for.
   - **Catalogue**: all 35 areas, free. A opens a species with its lure, keep rule, hotspot, distance and both
     prices. A again marks the native purple circle, or clears it.
3. Fish normally. On the native catch screen A Stores a legal keep, X keeps off-book for the dealer, B releases.
   A refused class shows its reason at landing ("Needs a Hogfish tag", "No legal tag exists", "Dealer buys it at
   Regular rank") and the other button still works. The Overview offers the same choice for 90 seconds.
4. Walk up to a buyer and open with D-pad Right. The Clubhouse buys legal fish, Dealer 9 off-book fish. Mark,
   Sell, wait for the confirm delay, A confirms. The confirm card lists the fish that count toward an order, the
   completion bonus, any saved purchase it pays and what goes into the wallet. Payment follows automatically.

**Fishing Debug** is a separate ViceMenu page. It starts with one toggle, *Enable debug tools*, and only then shows
the quick boat (Dinghy or Speeder 700 GT ahead), the Squalo loaner and recall at Isla, the large-lure grant attempt
(the game still drops it), sonar pings, the area marker style and an Isla or Squalo marker. Nothing spawns on its
own and the phone has no test controls.

## LOOP2 career

[career.lua](career.lua) holds the rules; [balance.py](balance.py) mirrors the prices and `--check` compares
all 140 species-by-rank prices with the Lua. Every change is one ledger revision: a sale, its order deliveries, at
most one bonus per completed order and any saved purchase it funds commit together (see `ledger.lua`, trip
branch). A replayed quote returns the original receipt and pays nothing.

- **Ranks by variety**: Starter, Regular, Specialist and Pro at 0, 3, 8 and 15 distinct species landed
  (releases count). Dealer bids are 125, 160, 200 and 250 % of the legal list. The dealer buys tier-1 species at
  Starter, tier 2 from Regular and tier 3 from Specialist. The first time a rank is reached it is logged.
- **Legal**: the basic pass keeps tier-1 fish. The Coastal permit ($2,500) and the Offshore permit ($6,000)
  unlock tier 2 and 3 legal keeps. Legal lists are guide × 6, 8 and 10 by tier, +$2 per whole pound and +25 %
  of list above the five challenge weights.
- **Club fiction lists**: protected Hogfish, Northern Red Snapper, Black Grouper, Common Snook, Permit and Cobia
  need one species tag per legal keep (55 % of the certified list, which is 150 % of normal). A tag is spent only by
  a successful legal keep. Yellowtail Snapper, Spotted Moray Eel and Atlantic Tarpon have no legal tag: release or
  off-book only, and the dealer pays 30 % more for them. None of this reflects real conservation status.
- **Orders**: named bundles per track, stage 1 recipes only from species landed live in LOOP1, filtered by owned
  lure classes (small and medium saltwater always, others only when the inventory shows the lure), permit and
  rank. A legal completion pays $40, 80, 130 or 200 per requested fish by rank; a dealer completion pays 40, 50, 60
  or 75 % of the bundle's dealer bids, both +25 % per extra species. Cooldowns after a completion are 5 and
  3 minutes of active play at Starter, halved at Regular and none from Specialist. Skips are free and never
  reset a cooldown. Active time advances only on free-roam frames, at most a second per frame, and is saved
  with the Club about once a minute.
- **Money**: story cash only. Without a verified debit, permits and tags are bought from unsettled sale
  proceeds. *Buy* debits unpaid cash at once. *Save for* reserves the item: the next sales pay it in full, never
  partly and never into debt, before the rest goes to the wallet; *Stop saving* releases the money. Payouts
  are capped at the $20,000 pocket limit and the remainder stays unpaid until there is room.

Six-fish trips with the private atlas, Bombora speed and LOOP1 bite timings (`balance.py ATLAS CONFIG`):

| Trip | Before (LOOP1) | After (LOOP2) |
|---|---|---|
| Starter legal Parrotfish | $500, $2.3k/h | $501, $2.3k/h, no fees |
| Starter legal with two orders | – | $800, $3.7k/h (+60 %), Coastal saved in ~3 trips |
| Dealer Parrotfish | $624, $2.3k/h | $608 at Starter |
| Regular dealer Hogfish, no order | – | $2,519, $8.2k/h (3.6× early legal) |
| Regular dealer Hogfish with order | – | $3,285, $10.7k/h (+30 %) |
| Pro dealer Hogfish, no order | – | $3,906, $12.8k/h (5.6× early legal) |
| Legal Hogfish with $200 tags | – | $1,171, $3.0k/h |

These are planning figures from assumed bite, loss and weight rates.

## Boundaries

The existing Club journal, cooler, location registry, counter and ledger are shared.
A practice keep uses the session and sequence as its source and persists its class
in the existing legal bit. The shop rechecks eligibility when pricing. A lead
debit and its entitlement share one anchored ledger write. Starting funds are zero,
contracts are suspended and previously purchased leads remain credited towards gross sales, so gross sale income equals
balance plus that debit. No physical retention, story wallet request, gear grant or
verified character identity. Story flow is a heuristic. The loaner belongs to the
disposable world and is discarded with it. Never reload mods during the trial.
Confirmed transactions live in the Club file independently of game autosaves.
Reloading an earlier story save does not roll back this practice ledger.
There is no verified early large-lure unlock. No credit is taken for gear.

## Evidence and reuse

- V02, 0.13.0, Xbox 1.0.2.1, VODKA 0.7.5. At a58c7bc the home Bombora reached the Isla entrance in about two minutes. Phone navigation and empty counter opened. The water probe passed and the Squalo could be driven but had no rod. At 9d351bd the disposable save resumed at Isla. The operator invoked the published Borrow action through the local phone inbox. The Bombora spawned 13 m away. The owner boarded and confirmed empty holders.
- [ViceHook 253970c](https://github.com/0x000NULL/vicehook/tree/253970c86cd931351a26370b34de96e5970820dd) (MIT) provided script-thread spawning, buffers and markers through LOOP2. LOOP2 moves the Club to [0.18.0 a822b7b](https://github.com/0x000NULL/vicehook/tree/a822b7bcb3da07ce0d763bbbf238eafcd8dd625a). Its Lua API only adds calls. The trial lure grant now uses upstream `giveItem` (count fixed in 0.17) instead of a local patch.
- [Boatworks](https://github.com/sjackp/brians-boatworks-marina/tree/b16cc790a32df8d1f84c9167d39218614be05ac0) (all rights reserved) is a marina purchase system. Avoid its lift and reuse no code. GitHub fishing results included EasyFishing and FiveM icons, neither supplies a usable rod. The mod listing returned no content. [Missing rod reports](https://gta6walkthrough.org/guides/fishing-rod-locations/) suggest the wheel, locker and trunk. The owner found Fishing Rod in Equipment 3 of 3 aboard the Bombora. No purchase was required.

- At 9d351bd the owner used Equipment 3 of 3 aboard the Bombora. From departure to the free lead took 66 seconds, then 77 seconds to the first Littlehead Porgy. It added no stock. Two of four Stoplight Parrotfish went into practice stock through the phone, one of each class. At 889666e the next launch returned to the home balcony instead of the boat. The Club loaded both original sources, all five journal entries and zero credit. The HUD and sonar toggle rendered.
- The first 889666e launch ended during the walk down to the pier with the [previously seen title assertion](../locations/README.md) at `+0x8f67e7`. Cause unknown. Original files passed the guard. On unchanged relaunch the player resumed on the steps with both keeps. At the home pier, sonar showed a Permit and two Stoplight Parrotfish 18–20 m away. A real Stoplight Parrotfish landed about a minute after reaching the pier. The panel appeared and timed out without changing the cooler.
- Offline replay exercises a release, stale and accepted Store requests, both sale classes, refusal, cancellation, lead debit, restart with $316 left and one fish, mission, expiry and capacity. The native harness checks acknowledgement gating. These tests alone cannot establish that the hold animation ends correctly in game.

The local E01 prototype (4cc01dd, keep.inc) supplies the Store action, label and modifiers. The trial replaces its unchecked phone ticket with a session and landing check and requires a saved acknowledgement before closing. The native prompt does not establish physical inventory. The initial HUD and sonar panel at 889666e were removed after owner feedback.


## Open catalogue

The owner requested all leads free for the playtest. The earlier paid lead remains in the legacy replay. The 35 [local areas](../../research/hotspots/README.md) are fishing suggestions. Their radii are inferred. The game magazine recommends specific waters for unusually large fish and makes no guarantee. The Club adds $25 strictly above the five locally verified challenge weights (Parrotfish, Permit, Cobia, Atlantic Spadefish and Channel Catfish). This is a trial price rule. Location never grants a bonus. Compare repeated same-lure casts inside and outside at matched times and weather before claiming a weight effect.

[ViceHook 253970c](https://github.com/0x000NULL/vicehook/tree/253970c) exposes the radius signature with inferred confidence. [Kerosene fa6cc9a](https://github.com/ACDevkit/Kerosene/tree/fa6cc9a/tools/re/blips) (MIT) was used locally to inspect blip styles and select a purple colour modifier. No assets or reader code included. The native radius uses its own removal buffer. A point is the fallback if creation returns zero. Confirm colour, bounds and replacement visually.

Live map evidence at f3188f4 (VODKA 0.7.5, disposable V02 sibling with matching trial DLLs). The earlier radius-only style returned a handle and accepted a purple modifier but drew no visible pause-map area. With the centre style, the operator activated three published Catalogue actions through the phone inbox and checked the native pause map at the same zoom after each. Stoplight Parrotfish (250 m), Atlantic Spanish Mackerel (175 m) and Hogfish (225 m) each showed one filled purple circle with a centre dot. The previous circle disappeared each time. This verifies presentation and replacement, not population boundaries. The full local atlas rendered 35 entries and all 35 were selectable in replay. The packaged six-fish replay sold six 1 lb 8 oz fish for $516 and reloaded the empty cooler and balance. The SDK test exercises opening a page, switching species and marking only the selected entry.

Owner play at f3188f4 confirmed Store and catalogue switching. The filtered log recorded one 5 lb 7 oz Northern Red Snapper, a legal cooler entry and a clean end to the hold. A reported loss added no stock. The first landing was 7 minutes after load including menu checks and boat setup. The owner closed before selling. Three fish were archived. The [next disposable test](../../tasks/LOOP1-wallet-lure.md) separates wallet, map and gear evidence.

Offline Store review after ed2793c. The old three-field acknowledgement could close a different catch screen. Rebuild the trial DLL and Lua together. A request now includes the screen generation and both player handle cells. Lua echoes the exact request after the ledger commit. Closing or replacing a screen retires its landing, even between ticks. A locked prompt cannot submit A or X. Missing, cancelled or late acknowledgements leave the vanilla release alone. A saved practice entry can remain if the screen closes before the reply. The earlier live observations predate this change.

## Cash trips (84e55e9)

At the owner's request the open catalogue pays story cash and has no lasting Club credit. After every committed sale, main.lua issues one wallet claim for the whole unpaid balance through the existing bridge ([wallet.inc](../../wallet.inc), the game's own credit transaction adapted from Kerosene). The ledger settles it as paid or blocked, or locks it for review. A claim never repeats. The legacy paid-lead build keeps Club credit. The counter shows the balance as *Unpaid cash* while the claim is open. The phone shows the wallet read through the inventory natives and offers a manual *Pay into wallet* retry.

Prices: guide price x 6, +$2 per whole pound, +25% of the list price above the five challenge weights, and +25% for off-book fish at the dealer. [balance.py](balance.py) models six-fish trips from the clubhouse with the local atlas: about $400 for local small-lure trips and $2,000–2,800 for large-lure offshore species. That's about $0.5–5k an hour on the Bombora and up to $7.5k for the seasonal Candy Fish. Pocket cash caps at $20,000, so a payout that would exceed it is refused before the claim. These are planning figures: bite times, loss rates and weights are assumptions until real trips are timed.

The phone also spawns a fast boat (Dinghy or Speeder 700 GT) in water ahead of the player, moving an existing empty one instead of duplicating it. It also requests the large saltwater lure, catalogue item `0x145128D1`, through ViceHook's give-item task. It logs the inventory count of all six lures before and two seconds after. The fishing script's lure wheel and the game's unlock list use that hash, and so does award `0xE4F1B0A5`, which grants one. The first trial granted `0x4F815757` (joaat of `item_lure_l_salt_water`) instead. In `catalog_sp` that is only a category tag on another item, which is why the count stayed 0. With the right hash the game still accepts the give and drops it. The lure is already unlocked in the game's unlock table, but the shop padlock is a story-progress check ([research/fish](../../research/fish/README.md)). So the lure stays locked until Cal's challenges unlock it. The grant is free. There's still no verified cash debit, so the trial claims no purchase. Live results for both are in [the handoff](../../tasks/LOOP1-handoff.md).
