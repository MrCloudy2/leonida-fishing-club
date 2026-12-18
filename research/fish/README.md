# Fish difficulty and species data

How the game decides how hard a fish fights, and every place a fish is defined. Decoded statically from the base script library and game data (build 1794606036) and checked against live fight logs.

## Difficulty in one line

Each species has a **tier** (1–4) and a **weight range** in kg. The fight uses the tier for the ranges and the fish's position in its weight range, `t = clamp((weight − min) / (max − min), 0, 1)`, to interpolate inside them. A heavier fish of the same species fights harder. Nothing else feeds the fight.

| Fight value | Tier 1 | Tier 2 | Tier 3 | Tier 4 (sharks) | Per burst | Where |
|---|---|---|---|---|---|---|
| Pull, rod +0x94 | 0.1–0.2 | 0.2–0.3 | 0.3–0.4 | 0.9–1.0 | × 0.9, × 0.5 in the calm | shared.zscript 0x4550CE, shared.story000 0x7E748 |
| Struggle length | 4–6 s | 5–7 s | 6–8 s | 15–20 s | × 0.95 | shared.story000 0x18960 |
| Rest between struggles | 8→6 s | 7→5 s | 6→4 s | 5→3 s | ÷ 0.98 | shared.story000 0x18AAB |
| Hook window (bite phase) | 1700 ms | 1500 ms | 1300 ms | 1100 ms | × 1.5 with a player modifier | shared.story000 0x89F88 |
| Rod +0x9C | 0.25 | 0.5 | 0.75 | 1.0 | | shared.story000 0x89F88 |

Pull and struggle grow with t. Rest shrinks with t, so heavy fish rest less. The line snaps when tension reaches 1.0. Tension comes from reeling against the pull (see [fight-trials.md](../fight-trials.md)).

**Checked live.** The formula reproduces the first-burst pull of all 16 landed fish in the LOOP1 logs to within 0.003, from species and landed weight alone. The examples include Parrotfish 0.45 kg (0.107 predicted, 0.108 seen) and Spadefish 2.41 kg (0.244 predicted, 0.245 seen). The first struggle and the rests match to within about 200 ms at the 50–100 ms log rate.

## Where a species is defined

### The script database

Difficulty, weight and the rest of the gameplay identity of a fish live in the base script library `shared.zscript`. It is a set of 40-case switch functions on a species index, one per attribute. [fishdb.py](fishdb.py) extracts them from your own copy.

| Attribute | Switch | Notes |
|---|---|---|
| model | 0x452C8A | 64-bit model key |
| tier | 0x452E83 | 1–4 |
| weight min / max (kg) | 0x452F3C / 0x453099 | also feed the weight roll |
| hotspot | 0x453499 | shape key in `map_locations_discoveryactivities_fishinghotspots` (35 cylinders, about 300 m) |
| AI species | 0x453C61 | key in `data/metadata/ai/animals/species.zmt` |
| name label | 0x452253, 0x454706 | `global.zldbmt` |
| water | 0x45426F | 2 salt, 0 fresh |
| flag | 0x453869 | set for Amberjack, Barracuda, Largemouth Bass, Candy Fish, Lionfish, Mahi-Mahi, Pickerel, Salt Fish, Tarpon, Yellowfin and the sharks. Meaning unverified |

The index has exactly 40 entries: the 35 Club fish and five sharks. Atlantic Goliath Grouper, Atlantic Bluefin Tuna and Atlantic Sailfish have models and spawn zones but **no entry**, so the fishing script cannot fight them.

| Species | Tier | Weight kg | Water | Flag |
|---|---|---|---|---|
| Atlantic Thread Herring | 1 | 0.2–0.8 | salt |  |
| Redbreast Sunfish | 1 | 0.2–0.8 | fresh |  |
| Redfin Pickerel | 1 | 0.2–0.6 | fresh | yes |
| Bluegill | 1 | 0.25–1 | fresh |  |
| Bluestriped Grunt | 1 | 0.25–1 | salt |  |
| Lake Chubsucker | 1 | 0.25–1 | fresh |  |
| Littlehead Porgy | 1 | 0.25–1 | salt |  |
| Rock Sea Bass | 1 | 0.25–1 | salt |  |
| Atlantic Spanish Mackerel | 1 | 0.4–1.2 | salt |  |
| Largemouth Bass | 1 | 0.4–1.2 | fresh | yes |
| Stoplight Parrotfish | 1 | 0.4–1.2 | salt |  |
| Yellowtail Snapper | 1 | 0.4–1.2 | salt |  |
| American Eel | 2 | 1.5–2.75 | fresh |  |
| Atlantic Spadefish | 2 | 1.75–3.25 | salt |  |
| Black Grouper | 2 | 1.75–3.25 | salt |  |
| Channel Catfish | 2 | 1.75–3.25 | fresh |  |
| Common Snook | 2 | 1.75–3.25 | salt |  |
| Leonida Gar | 2 | 1.75–3.25 | fresh |  |
| Northern Red Snapper | 2 | 1.75–3.25 | salt |  |
| Red Lionfish | 2 | 1.75–3.25 | salt | yes |
| Spotted Moray Eel | 2 | 1.75–3.25 | salt |  |
| Tiger Grouper | 2 | 1.75–3.25 | salt |  |
| Hogfish | 2 | 2.25–4 | salt |  |
| Salt Fish | 2 | 2.25–4 | fresh | yes |
| Striped Bass | 2 | 2.25–4 | salt |  |
| Great Barracuda | 3 | 5–8 | salt | yes |
| Atlantic Tarpon | 3 | 6–10 | salt | yes |
| Black Drum | 3 | 6–10 | salt |  |
| Candy Fish | 3 | 6–10 | fresh | yes |
| Cobia | 3 | 6–10 | salt |  |
| Greater Amberjack | 3 | 6–10 | salt | yes |
| Green Moray Eel | 3 | 6–10 | salt |  |
| Mahi-Mahi | 3 | 6–10 | salt | yes |
| Permit | 3 | 6–10 | salt |  |
| Yellowfin Tuna | 3 | 6–10 | salt | yes |
| Blacktip Shark | 4 | 100–125 | fresh | yes |
| Nurse Shark | 4 | 200–300 | fresh | yes |
| Bull Shark | 4 | 300–500 | fresh | yes |
| Tiger Shark | 4 | 300–500 | fresh | yes |
| Great Hammerhead | 4 | 600–800 | fresh | yes |

### The weight roll

Shared function 0x723073 rolls the weight of a hooked fish:

1. It looks up the species hotspot and tests whether the player stands in it (`VI_IS_POINT_IN_AREA`).
2. It asks two helpers (0x4531DD, 0x453342) for the lower and upper bound. Both start from the species range. They change it when the player is in the hotspot and at dawn (05:00–09:00) or dusk (17:00–21:00) on the game clock. One branch returns the maximum × 0.97, a near-trophy floor.
3. It rolls between the bounds.

Decoded bounds, as a share of the species range (min = 0 %, max = 100 %). `range / 4` is pushed as float 4.0. The dawn/dusk split uses the compact float constant (opcode 51, operand 0x1e). The script also uses that constant after GET_MODEL_DIMENSIONS to halve a size, so it is 2.0:

| Where and when | Lower bound | Upper bound | Roll |
|---|---|---|---|
| In the species hotspot, any time | max − range / 4 | max | **75–100 %** |
| In the hotspot with the helper's second flag set | max × 0.97 | max | near-trophy (flag not traced) |
| Dawn 05:00–09:00 or dusk 17:00–21:00, outside the hotspot | max − range / 2 | min + range × 0.9 | **50–90 %** |
| Any other time, outside the hotspot | min | max − range / 2 | **0–50 %** |

The roll is uniform: lower + random × (upper − lower). The hotspot test comes first, so time of day does not matter inside a hotspot. The window test uses hours × 60 + minutes at the bite, with both ends inclusive: 300–540 and 1020–1260.

The constants come from the script. Which time branch gets which bound is read from live catches, because the boolean polarity of the two window tests is not decoded by hand. Every catch so far fits the table:

- **Inside the species hotspot.** Three Yellowtail Snapper from the island reef, which lies inside the Yellowtail hotspot, weighed 1.02, 1.08 and 1.11 kg: 77, 85 and 89 % of the 0.4–1.2 kg range.
- **Outside every hotspot, at night.** Four fish caught at the pier between 22:15 and 01:07 game time sat at 10–35 %.
- **Dawn.** Three fish caught at the pier between 08:25 and about 08:55 sat at 70–88 %: a 1.05 kg Spanish Mackerel and Parrotfish of 1.11 and 0.96 kg. The weight is rolled at the bite, so a fish landed at 09:00 still counts as dawn.
- **After dawn.** A Mackerel hooked at 09:22 at the pier weighed 0.51 kg, 14 %. The window ends at 09:00.
- **Hotspot at noon.** Back in the Yellowtail hotspot on 18 Dec with the clock at 12:00, two Yellowtail weighed 1.19 and 1.08 kg: 99 and 85 %. At 19:00 one weighed 1.20 kg (100 %). Noon outside a hotspot caps at 50 %, so the hotspot bonus works at any time of day. That hotspot had never been confirmed as discovered, and the bonus applied anyway.
- **Dusk.** With the clock set to 19:00 (ViceMenu Time → Evening), three pier fish weighed 1.09, 0.89 and 0.89 kg: 86, 61 and 61 %. Dusk works like dawn.

In short: for heavy fish, fish the species hotspot (75–100 %), or fish at dawn or dusk (50–90 %). Outside those, every fish is in the lower half of its range.

There is no separate trophy species. A trophy is the same model rolled near the top of its range, and its fight is harder by the formula above.

## Hotspots: what they do

Each species has one hotspot, a cylinder of 150–375 m in `map_locations_discoveryactivities_fishinghotspots/all.zmt`. The script database maps the species to it (`0x453491`). The records have the same component types as the base-jump discovery locations, plus a content tag (`0xD65A764C`).

Only three functions in `shared.zscript` read a hotspot, all in the fishing activity:

| Function | What it does with the hotspot | Needs the hotspot discovered? |
|---|---|---|
| `0x723073` weight roll | Inside the species hotspot the weight rolls 75–100 % (see above). | **No.** It only tests the species, the area and the player position. |
| `0x72320E` species check | "Is the player in this species' hotspot". With its second argument set, it also requires that species' discovery flag. | Optional, per caller |
| `0x723135` any-species check | The same test over all 40 species. | Optional, per caller |

What the fishing activity (`shared.dis` program) does with them:

1. **Discovery.** When a fish is landed inside its own hotspot, the script sets a per-species flag keyed by the species name label (`0x4546FE`). It reads the flag with native `ABB2FEE2` and writes it with `480014E5` (label, true), once per species. That flag is what "discovered" means for the gated checks. Because the hotspot record is a discovery map location, the flag most likely reveals the hotspot on the map. That part is inferred, not seen.
2. **Lure suggestion.** When fishing starts or resets (`0xF94C`), the script looks for a species whose hotspot contains the player (ungated). Then it picks that species' lure from its size class and water type, and stores it in the activity state. The default is the small freshwater lure. It is only used if that lure is unlocked.
3. **Area reservation.** While fishing inside any hotspot (`0x3CA0D`), the script requests a volume lock of 100 m around the player with content type `0x9A1E03AC`. In `ai/volumelocks/contentlockcollisionmatrix.zmt` that type collides with other content types, so other ambient content does not start right on top of you.

What a hotspot does not change in the script:

- **The ambient spawn tables:** the popstream spawn chain never reads hotspots ([research/spawn](../spawn/README.md)).
- **The fight:** pull, struggle, rest and hook window depend on tier and weight only. A hotspot fish fights harder only because it is heavier.

**Live: the fish around the lure can change.** The trial logs every fish model the game creates near the player (`spawn-log.txt`).

| Place, lure | Species created |
|---|---|
| Pier, small lure (4 sessions) | Only Parrotfish and Spanish Mackerel, the small-lure species there |
| Pier, medium lure | Mostly Snook and Spadefish |
| Yellowtail hotspot, small lure (18 Dec 18:30–18:37) | 31 of 31 logged were Yellowtail Snapper. One Bluestriped Grunt was still caught, so other small-lure fish are not fully excluded. The island zone at that point allows 19 species |
| Yellowtail hotspot, medium lure (earlier sessions) | A mix of reef species with few or no Yellowtail |

So the fish placed around the lure follow the lure size. Inside a hotspot with the matching lure they are the hotspot species only: Yellowtail 31/31 spawns at its hotspot, and Hogfish 5/5 plus 1 more at its hotspot (the Hogfish catch there also showed "map updated" with a fish icon, so discovery works).

What decides it, from the fishing program's bytecode (static):

| Step | Where | What it does |
|---|---|---|
| Lure size to the engine | `_SET_FISHING_BAIT(ped, int, bool)`, fed by a six-way switch on the equipped lure | Only the bait size goes to the engine. No species. |
| Hotspot species lookup | `0x8C675` in the session function `0x8BDF5`, and callback `0x94EFB` (registered through base `0x3B06B6`) | Loops over all 40 species, asks "is the player in this species' hotspot" (base `0x72320E`, no discovery gate). |
| Override | same two places, on a match | Clears two flags on the session object at state field `0x40` and hands it the hotspot species index (program-type method 6, opcode 136, type `0x0090`). Outside any hotspot this does nothing, so the normal zone list applies. |
| Discovery | `0x93201` / `0x9324D`, on landing a fish in its own hotspot | Sets the same two flags, marks the hotspot discovered, and the map icon appears. |

The hotspot records (all 35) carry no species. They are identical except for name and shape, and their components (`0x1B45399A`, `0x7E02E44B`) are generic map-location parts that base-jump records share too. The 100 m volume lock (`0x9A1E03AC`) only keeps other scripted activities out. So the species override is the script, through that session object. What the object's method 6 does inside the engine is not decoded. A Bluestriped Grunt was still caught once inside the Yellowtail hotspot, so the override is not airtight.

So undiscovered hotspots already give heavy fish. Catching each species once inside its hotspot discovers it.

## Large lure: item, unlock and why a plain give fails

The six lures are catalogue items whose keys double as unlock hashes:

| Lure | Hash |
|---|---|
| small fresh | `0xFDFF976A` |
| medium fresh | `0xD6BB7C59` |
| small salt | `0x0FD29421` |
| medium salt | `0x7ADE4A3F` |
| large salt | `0x145128D1` |
| candy cane | `0x4FFA2A05` |

- **The lure wheel** in the fishing activity (`0xF94C`) lists them by these hashes.
- **Ownership:** inventory counts read with `_INVENTORY_GET_INVENTORY_ITEM_COUNT_WITH_ITEMID` return 1 for owned lures, so the count is the ownership signal.
- **The legitimate grant:** award `0xE4F1B0A5` in `catalog_awards_sp` gives one `0x145128D1`. The story flow (`flow_core.zmt`) and `catalog_unlocks_sp` both list it.
- **The wrong hash:** `0x4F815757` (joaat `item_lure_l_salt_water`) is only a category tag on another `catalog_sp` item.

Live, 18 Dec 18:09: `VI_GIVE_ITEM_TO_PED_ASYNC` with `0x145128D1` completed without an error, but the count stayed 0. The give is accepted and then dropped, which points at the item's unlock.

**Unlock table** (decompiled from `UNLOCK_IS_UNLOCKED`, `0x141500390`):

- The manager pointer is at image `0xA922F90`: `+0` capacity (a power of two), `+4` count (0 means everything counts as unlocked), `+8` an entry array, `+0x28` a lock.
- Each 16-byte entry holds a hash and a pointer to its flag byte. Lookup is linear probing from `hash & (cap - 1)`. `0x14093E950` (manager, hash) does it under the lock.
- In the flag byte, `0x2` means unlocked (`UNLOCK_IS_UNLOCKED`) and `0x4` means visible (`UNLOCK_IS_VISIBLE`).
- No script native sets them.

Live, 18 Dec 18:17: the trial read the large lure's flag byte through the game's lookup. It was already `0x8E`: unlocked and visible. Setting the bits changed nothing, so the write was removed again. The unlock table is not the gate.

**The real gate is story progress.** The shop listing (`shared.zscript` `0x57B48D`, two more copies at `0x74F049` and `0x7DC224`) offers exactly three lures. Each one's padlock asks a helper (`0x196E3B`) about one story-flow key:

| Shop lure | Flow key |
|---|---|
| Medium Freshwater ($45) | `0xC11FB81D` |
| Large Saltwater ($125) | `0x0F565489` |
| Medium Saltwater | `0x792AA834` |

All three keys appear only in `flow_core.zmt`, the story flow tables, which matches the reported unlock through Cal's fishing challenges. The free give is most likely dropped for the same reason, but that is not proven.

Unlocking early means changing story-flow state. That is script globals the flow system owns, and changing them could desync Cal's quest line. It is left as a known limitation. The legitimate route is Cal's challenges, then buying at the shop. There is no large freshwater lure in this build: the lure wheel and the fishing text know six lures only.

## Making a new fish: what has to exist

| Piece | File | What it holds |
|---|---|---|
| Model | `packs/base/models/metapeds_c.rpf/<model>_*.zdd`, `metaped_fragments*.rpf/<model>.zft/.zbft`, `character_kits_streamed.rpf/<model>.zkit` | Meshes, textures, physics fragment, kit |
| Metaped record | `packs/base/data/metapeds.zmt` | Model key, set id (`_0xDC3DFE39`), name label, AI species id, size class (`_0xBBF6D3B6` 0–3), scale fields |
| Kit | `packs/base/data/kitped_definitions.zmt` | Kit entry |
| Fishing behaviour | `data/ai/fishingconfiginfo.zmt` | Model → one of three behaviour profiles (large: 2.5 / 4.5 / 5, medium, small: 1.3) with animation and behaviour sets |
| AI species | `data/metadata/ai/animals/species.zmt` | Alertness states → behaviours |
| Spawning | `ambientpedmodelsets.zmt`, `desiredpedinfoanimals.zmt`, popstream zones | See [research/spawn](../spawn/README.md) |
| Catalogue | `common.rpf/data/ai/discoverablecollections.meta`, `ui_content.rpf/bb07e51b07f62c2d.zmt` | Discoverable id, page with habitat and size labels, biggest and total caught stats, tile texture `GRID_SML_L_ANML_<NAME>` |
| Text | `global.zldbmt` | Name and description labels |
| Hotspot | `map_locations_discoveryactivities_fishinghotspots/all.zmt` | Cylinder for the species spot |
| Unhook animations | `anim/.../clip_fishing.rpf/gameplay@sports@fishing@shore@unhook@fish_<size>@<name>@*` | Enter, idle, idle_dead, release, also female variants |
| Script database | `shared.zscript` switch functions | Index, tier, weight range, hotspot, labels, water, flag |

The script database is code, not data. A brand-new species needs the 40-case switches patched (or a reused index). Reskinning an existing species only needs the model side.
