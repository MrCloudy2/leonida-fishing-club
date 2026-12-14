# Leonida Fishing Club — integration plan

## Joining

The intended introduction is the first time the player reads *Off the Hook* and reveals fishing locations. Wait until the magazine closes, then show “Fishing Club added to your phone” once and highlight Overview. The current build keeps the icon visible and shows a first-catch welcome for new Club profiles. Existing saves can use the app immediately.

The magazine and fishing spots are described in [Leonida Toolkit](https://leonidatoolkit.com/guides/fishing/). The local ViceHook 0.9 native list exposes bait operations but no named magazine-read event. Compare a save immediately before and after the magazine with an unrelated magazine as a control. Check hotspot discovery separately, since fishing can reveal spots too. Only gate the icon after verifying the read flag persists across reloads. Preserve access for saves past that story point.

## Keeping fish and selling

The test cooler is a separate Club ledger with six slots, expandable to nine and twelve. This makes capacity matter, avoids touching mission inventory and keeps each fish's legality fixed at the keep decision. The current simulated choice is offered after a landing for 90 real seconds or until another catch. The base game still releases the fish. The [local E01 prototype](state.md) can close the screen. Confirm stow, transaction safety and mission exclusions before integration. Do not retain mission-required fish or award credit twice on release. Add an identifier and save-slot association before persistent trading.

First test a public buyer and cooler upgrades at a fishing supplier. Later, a dealer could text after the player encounters an expensive Offshore requirement. Declining must leave the legal route intact. Only accepting the introduction would unlock illegal keeps and an isolated dock buyer. Only legal entries should be accepted by public buyers. The illicit price preview uses 60% of the legal price rounded down. Never convert an illegal catch to legal after buying a licence. Validate proximity, inventory, price and capacity before sale. Save the fish IDs and payout request together, remove the fish only after the amount is confirmed. Quarantine ambiguous receipts. A delivery quest can use the same flow with a destination and deadline.

For poaching, require a nearby civilian facing the player with an unobstructed view at the keep decision. Start with one 5% report roll per witnessed illegal landing, never per frame or per NPC. Test in log-only mode on a deserted shoreline, at a busy dock, behind cover and in missions. Candidate ViceHook calls include PED::IS_PED_FACING_PED and ENTITY::HAS_ENTITY_CLEAR_LOS_TO_ENTITY. LAW::ARE_WITNESSES_ACTIVE alone does not establish who saw a fish. Check the game’s own report and response flow before turning on police consequences. Do not change wanted level during a mission or pre-existing pursuit.

## More species

The [ped catalogue](https://github.com/DurtyFree/gta-vi-data-dumps/blob/main/peds.json) contains 18 aquatic entries beyond the 35 Club keys. Some are clearly outside angling. Atlantic bluefin tuna, Atlantic sailfish and Atlantic goliath grouper are candidates only. A model and display label do not establish lure selection, fighting behaviour, weight generation or landing animation.

Start with Atlantic bluefin tuna and compare its game data against Yellowfin Tuna. Use [vicerpf](https://github.com/0x000NULL/vicerpf) to inspect a local copy of the metadata for fishing pools, selection by region and lure, weight bounds, hand attachments and record keys. Try a separate test catalogue only after seeing the candidate selected and landed. Verify free roam, release, loss, save and reload. Keep unproven entries out of the discovery count and quests. A completely new model would also need custom art, rigging, placement and a new record identity.

## Guide quality

The 35 local rows combine [Leonidapedia's size and lure table](https://www.leonidapedia.wiki/guides/fishing), [Leonida Toolkit](https://leonidatoolkit.com/guides/fishing/) and [Palm Underworld's fishing guide](https://www.gtavl.com/news/gta-6-fishing/). Locations are suggestions. For Atlantic Thread Herring and Greater Amberjack the sources conflict on small versus large, indicated by an asterisk. Candy Fish uses the special Candy Cane suggestion. Confirm by recording actual lure selections across multiple casts. Licence tiers, seven-day terms, prices and payouts are Club design choices.
