# C02 · Reading the 35 fishing hotspots

Offline Xbox 1.0.2.1, 18 December 2026. **A named trophy area exists for every Club fish.** Coordinates are readable. The game describes a chance at larger specimens there. It makes no promise of a bite or exclusivity. An area marker and a fish population are different things.

## Local reader

Use your own converted data, privately. [ViceRPF at 96f762c](https://github.com/0x000NULL/vicerpf/tree/96f762cb0251befcc72c52c0fc0913248b900155) (MIT) supplied read-only archive access and conversion. No third-party code or game content is distributed. From the repository root, set GAME to the local game folder and put vicerpf on PATH.

```sh
set -eu
mkdir -p captures
out=$(mktemp -d captures/c02-XXXXXXXX)
area=levels.rpf/levels/americas/gameshapes/americascommon.rpf/americascommon/map_locations_discoveryactivities_fishinghotspots/all.zmt
english=data.rpf/data/lang/american_final.rpf/global.zldbmt
vicerpf convert "$GAME/$area" -o "$out"
vicerpf cat "$GAME/levels.rpf/levels/americas/discovery.zmt" > "$out/discovery.bin"
vicerpf convert "$GAME/$english" -o "$out"
python3 research/hotspots/atlas.py "$out/$area.xml" "$out/discovery.bin" "$out/$english.json" > "$out/atlas.json"
```

The shape identifier occurs once per record in discovery. The 35 offsets form a contiguous run at stride 256. At +56 every English label resolves to one distinct Club species. At +88, 13 additional magazine descriptions resolved in the global table and all agreed. The other 22 were unavailable there. Match by ID and label, never by row order. Every shape has coincident horizontal endpoints at different heights and a positive scalar from 140 to 500. Interpret this as a possible cylinder radius in world units until tested. Never use it to deny a licence, determine boat status, or infer which fish was hooked. The guide nickname and lure come from Club tables and are independently uncertain.

## What controls a catch?

- Local Help confirms better chances for big fish at dawn or dusk, adverse weather making fishing harder, Focus revealing fish and the Progress log recommending a lure after landing. No verified per-species time lock, story lock, depletion or refill rule. [GTA 6 Base](https://gta6base.net/guides/gta-6-fish-locations-and-lures/) reports story-dependent lure availability. Check actual ownership before offering mandatory orders. [GTA Point](https://gtapoint.com/gta-6-fishing-all-35-hotspots-lures-map/) describes hotspots for all 35 but differs on some place names. Use the local centre for navigation. Keep [C01 lure disagreements](../catalogue/README.md) visible. No external pins imported.
- A local little-endian model-key scan of fishingconfiginfo.zmt found all 35 Club keys and Atlantic Bluefin once each in a 42-entry mapping. The Bluefin candidate lacks a named hotspot. Its presence in tuning is insufficient evidence of catchability. A second table has profiles for 34 of the 35 Club mappings, with Bluegill unresolved. No direct shape-key join was found. A population profile table contains all 38 catalogue and candidate keys, so membership there cannot identify angling eligibility either.
- Screened 745 story script entries and 685 top-level data and levels ZMT entries for exact little-endian identifiers. The full hotspot set matched discovery. No direct bulk match in scripts. This misses indirect IDs, packed values and nested resources. No reliable spawn editor or species setter emerged from the search for GTA VI fishing zone mods, [existing survey](../prior-art.md) or ViceHook 253970c Lua list. The bait calls are not evidence of population control. ViceRPF can represent scalar edits, but moving a discovery shape might simply move its icon. No archive edits, runtime changes or live proof.
- [F03](../selection/README.md) found no reliable pre-landing identification. To test influence, alternate casts inside and beyond the inferred radius with the same lure, time band and weather, then switch lure at the same spot. Record cast water coordinates separately from the angler, nearby fish models before casting, bites, losses, landed species and weight. Repeat after returning on another day and include a second species. Compare sightings, catch mix and weight separately. A bigger catch alone does not demonstrate changed spawning. No production edits until these effects can be distinguished.

See the [possible design](../../docs/fishing-progression.md). Run the synthetic reader tests with the normal research suite. Keep generated coordinates, text and raw files local.
