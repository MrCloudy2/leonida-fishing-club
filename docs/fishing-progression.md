# Fishing career · From sport fishing to dealer runs

A player should always have a short profitable trip available. Exploring earns permanent advantages. Returning to a favourite spot should be worthwhile even after completing the collection. All prices and thresholds below are tuning proposals.

## First playtest · The sport tax

Leonida promotes catch-and-release fishing as a prestige sport. The city sells scarce harvest rights to fund conservation and collect revenue. A wealthy angler can afford a trophy. A working angler can make more money supplying a dealer who skips the paperwork.

Start with two temporary stops, tackle shop 1 and dealer 9. The browser example uses Great Barracuda. For the first in-game comparison use an available small-lure species twice, once per buyer. No permanent shop placement, NPCs or spawn changes needed. The [browser prototype](../design/first-trip/build.py) uses the private atlas and planning pins. Run the builder locally and open the resulting First-trip.html. Travel and landings are shortcuts. Restart or reload clears the session.

1. Give the player a basic pass and a free Stoplight Parrotfish lead so they can earn from zero. The phone sells each other species' exact area once. Show rough habitat, lure requirements and both bids before purchase. Exact coordinates belong behind the purchase in Club views. Never hide discoveries the player already has in the base game.
2. Allow tracking and hiding purchased areas without paying again. The glasses will use the same entitlement. Offer a compass bearing and distance for each area and all 13 shop candidates. A direct line can cross land. Keep actual boat routing for later.
3. The browser trial lends the large saltwater lure. The first live trip must work without it. Explore an earned early unlock later if it can avoid changing story flags. Keep a small-lure order available.
4. Release for free. For tag-regulated species, spend one species-specific tag per confirmed legal keep. Allow prepaid tags or purchase at landing. Misses, releases, rejected keeps and duplicate events consume nothing. A licence bought later cannot legalise illicit stock. An explicit off-book keep still requires a genuine catch and available cooler space. No mission fish.
5. The legal shop pays the posted price. A dealer pays less gross but requires no tag. The prototype uses 75% tax and a dealer bid of 90% of gross for the comparison. A $340 barracuda nets $85 legally or $306 off book before the one-time $200 lead. These are deliberately steep trial values. Legal contracts teach the loop and help finance the first upgrades. By midgame, a player seeking money should move to a dealer.
6. Ask whether the player wants a second trip, whether the dealer detour justifies the extra money, and whether paying for the lead felt worthwhile. Tune those answers before expanding the system.

## Two repeatable order tracks

Fishing is always available without an order. Keep **one legal offer and one dealer offer** side by side. The player can work both at once, decline either, or ignore them indefinitely. No daily quota. Prices, species assignments and timings below are initial playtest values.

| Stage | Legal desk | Dealer | Repeat sales without orders |
|---|---|---|---|
| Starter | Local pairs on free lures, basic pass included | Simple two-species bundles | Common fish fund leads and supplies |
| Regular | Modest fixed premiums, costly species tags | Higher bids for three-species bundles | Farming one favourite regulated fish beats routine legal work |
| Specialist | Sport fishing and optional collection goals | Four or five specific species with a trophy component | Targeted rare catches pay well every delivery |
| Endgame | No legal buyer for prohibited catches | Repeatable premium lists, including restricted species | Individual dealer-only catches remain lucrative |

- **Example legal order.** Two Stoplight Parrotfish and one Atlantic Spanish Mackerel. Pay normal proceeds on delivery and a small fixed completion reward. Start a five-minute cooldown for this desk alone.
- **Example dealer order.** Two off-book Spanish Mackerel and one off-book Bluestriped Grunt. Pay each dealer bid at handoff and a 30% bonus on the required fish at completion. Try a three-minute initial cooldown. Later orders can ask for Great Barracuda and Yellowfin Tuna once their gear and availability are confirmed.
- **Advance by variety.** Try ranks at 0, 3, 8 and 15 distinct landed species. Release counts for discovery. A player can unlock better bids without finishing a quest. Increase rarity and the number of named species with rank. Halve cooldowns at Regular and remove them at Specialist. Use active play time and preserve remaining time on reload. When ready, replace the offer forever, avoiding an immediate repeat where possible.
- **Skip once.** The first skip of an order shows an alternative immediately without paying or waiting. A second skip or an abandon counts as refusing the order, and that track waits (5 minutes club, 3 minutes dealer, active play, every rank) before the next offer, which again has one free skip (owner, LOOP2 playtest). Never claw back cash for prior sales. Confirm before abandoning partial bonus progress. A skip cannot reset a completed order's cooldown. If there is no other feasible recipe, allow ordinary sales and show what would unlock the next choice.
- **Deliver deliberately.** A marked order delivery advances only that buyer's list. Remaining fish can be sold normally. Show partial counts before confirmation. Pay one completion bonus per order ID and cap it at the requested quantities. Keep progress between sessions. No timers on accepted orders.
- **Protect the farming route.** Keep a permanent per-fish dealer bid independent of missions, cooldowns and repeats. Target late solo farming at least four times early legal income per hour after expenses. Measure against the best repeatable legal bundle. A good dealer bundle should add roughly 25–50% over comparable solo fishing after travel. Adjust bids before adding new chores.

### LOOP2 trial values (19 December 2026)

The disposable trial implements both tracks with the values in [the trip README](../capabilities/trip/README.md#loop2-career). Passes are permanent: Coastal $4,000 and Offshore $10,000. Species tags cost 35 % of the certified list. Only the three endangered species are never legal; they are the first dealer jobs, and poaching any other fish is allowed only while the player has no licence or tag for it, at a fence price of 80 % of list. Better orders unlock with completed orders, and after the first two club orders each dealer job needs one more club order. Purchases are paid from unsettled sale proceeds after the player confirms them. [balance.py](../capabilities/trip/balance.py) compares the before and after economies: endangered poaching runs from 2.8× early legal income per hour at Starter to 5.6× at Pro for Yellowtail, and far more for the offshore Moray Eel.

## What the city regulates

Ordinary fish need the basic permission. A regulated species requires its own expensive harvest tag per legal keep. A future multi-use book could cover several fish of the same species. Consume a use only on confirmed retention. An explicit off-book keep skips the levy and permanently restricts that fish to a dealer.

For the fictional endangered list, the city refuses all harvest permits. Offer release or an explicit illicit keep, never a legal sale. The Club designates these species for gameplay. This is separate from real conservation status and from the game's underlying population rules. No purchase makes earlier catches legal. Never require prohibited fish for the starter path.

## Later experiments

Try optional rotating bonuses for other areas while preserving the standing dealer bid. Keep the first area's ordinary sales open. If players enjoy travelling, test optional local stock and a visible recovery clock. Keep it Club-side until the game's population rules are understood. Never advertise empty water based on a Club counter. Consider better lures and independent illicit shops after the ordinary loop works.

## Planning future species and shops

A future Club hotspot could pair a new species with a search area, preferred lure and a buyer. Draw it on a separate proposed layer, serve a clue through the app and record sightings before promising any catch. Keep proposed areas separate from the 35 game discovery shapes. A map circle alone cannot introduce a new fish or change the spawn pool. No custom areas, population changes or game integration are part of this planning pass.

Place rough shop candidates near reachable docks, roads or buildings. For each, record legal or black market, fish drop-off and equipment sales independently, with notes on boat access and nearby businesses. Review travel from trophy waters and early fishing spots before choosing sites. The planner exports approximate horizontal coordinates only. Check entrance height, facing, access and nearby prompts in person before enabling any site. A proposed pin never grants a licence or creates a shop.

### First site plan · 18 December 2026

The owner proposed six tackle shops and seven black markets, all with fish drop-off and equipment sales. Treat each pin as a search area. For **every** site, prioritise a short walk from a place where players can actually land a fishing boat and get back aboard. Prefer a dock or accessible bank over a shorter straight-line distance across a fence, cliff or private compound. Check the boat approach, disembarkation, walking route both ways and shop entrance before settling on coordinates. Move the counter locally if needed. No fixed distance cutoff.

### Scouting the interaction points

During a future site survey, use a disposable debug save. The test operator teleports the player to safe ground near each suggested site, one at a time. The owner explores on foot, checks access from a boat and stands where the interaction should trigger. Only after the owner confirms the point should we capture position, height, facing and approach direction. Walk away and return to check the prompt from both sides of walls. Keep teleport controls out of normal play.

### Fishing glasses

Sell reusable fishing glasses at tackle shops. Track a species on the phone and put the glasses on to see a translucent hologram over its fishing area in the game world. Draw a bright rim at water level and a faint patterned fill so the player can see where to cast without obscuring fish. When approaching by boat, show direction and distance to the nearest edge. Fade the display during a fight and let the player toggle it off. Show only the selected area. The glasses reveal promising water without guaranteeing a catch.

### Dealer meetings

Later, give black-market dealers a physical presence at the selected waterfront meeting points. A phone lead can arrange the meeting. Talk to the dealer in person to negotiate a specific order and return for the handoff. Show the guaranteed payout, quantity, acceptable substitutes and any bonus before acceptance. Price the whole trip, including travel and time spent finding uncommon fish. Compare earnings per hour with an ordinary legal run and increase the premium if the detour is rarely worth taking.

### Boat progression

Keep local orders viable with a starter boat. Let fishing profits buy access to a faster hull for longer runs. Test a shallow-draft option for inland routes and a fast offshore option with more storage. Offer a nearby pickup on return trips. Benchmark time from accepting an order to the first cast and back to payment. Avoid cancelling out a speed upgrade by making every subsequent trip longer.

[Brian’s Boatworks & Marina 1.0.4](https://github.com/sjackp/brians-boatworks-marina/tree/b16cc790a32df8d1f84c9167d39218614be05ac0) documents registration at the lift, storage, customization, selling and phone delivery. Its published workflow starts with a boat the player brings. A catalogue purchase and performance tuning remain unverified. Consider optional coexistence before building fleet management. Check controller support, loader compatibility, ownership and wallet behaviour on a disposable profile. Avoid duplicate charges or registering a vessel twice. Research reference only, no code or assets imported.
