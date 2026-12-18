# Fish spawn map

How the game decides which fish can be where, decoded statically from game data and checked live.

## Chain

| Step | File (inside the game archives) | What it gives |
|---|---|---|
| Zone | `levels/americas/gameshapes/americascommon.rpf/americascommon/default/popstream/pop_*.zmt`, `popstream_xl/pop_island_01.zmt` | Shapes (`_0xB55501C9`) with polygon `_0xFC24FA58`, multi-polygon `_0xC0FE39FD` or cylinder `_0xFF9B7A19` geometry, and spawners (`_0xBEC3C167`: key `_0x44130B46`, type `_0x834F097F`, count `_0x9F581BDD`) |
| Spawner | `levels/americas/ai/desiredpedinfoanimals.zmt` (raw PSIN, the converter outputs nothing) | Swiss-table hash map keyed by spawner key. Each value holds time windows and lists of (model set, weight) |
| Set | `data/ai/ambientpedmodelsets.zmt` | Set `_0xACEC22BE` → metaped ids `_0xCAD4FAD7` |
| Model | `packs/base/data/metapeds.zmt` | Record `_0xEB66D086`: model key `_0xE91FA78E` and set id `_0xDC3DFE39`, the record's last member |

Spawner types act as depth layers: `0x8D920BBE` shallow, `0xBC6892D8` mid water/bottom, `0xFF7121C9` deep/offshore and `0xA6423111` a mixed reef set. Within one spawner every time window lists the same species, so time changes density only. The density curves per window are not decoded yet.

The fishing script `shared.story000` does not choose species itself. During a cast it reads `GET_ENTITY_MODEL` of the ambient fish near the lure and spawns more of the species matching the lure class with `VI_CREATE_PED_ASYNC`. In a live trace with the small lure at the pier it saw Parrotfish, Spanish Mackerel, Snook and Permit, and cloned only the small-saltwater ones.

## Live checks

| Spot | Map says | Seen live |
|---|---|---|
| Key Lento pier | Parrotfish, Snook, Permit, Spanish Mackerel, Spadefish, reef mix | Sonar before casting: Parrotfish, Snook. Spawns: Parrotfish, Mackerel, Snook, Spadefish. The streamer loaded the 14 reef-mix species and Mackerel |
| Island reef (pop_island_01) | 19 single-species spawners | All 9 species spawned on small and medium lures are among them: Yellowtail, Northern Red Snapper, Snook, Black Grouper, Hogfish, Red Lionfish, Spotted Moray, Spadefish, Tiger Grouper |

## Use

```
python3 research/spawn/habitat.py EXTRACT_DIR research/catalogue/models.csv OUT_DIR Club/guide.txt [FISHDB_JSON] [BASEMAP]
```

EXTRACT_DIR holds the extracted and converted files at their archive paths: `pop/`, `ss/desiredpedinfoanimals.bin`, `data.rpf/...`, `packs.rpf/...` and optionally `water/` for the outline. Each species gets a score per zone: the spawner count times its share of that spawner's picks (1 for a dedicated spawner, 1/15 for one member of a 15-species reef set). The panel and the map call scores under 0.5 rare. BASEMAP is an optional full map picture: day_base.jpg from [Leonida-Map-Tracker](https://github.com/dimouch-design/Leonida-Map-Tracker) (assets/tiles), 4096 px for the z=8 tile (127, 127). The viewer places it with that project's landmark calibration and shows it under the zones with a "full map" toggle and a zone opacity slider. The game's own water outline lands on its coastline within a few pixels. The picture is MapGenie/Rockstar art: it is embedded only in the local generated page, never in Git.

With FISHDB_JSON (the output of [research/fish/fishdb.py](../fish/fishdb.py)) and the fishing hotspots file under EXTRACT_DIR/hotspots/, clicking a species opens a fish card: tier, weight range, fight values, weight-roll rules, hotspot, spawn windows and model data. The script writes `habitat.json`, `habitat.txt` (copied into the trial build when `CLUB_HABITAT` is set) and `habitat-map.html`. All three contain coordinates: keep them outside Git.

A mistake to avoid: the metaped set id is the *last* member of its own record. Reading the u32 twelve bytes before the next record's model key gives the previous record's id and shifts every species by one.
