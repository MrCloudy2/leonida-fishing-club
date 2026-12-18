"""Where each fish can spawn, decoded from the game's own ambient population data.

Chain (all files are the user's own extraction, kept outside Git):
  popstream shapes   levels.rpf/.../popstream*/pop_*.zmt.xml   polygon / cylinder + spawner keys
  spawner key        levels.rpf/levels/americas/ai/desiredpedinfoanimals.zmt (raw PSIN)
                     key -> time windows, lists of (model set, weight)
  model set          data.rpf/data/ai/ambientpedmodelsets.zmt.xml   set -> metaped ids (_0xCAD4FAD7)
  metaped            packs.rpf/packs/base/data/metapeds.zmt.xml     record model key (_0xE91FA78E)
                     and its set id (_0xDC3DFE39, the last member of the same record)

Species never change between the time windows of one key: time only changes how many spawn.
The spawner type behaves like a depth layer.

usage: habitat.py EXTRACT_DIR MODELS_CSV OUT_DIR [GUIDE_TXT [FISHDB_JSON [BASEMAP]]]
FISHDB_JSON is research/fish/fishdb.py output; with it the map also shows each fish's game data.
BASEMAP is an optional square map picture covering Web Mercator z=8 tile (127, 127), such as
day_base.jpg of Leonida-Map-Tracker; the viewer can show it under the zones. Its world placement
uses that project's calibration (99 landmarks). The picture is third-party art: never commit it.
writes OUT_DIR/habitat.json (full), OUT_DIR/habitat.txt (compact, read by the trip panel) and
OUT_DIR/habitat-map.html (map.html with the data inlined: open it in a browser). All three hold
game coordinates: keep them outside Git.
"""
import base64
import collections
import csv
import glob
import json
import os
import re
import struct
import sys
import xml.etree.ElementTree as ET

LAYERS = {"0x8D920BBE": "shallow", "0xBC6892D8": "mid", "0xFF7121C9": "deep",
          "0xA6423111": "reef", "0x7F8BAC0C": "other", "0x75FA4D0C": "other", "0x00000000": "other"}


class Psin:
    """Just enough of the PSIN container to follow references."""
    def __init__(self, d):
        self.d = d
        secs, p = {}, 0
        while p + 8 <= len(d):
            n = struct.unpack_from(">I", d, p + 4)[0]
            if n < 8 or p + n > len(d):
                break
            secs[d[p:p + 4]] = (p, n)
            p += n
        self.blocks, hs, p = [], [], 8
        while p + 16 <= len(d) and d[p + 8:p + 16] == b"\xaa" * 8:
            hs.append(struct.unpack_from("<II", d, p))
            p += 16
        at = (8 + 16 * len(hs) + 15) // 16 * 16
        for t, n in hs:
            self.blocks.append((t, at, n))
            at = (at + n + 15) // 16 * 16
        o, _ = secs[b"LRSC"]
        self.rootref = struct.unpack_from("<Q", d, o + 0x18)[0]

    def ref(self, r):
        if (r << 8) & 0xFFFFFFFFFFFFFFFF == 0:
            return None
        t, at, _ = self.blocks[(r & 0xFFFFF) - 1]
        return at + ((r >> 20) & 0xFFFFFFFFF)

    def array(self, at):
        n = struct.unpack_from("<I", self.d, at)[0]
        return n, self.ref(struct.unpack_from("<Q", self.d, at + 8)[0])


def desired(path):
    """Swiss-table map: 16 control bytes then 16 slots of 112 bytes per bucket."""
    d = open(path, "rb").read()
    p = Psin(d)
    root = p.ref(p.rootref)
    cap, count, bi = struct.unpack_from("<III", d, root)
    _, base0, _ = p.blocks[bi - 1]
    out = {}
    for b in range(cap):
        base = base0 + b * 1808
        for s in range(16):
            if d[base + s] & 0x80:
                continue
            slot = base + 16 + s * 112
            key, v = struct.unpack_from("<I", d, slot)[0], slot + 8
            n, at = p.array(v)
            times = [(d[at + i * 56 + 8:at + i * 56 + 13].decode(), d[at + i * 56 + 24:at + i * 56 + 29].decode())
                     for i in range(n)]
            lists = []
            n, at = p.array(v + 16)
            for i in range(n):
                e = at + i * 32
                c2, a2 = p.array(e + 8)
                lists.append(("0x%08X" % struct.unpack_from("<I", d, e)[0],
                              [("0x%08X" % struct.unpack_from("<I", d, a2 + j * 24)[0],
                                struct.unpack_from("<I", d, a2 + j * 24 + 4)[0]) for j in range(c2)]))
            out["0x%08X" % key] = {"times": times, "lists": lists}
    assert len(out) == count, (len(out), count)
    return out


def metaped_ids(path, keys):
    """model key (catalogue form) -> set id. The id is the record's own last member."""
    x = open(path, encoding="utf-8").read()
    out = {}
    for it in x.split('<Item type="_0xEB66D086">')[1:]:
        k = re.search(r'_0xE91FA78E hex="1">([0-9a-f]{16})<', it)
        i = re.search(r"_0xDC3DFE39>(0x[0-9A-F]{8})<", it)
        if not k or not i:
            continue
        key = "%016X" % struct.unpack("<Q", bytes.fromhex(k.group(1)))[0]
        if key in keys and i.group(1) != "0x00000000":
            out[i.group(1)] = key
    return out


def model_sets(path, ids):
    x = open(path, encoding="utf-8").read()
    out = {}
    for m in re.finditer(r'<Item type="_0x84BD36A0">\s*<_0xACEC22BE>(0x[0-9A-F]+)</_0xACEC22BE>(.*?)</_0xB6B16457>', x, re.S):
        fish = sorted({ids[i] for i in re.findall(r"_0xCAD4FAD7>(0x[0-9A-F]+)<", m.group(2)) if i in ids})
        if fish:
            out[m.group(1)] = fish
    return out


def geometry(g):
    def pts(el):
        return [[round(float(v), 1) for v in p.text.split(",")[:2]] for p in el.findall("Item")]
    t = g.get("type")
    if t == "_0xFC24FA58":
        return [("poly", pts(g.find("_0x6120CADE")))]
    if t == "_0xC0FE39FD":
        return [("poly", pts(r)) for r in (i.find("_0x6120CADE") for i in g.findall("_0xC5A04DC4/Item")) if r is not None]
    if t == "_0xFF9B7A19":
        a = [float(v) for v in g.find("_0xB72C5E85").text.split(",")]
        return [("cyl", [round(a[0], 1), round(a[1], 1), round(float(g.find("_0xBB6AF9A2").text), 1)])]
    return []


def main(extract, models_csv, outdir, guide=None, fishdb=None, basemap=None):
    species = {r["key"]: r["species"] for r in csv.DictReader(open(models_csv, encoding="utf-8"))}
    ids = metaped_ids(os.path.join(extract, "packs.rpf/packs/base/data/metapeds.zmt.xml"), species)
    sets = model_sets(os.path.join(extract, "data.rpf/data/ai/ambientpedmodelsets.zmt.xml"), ids)
    dmap = desired(os.path.join(extract, "ss/desiredpedinfoanimals.bin"))
    keyfish = {}
    for k, v in dmap.items():
        # Share of the spawner's picks per species: a list's set weight split evenly over the
        # set's models, averaged over the time-window lists (they repeat the same species).
        fish = collections.Counter()
        share = collections.Counter()
        lists = [items for _, items in v["lists"] if items]
        for items in lists:
            total = sum(w for _, w in items) or 1
            for s, w in items:
                for f in sets.get(s, []):
                    fish[f] += w
                    share[f] += w / total / len(sets[s]) / len(lists)
        if fish:
            keyfish[k] = {"fish": dict(fish), "share": {f: round(x, 4) for f, x in share.items()},
                          "times": v["times"]}
    shapes = []
    for f in sorted(glob.glob(os.path.join(extract, "pop/**/*.zmt.xml"), recursive=True)):
        for it in ET.parse(f).getroot().iter("Item"):
            if it.get("type") != "_0xB55501C9":
                continue
            sp = []
            for s in it.iter("Item"):
                if s.get("type") == "_0xBEC3C167" and s.find("_0x44130B46").text in keyfish:
                    k = s.find("_0x44130B46").text
                    sp.append({"key": k, "layer": LAYERS.get(s.find("_0x834F097F").text, "other"),
                               "n": int(s.find("_0x9F581BDD").text), **keyfish[k]})
            g = geometry(it.find("_0xAB0B13D9"))
            if sp and g:
                shapes.append({"file": os.path.basename(f).replace(".zmt.xml", ""),
                               "id": it.find("_0xE30A73B2").text, "geom": g, "spawners": sp})
    water = []
    for f in glob.glob(os.path.join(extract, "water/**/map_regions_97_water/all.zmt.xml"), recursive=True):
        for it in ET.parse(f).getroot().iter("Item"):
            if it.get("type") == "_0xB55501C9" and it.find("_0xAB0B13D9") is not None:
                water += [v for k, v in geometry(it.find("_0xAB0B13D9")) if k == "poly"]
    lures = {}
    if guide:
        for line in open(guide, encoding="utf-8"):
            p = line.rstrip("\n").split("|")
            if len(p) >= 5:
                lures[p[0]] = {"lure": p[4], "spot": p[3]}
    os.makedirs(outdir, exist_ok=True)
    # Per-species game data for the viewer: script database, hotspot, metaped size and scale,
    # and the spawn time windows of every spawner that can place the species.
    info = {k: {} for k in species}
    if fishdb:
        for row in json.load(open(fishdb)):
            if row.get("model_key") in info:
                info[row["model_key"]].update({c: row[c] for c in (
                    "index", "tier", "weight_min_kg", "weight_max_kg", "water", "flag_453869", "hotspot")})
    hot = {}
    for f in glob.glob(os.path.join(extract, "hotspots/*.xml")):
        for it in ET.parse(f).getroot().iter("Item"):
            g = it.find("_0xAB0B13D9")
            if it.get("type") == "_0xB55501C9" and g is not None and g.get("type") == "_0xFF9B7A19":
                a = [float(v) for v in g.find("_0xB72C5E85").text.split(",")]
                hot[it.find("_0xACEC22BE").text.upper().replace("0X", "0x")] = [round(a[0], 1), round(a[1], 1), float(g.find("_0xBB6AF9A2").text)]
    for k, v in info.items():
        if v.get("hotspot") in hot:
            v["hotspot_circle"] = hot[v["hotspot"]]
    mx = open(os.path.join(extract, "packs.rpf/packs/base/data/metapeds.zmt.xml"), encoding="utf-8").read()
    for it in mx.split('<Item type="_0xEB66D086">')[1:]:
        km = re.search(r'_0xE91FA78E hex="1">([0-9a-f]{16})<', it)
        if not km:
            continue
        key = "%016X" % struct.unpack("<Q", bytes.fromhex(km.group(1)))[0]
        if key in info:
            for name, field in (("size_class", "_0xBBF6D3B6"), ("scale", "_0x3CBA3FE6")):
                m = re.search(r"\n      <%s>([^<]*)<" % field, it)
                if m:
                    info[key][name] = float(m.group(1))
    windows = collections.defaultdict(collections.Counter)
    for s in shapes:
        for sp in s["spawners"]:
            for k in sp["fish"]:
                windows[k][" ".join("%s-%s" % tuple(t) for t in sp["times"]) or "all day"] += 1
    for k, c in windows.items():
        info[k]["spawn_windows"] = c.most_common(4)
        info[k]["zones"] = sum(1 for s in shapes if any(k in sp["fish"] for sp in s["spawners"]))
    if basemap:
        # tile01 = a * world + b (Leonida-Map-Tracker calibration); the picture spans tile01 0..1.
        ax, bx, ay, by = 3.0496009474e-05, 0.61589673, -3.0489054678e-05, 0.52436612
        mime = "image/png" if basemap.lower().endswith(".png") else "image/jpeg"
        base = {"src": "data:%s;base64,%s" % (mime, base64.b64encode(open(basemap, "rb").read()).decode()),
                "x0": -bx / ax, "x1": (1 - bx) / ax, "y0": -by / ay, "y1": (1 - by) / ay}
    else:
        base = None
    full = {"species": {k: {"name": v, **lures.get(k, {"lure": "not in Club", "spot": ""})} for k, v in species.items()},
            "shapes": shapes, "water": water, "info": info}
    json.dump(full, open(os.path.join(outdir, "habitat.json"), "w"))
    full["basemap"] = base
    page = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "map.html"), encoding="utf-8").read()
    assert page.count("__HABITAT_DATA__") == 1
    open(os.path.join(outdir, "habitat-map.html"), "w", encoding="utf-8").write(
        page.replace("__HABITAT_DATA__", json.dumps(full, separators=(",", ":"))))
    # Compact form: S minx miny maxx maxy, then P/C geometry lines, then one F line per layer.
    lines = ["habitat v1 %d" % len(shapes)]
    for s in shapes:
        xs, ys = [], []
        for k, v in s["geom"]:
            if k == "poly":
                xs += [p[0] for p in v]; ys += [p[1] for p in v]
            else:
                xs += [v[0] - v[2], v[0] + v[2]]; ys += [v[1] - v[2], v[1] + v[2]]
        lines.append("S %.0f %.0f %.0f %.0f" % (min(xs), min(ys), max(xs), max(ys)))
        for k, v in s["geom"]:
            lines.append("P " + " ".join("%g,%g" % tuple(p) for p in v) if k == "poly" else "C %g %g %g" % tuple(v))
        # F layer key:score, score = spawner count x share, summed over the shape's spawners.
        layers = collections.defaultdict(collections.Counter)
        for sp in s["spawners"]:
            for key, x in sp["share"].items():
                layers[sp["layer"]][key] += sp["n"] * x
        for layer, keys in sorted(layers.items()):
            lines.append("F %s %s" % (layer, " ".join("%s:%.3g" % (k, keys[k]) for k in sorted(keys))))
    open(os.path.join(outdir, "habitat.txt"), "w").write("\n".join(lines) + "\n")
    cover = collections.Counter(f for s in shapes for sp in s["spawners"] for f in sp["fish"])
    print("shapes", len(shapes), "species", len(cover), "of", len(species))
    for k in sorted(species, key=lambda k: cover[k]):
        print("  %4d  %s" % (cover[k], species[k]))


if __name__ == "__main__":
    main(*sys.argv[1:7])
