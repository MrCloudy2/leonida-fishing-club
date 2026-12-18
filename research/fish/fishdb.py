"""Per-species fishing data from the game's base script library (shared.zscript).

The script keeps its fish database as a family of 40-case switch functions on a species
index (build 1794606036 offsets). Each case returns one attribute. This reads them from the
user's own extracted shared.zscript, using the scripthook-vi disassembler output
(`dis shared.zscript > base.dis`: "offset case length a b" per instruction).

usage: fishdb.py SHARED_ZSCRIPT BASE_DIS MODELS_CSV > fishdb.json
"""
import csv
import json
import struct
import sys

# Switch instruction offset -> attribute. Offsets are code offsets in shared.zscript.
ATTRS = {
    0x452C8A: "model_key",        # name64 of the model
    0x452E83: "tier",             # 1..4, drives pull, struggle and rest
    0x452F3C: "weight_min_kg",
    0x453099: "weight_max_kg",
    0x453499: "hotspot",          # map_locations_discoveryactivities_fishinghotspots shape key
    0x453C61: "species_id",       # data/metadata/ai/animals/species.zmt
    0x452253: "name_label",       # global.zldbmt
    0x454706: "name_label_alt",
    0x45426F: "water",            # 2 saltwater, 0 freshwater
    0x453869: "flag_453869",      # boolean, meaning unverified
    0x451E76: "hash_451e76",      # unresolved
}
PUSH = {33: 0, 34: 1, 35: 2, 36: 3, 37: 4}


def main(script, dis, models):
    d = open(script, "rb").read()
    data = struct.unpack_from("<Q", d, 0xF0)[0] - 0x50000000
    ins = [(int(p[0], 16), int(p[1]), int(p[3], 16)) for p in (l.split() for l in open(dis))]
    at = {o: i for i, (o, _, _) in enumerate(ins)}
    names = {r["key"]: r["species"] for r in csv.DictReader(open(models, encoding="utf-8"))}

    def value(i, kind):
        o, c, a = ins[i]
        if c == 48:
            return "%016X" % a
        if c in PUSH:
            return PUSH[c]
        if c == 44:
            return 1.0
        if c == 46:
            if kind.endswith("_kg"):
                return round(struct.unpack("<f", struct.pack("<I", a & 0xFFFFFFFF))[0], 4)
            return "0x%08X" % (a & 0xFFFFFFFF)
        return None

    table = [{"index": i} for i in range(40)]
    for sw, kind in ATTRS.items():
        o, c, a = ins[at[sw]]
        assert c == 158 and a & 0xFFFFFFFF == 40, hex(sw)
        targets = struct.unpack_from("<40i", d, data + (a >> 32))
        for i, t in enumerate(targets):
            j = at[o + 2 + t]
            while ins[j][1] == 13:   # a stack copy precedes some returned constants
                j += 1
            table[i][kind] = value(j, kind)
    for row in table:
        row["species"] = names.get(row["model_key"], row["model_key"])
    json.dump(table, sys.stdout, indent=1)


if __name__ == "__main__":
    main(*sys.argv[1:4])
