-- Player-facing species facts for the phone pages: rarity tier, silhouette and a short note.
-- Pure data. Tiers follow the LOOP2 tier study (rarity 45 %, catch difficulty 55 %): habitat cover
-- and spawn zones measured from the private spawn map, fight tier and weight range from decoded
-- game data, lure access and every weight in the formula estimated. They drive colours and the
-- catalogue only; prices still use the guide tier (career.lua).
local F = {}

F.TIER_NAMES = {"Common", "Uncommon", "Prized", "Trophy", "Legend"}

F.TIERS = {
    ["Atlantic Spanish Mackerel"]=1, ["Atlantic Thread Herring"]=1, ["Bluegill"]=1,
    ["Bluestriped Grunt"]=1, ["Littlehead Porgy"]=1, ["Redfin Pickerel"]=1, ["Rock Sea Bass"]=1,
    ["Stoplight Parrotfish"]=1, ["Yellowtail Snapper"]=1,
    ["Lake Chubsucker"]=2, ["Largemouth Bass"]=2, ["Redbreast Sunfish"]=2, ["Spotted Moray Eel"]=2,
    ["Tiger Grouper"]=2,
    ["American Eel"]=3, ["Atlantic Spadefish"]=3, ["Black Grouper"]=3, ["Channel Catfish"]=3,
    ["Common Snook"]=3, ["Greater Amberjack"]=3, ["Hogfish"]=3, ["Leonida Gar"]=3,
    ["Northern Red Snapper"]=3, ["Red Lionfish"]=3, ["Striped Bass"]=3,
    ["Atlantic Tarpon"]=4, ["Cobia"]=4, ["Great Barracuda"]=4, ["Green Moray Eel"]=4,
    ["Mahi-Mahi"]=4, ["Permit"]=4, ["Salt Fish"]=4,
    ["Black Drum"]=5, ["Candy Fish"]=5, ["Yellowfin Tuna"]=5,
}

-- Silhouette drawn by the phone: 0 classic, 1 long, 2 deep, 3 eel, 4 heavy.
F.SHAPES = {
    ["Bluegill"]=2, ["Largemouth Bass"]=4, ["Redbreast Sunfish"]=2, ["Redfin Pickerel"]=1,
    ["American Eel"]=3, ["Channel Catfish"]=4, ["Leonida Gar"]=1, ["Candy Fish"]=2,
    ["Atlantic Spanish Mackerel"]=1, ["Littlehead Porgy"]=2, ["Rock Sea Bass"]=4,
    ["Atlantic Spadefish"]=2, ["Black Grouper"]=4, ["Common Snook"]=1, ["Hogfish"]=2,
    ["Red Lionfish"]=2, ["Spotted Moray Eel"]=3, ["Tiger Grouper"]=4, ["Black Drum"]=4,
    ["Cobia"]=1, ["Great Barracuda"]=1, ["Green Moray Eel"]=3, ["Mahi-Mahi"]=1, ["Permit"]=2,
    ["Yellowfin Tuna"]=4,
}

-- Two short lines each, written for the club. Real-world behaviour, not game rules.
F.ABOUT = {
    ["Bluegill"]={"Small sunfish of calm, weedy fresh water.", "Bites readily: the classic first catch."},
    ["Lake Chubsucker"]={"Bottom feeder of clear, weedy lakes.", "Shy and easily spooked by noise."},
    ["Largemouth Bass"]={"Ambush hunter hiding under cover.", "Strikes hard, then jumps to throw the hook."},
    ["Redbreast Sunfish"]={"Orange-bellied sunfish of slow rivers.", "Feeds on insects near the bank."},
    ["Redfin Pickerel"]={"Slim, toothy pike of weedy creeks.", "Lunges at anything that flashes."},
    ["American Eel"]={"Snake-like fish that travels far.", "Hunts at night along muddy bottoms."},
    ["Channel Catfish"]={"Whiskered feeder of deep channels.", "Finds food by smell, day or night."},
    ["Leonida Gar"]={"Armoured, needle-nosed swamp hunter.", "Gulps air in warm, still water."},
    ["Salt Fish"]={"Odd local fish known from one lake.", "Few anglers have ever seen one."},
    ["Candy Fish"]={"Brightly coloured local legend.", "Bites only on a very special lure."},
    ["Atlantic Spanish Mackerel"]={"Fast, silver schooling fish.", "Chases bait in open coastal water."},
    ["Atlantic Thread Herring"]={"Small silver baitfish in big schools.", "Food for almost every predator."},
    ["Bluestriped Grunt"]={"Striped reef fish that grunts when caught.", "Common around piers and rocks."},
    ["Littlehead Porgy"]={"Deep-bodied fish of grassy flats.", "Picks at shellfish on the bottom."},
    ["Rock Sea Bass"]={"Stocky bass of rocky bottoms.", "Grabs the bait and dives for cover."},
    ["Stoplight Parrotfish"]={"Reef grazer with a beak-like mouth.", "Its colours change as it grows."},
    ["Yellowtail Snapper"]={"Yellow-striped snapper of reef edges.", "Quick, wary and good to eat."},
    ["Atlantic Spadefish"]={"Disc-shaped, striped fish of wrecks.", "Travels in tight, shiny schools."},
    ["Black Grouper"]={"Big reef predator with a huge mouth.", "Bolts for its hole when hooked."},
    ["Common Snook"]={"Sleek hunter of mangroves and inlets.", "Famous for acrobatic jumps."},
    ["Hogfish"]={"Pig-snouted wrasse that roots in sand.", "Prized by divers and cooks alike."},
    ["Northern Red Snapper"]={"Rosy snapper of deeper reefs.", "A classic of the fish market."},
    ["Red Lionfish"]={"Venomous, frilled invader of the reef.", "Every one removed helps the reef."},
    ["Spotted Moray Eel"]={"Spotted eel lurking in reef cracks.", "Bites hard and holds on."},
    ["Striped Bass"]={"Strong, striped fish of coast and river.", "Runs hard against the current."},
    ["Tiger Grouper"]={"Barred grouper of coral reefs.", "Ambushes prey from the shadows."},
    ["Atlantic Tarpon"]={"Giant silver fish with huge scales.", "Leaps high when hooked."},
    ["Black Drum"]={"Heavy, whiskered drum of the shallows.", "Croaks loudly and grows huge."},
    ["Cobia"]={"Long, dark loner that follows rays.", "Pulls like a freight train."},
    ["Great Barracuda"]={"Torpedo-shaped hunter with fangs.", "Blinding speed over short runs."},
    ["Greater Amberjack"]={"Powerful jack of deep wrecks.", "Anglers call it the reef donkey."},
    ["Green Moray Eel"]={"Large green eel of reef caves.", "Strong and hard to pull out."},
    ["Mahi-Mahi"]={"Gold-green speedster of open water.", "Gathers under floating weed lines."},
    ["Permit"]={"Wary, silver fish of the flats.", "Some anglers chase one for years."},
    ["Yellowfin Tuna"]={"Fast, deep-diving ocean tuna.", "Offshore only, with a long, deep fight."},
}

return F
