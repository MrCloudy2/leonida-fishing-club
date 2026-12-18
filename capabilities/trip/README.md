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

## Controller

1. Hold LB, point at the lower-right Equipment slot and cycle RT to Fishing Rod (3 of 3 on this checkpoint). Check the home pier if absent. The Squalo moors automatically near Isla. It supplies no rod.
2. Phone → Fishing Club → Navigate. Use left/right for tabs, up/down and two A presses for an action. Track a buyer, pier, boat or Parrotfish. The phone bearing is clockwise from north. Buyers and piers use native objective dots. Catalogue → A opens a species. A again marks its area, or clears it when marked. All 35 locations are free in this trial. Hide removes the objective. No route is set.
   Sonar → Show fish pings marks up to three recently observed in-water fish within 80 m on the minimap. The tracker samples at most 16 candidates. An empty screen means no recent sightings. Trophy areas are leads, not species boundaries. The owner also catches Parrotfish at home.
3. Fish normally with small saltwater. B releases normally. With the trial DLL, release held buttons and press A on the native Store prompt for a legal practice keep, or X for off-book. A locked Store shows a reason at landing. After a successful save, the trial attempts to close the hold animation. If necessary use B. Without the prompt, release in game and choose in Overview within 90 seconds of landing. Each new landing supersedes the last offer. All guide fish qualify for this temporary comparison.
4. Walk up on foot and open with D-pad Right. A marks a fish, Sell previews the net, B cancels and a separate A confirms. Mark all selects the eligible catch at this buyer. Clubhouse starts at $85 legal and dealer at $306 off-book. Add $1 per whole pound. Check Stock for receipts and return to Catalogue.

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
- [ViceHook 253970c](https://github.com/0x000NULL/vicehook/tree/253970c86cd931351a26370b34de96e5970820dd) (MIT) provides script-thread spawning, buffers and markers. Stay on V02. [0.14.2](https://github.com/0x000NULL/vicehook/releases/tag/v0.14.2) reduces mission polling stalls and adds experimental in-frame drawing. Its native ABI list and Lua signatures match V02 byte for byte. Test a rebuilt fork separately.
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
