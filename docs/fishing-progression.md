# Possible design · From first catch to trophy supplier

A player should always have a short profitable trip available. Exploring earns permanent advantages. Returning to a favourite spot should be worthwhile even after completing the collection. All prices and thresholds below are tuning proposals.

## First playtest · The sport tax

Leonida promotes catch-and-release fishing as a prestige sport. The city sells scarce harvest rights to fund conservation and collect revenue. A wealthy angler can afford a trophy. A working angler can make more money supplying a dealer who skips the paperwork.

Start with two temporary stops, tackle shop 1 and dealer 9. Try the same Great Barracuda trip twice, once per buyer. No permanent shop placement, NPCs or spawn changes needed. The [browser prototype](../design/first-trip/build.py) uses the private atlas and planning pins. Run the builder locally and open the resulting First-trip.html. Travel and landings are shortcuts. Restart or reload clears the session.

1. Give the player a basic pass and a free Stoplight Parrotfish lead so they can earn from zero. The phone sells each other species' exact area once. Show rough habitat, lure requirements and both bids before purchase. Exact coordinates belong behind the purchase in Club views. Never hide discoveries the player already has in the base game.
2. Allow tracking and hiding purchased areas without paying again. The glasses will use the same entitlement. Offer a compass bearing and distance for each area and all 13 shop candidates. A direct line can cross land. Keep actual boat routing for later.
3. For the trial, loan the large saltwater lure at a tackle shop. Explore an earned early unlock later if it can avoid changing story flags. Keep a small-lure order available.
4. Release for free. For protected species, spend one species-specific tag per confirmed legal keep. Allow prepaid tags or purchase at landing. Misses, releases, rejected keeps and duplicate events consume nothing. A licence bought later cannot legalise illicit stock. An explicit off-book keep still requires a genuine catch and available cooler space. No mission fish.
5. The legal shop pays the posted price. A dealer pays less gross but requires no tag. The prototype uses 75% tax and a dealer bid of 90% of gross for the comparison. A $340 barracuda nets $85 legally or $306 off book before the one-time $200 lead. These are deliberately steep trial values. Try a legal collection premium for varied deliveries so that a full legal order can beat repeated single-species smuggling. Keep common fish profitable.
6. Ask whether the player wants a second trip, whether the dealer detour justifies the extra money, and whether paying for the lead felt worthwhile. Tune those answers before expanding the system.

## Escalating variety and generous repeat income

Use distinct verified species caught for permanent ranks. Use different species within a single order for bonuses. Keep partial orders saved across trips, count each sold item once, and offer alternatives for unavailable gear. Example values use the simulated E04 fish prices.

| Collection | Order choice | Proposed payout on qualifying fish |
|---|---|---|
| 0–2 | Any legal fish | Base |
| 3–7 | Two different species from five | 1.5× |
| 8–14 | Three from seven | 2× |
| 15–24 | Four from eight, including one trophy target | 3× |
| 25–34 | Five from ten, including two trophy targets | 5× |
| 35 | Repeat any completed trophy order | 5× plus a permanent 2× floor on ordinary sales |

Use the higher multiplier only. Five distinct fish worth $2,000 combined would pay $10,000 at 5×. A second identical tuna is always saleable at the ordinary rate. No random reset of rank or compulsory daily streak. Pair each unlock with a better lead, a cooler option or easier reeling once validated. Keep the final collection reward optional until all 35 are demonstrably obtainable.

Test income per hour including travel, licence renewal and empty casts. Aim for an endgame trophy route paying at least four times the early hourly rate after expenses. Tune against real story purchases once safe game-money transactions exist. Simulated balances cannot establish that pace.

## Later experiments

Try rotating buyer premiums before depleting fish. After three premium deliveries from one area, offer an extra premium elsewhere. Keep the first area's ordinary sales open. If players enjoy travelling, test optional local stock and a visible recovery clock. Keep it Club-side until the game's population rules are understood. Never advertise empty water based on a Club counter. Consider better lures and independent illicit shops after the ordinary loop works.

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
