"""Offline validator for the Club species catalogue and field guide evidence.

Reads Club/species.txt, Club/guide.txt and Club/main.lua (read-only) plus the
evidence tables beside this file. Needs only Python 3. No game, network or saves.

    python3 research/catalogue/validate.py            # audit the production tables
    python3 research/catalogue/validate.py --root DIR # audit a fixture tree

Exit status 0 means no errors. Warnings never change the status.
"""
import argparse
import csv
import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
REPO = HERE.parent.parent

KEY = re.compile(r"^[0-9A-F]{16}$")
# Strict forms of the patterns Club/main.lua uses with gmatch. Lua silently skips
# or mangles lines that do not match, so every line must match in full here.
SPECIES_LINE = re.compile(r"^([0-9A-F]{16}) (\S[^\r\n]*)$")
GUIDE_LINE = re.compile(r"^([0-9A-F]{16})\|(\d+)\|(\d+)\|([^|\r\n]+)\|([^|\r\n]+)$")
LICENCES = re.compile(r"local licences=\{(.*)\}\s*$", re.M)

LURES = {f"{s} {w}" for s in ("Small", "Medium", "Large") for w in ("freshwater", "saltwater")}
LURES.add("Candy Cane")
CONFLICT_MARK = "*"
MAX_PRICE = 1000  # Club design ceiling. Raise deliberately with a test.

STAGES = ("model", "label", "spawn", "lure", "fight", "animation", "landing")
GRADES = {"observed", "static", "claimed", "conflict", "unknown"}
EVIDENCE_COLUMNS = ("key", "species", "status") + STAGES + ("refs", "note")
MODEL_COLUMNS = ("key", "model", "discoverable", "species", "status")
SOURCES = ("leonidapedia", "toolkit", "gtavl")
LURE_COLUMNS = ("key", "species", "guide") + SOURCES


def mm3_key(name):
    """ViceHook model key: low 64 bits of MurmurHash3 x64-128, seed 0, lowercase name."""
    mask = (1 << 64) - 1
    c1, c2 = 0x87C37B91114253D5, 0x4CF5AD432745937F

    def rotl(x, r):
        return ((x << r) | (x >> (64 - r))) & mask

    def fmix(k):
        k ^= k >> 33
        k = (k * 0xFF51AFD7ED558CCD) & mask
        k ^= k >> 33
        k = (k * 0xC4CEB9FE1A85EC53) & mask
        return k ^ (k >> 33)

    data = name.lower().encode()
    h1 = h2 = 0
    full = len(data) // 16 * 16
    for i in range(0, full, 16):
        k1 = int.from_bytes(data[i:i + 8], "little")
        k2 = int.from_bytes(data[i + 8:i + 16], "little")
        h1 ^= (rotl((k1 * c1) & mask, 31) * c2) & mask
        h1 = ((rotl(h1, 27) + h2) * 5 + 0x52DCE729) & mask
        h2 ^= (rotl((k2 * c2) & mask, 33) * c1) & mask
        h2 = ((rotl(h2, 31) + h1) * 5 + 0x38495AB5) & mask
    tail = data[full:]
    if len(tail) > 8:
        k2 = int.from_bytes(tail[8:], "little")
        h2 ^= (rotl((k2 * c2) & mask, 33) * c1) & mask
    if tail:
        k1 = int.from_bytes(tail[:8], "little")
        h1 ^= (rotl((k1 * c1) & mask, 31) * c2) & mask
    h1 ^= len(data)
    h2 ^= len(data)
    h1 = (h1 + h2) & mask
    h2 = (h2 + h1) & mask
    h1, h2 = fmix(h1), fmix(h2)
    return f"{(h1 + h2) & mask:016X}"


class Report:
    def __init__(self):
        self.errors, self.warnings = [], []

    def error(self, where, msg):
        self.errors.append(f"{where}: {msg}")

    def warn(self, where, msg):
        self.warnings.append(f"{where}: {msg}")


def lines(path):
    text = path.read_bytes().decode("utf-8")
    for n, line in enumerate(text.split("\n"), 1):
        yield n, line


def read_species(path, rep):
    rows = {}
    for n, line in lines(path):
        if not line:
            continue
        where = f"{path.name}:{n}"
        if line.endswith("\r"):
            rep.error(where, "carriage return")
            line = line[:-1]
        m = SPECIES_LINE.match(line)
        if not m:
            rep.error(where, f"malformed species row {line!r}")
            continue
        key, name = m.groups()
        if name != name.strip():
            rep.error(where, "species name has surrounding spaces")
        if key in rows:
            rep.error(where, f"duplicate key {key} (first at line {rows[key][0]})")
            continue
        rows[key] = (n, name)
    names = {}
    for key, (n, name) in rows.items():
        if name in names:
            rep.error(f"{path.name}:{n}", f"duplicate species name {name!r}")
        names[name] = key
    return {k: v[1] for k, v in rows.items()}


def read_tiers(path, rep):
    if not path.exists():
        rep.error(path.name, "missing; cannot check tiers")
        return 0
    m = LICENCES.search(path.read_text(encoding="utf-8"))
    if not m:
        rep.error(path.name, "licences table not found")
        return 0
    return len(re.findall(r"\{\"[^\"]+\",\d+,\d+\}", m.group(1)))


def read_guide(path, tiers, rep):
    rows = {}
    for n, line in lines(path):
        if not line:
            continue
        where = f"{path.name}:{n}"
        if line.endswith("\r"):
            rep.error(where, "carriage return")
            line = line[:-1]
        m = GUIDE_LINE.match(line)
        if not m:
            rep.error(where, f"malformed guide row {line!r}")
            continue
        key, tier, price, spot, lure = m.groups()
        tier, price = int(tier), int(price)
        if key in rows:
            rep.error(where, f"duplicate key {key} (first at line {rows[key]['line']})")
            continue
        if not 1 <= tier <= tiers:
            rep.error(where, f"tier {tier} outside 1..{tiers}")
        if not 1 <= price <= MAX_PRICE:
            rep.error(where, f"price {price} outside 1..{MAX_PRICE}")
        if spot != spot.strip() or lure != lure.strip():
            rep.error(where, "field has surrounding spaces")
        base = lure.rstrip(CONFLICT_MARK)
        if lure.endswith(CONFLICT_MARK):
            parts = re.fullmatch(r"(Small|Medium|Large) or (small|medium|large) (freshwater|saltwater)", base)
            if not parts:
                rep.error(where, f"conflict lure {lure!r} must read 'X or y water*'")
        elif base not in LURES:
            rep.error(where, f"unknown lure {lure!r}")
        rows[key] = {"line": n, "tier": tier, "price": price, "spot": spot, "lure": lure}
    return rows


def read_csv(path, columns, rep):
    if not path.exists():
        rep.error(path.name, "missing")
        return []
    with path.open(newline="", encoding="utf-8") as f:
        reader = csv.DictReader(f)
        if tuple(reader.fieldnames or ()) != columns:
            rep.error(path.name, f"header must be {','.join(columns)}")
            return []
        return [(n, r) for n, r in enumerate(reader, 2)]


def check(root, evidence_dir):
    rep = Report()
    club = root / "Club"
    species = read_species(club / "species.txt", rep)
    tiers = read_tiers(club / "main.lua", rep)
    guide = read_guide(club / "guide.txt", tiers, rep)

    for key, name in species.items():
        if key not in guide:
            rep.error("guide.txt", f"missing guide row for {key} {name}")
    for key, row in guide.items():
        if key not in species:
            rep.error(f"guide.txt:{row['line']}", f"guide row {key} has no species entry")

    models = {}
    for n, r in read_csv(evidence_dir / "models.csv", MODEL_COLUMNS, rep):
        where = f"models.csv:{n}"
        key = r["key"]
        if not KEY.match(key):
            rep.error(where, f"bad key {key!r}")
            continue
        if key in models:
            rep.error(where, f"duplicate key {key}")
            continue
        if mm3_key(r["model"]) != key:
            rep.error(where, f"{r['model']} hashes to {mm3_key(r['model'])}, not {key}")
        if r["status"] not in ("club", "candidate"):
            rep.error(where, f"status {r['status']!r} must be club or candidate")
        models[key] = r

    evidence = {}
    for n, r in read_csv(evidence_dir / "evidence.csv", EVIDENCE_COLUMNS, rep):
        where = f"evidence.csv:{n}"
        key = r["key"]
        if key in evidence:
            rep.error(where, f"duplicate key {key}")
            continue
        evidence[key] = r
        for stage in STAGES:
            if r[stage] not in GRADES:
                rep.error(where, f"{stage}={r[stage]!r} not in {sorted(GRADES)}")
        if any(r[s] == "observed" for s in STAGES) and not re.search(r"\bL\d", r["refs"]):
            rep.error(where, "an observed stage needs a local capture reference (L1, L2...)")
        if r["landing"] == "observed" and r["spawn"] != "observed":
            rep.error(where, "a landing implies the model spawned; mark spawn observed")
        if key in models and models[key]["species"] != r["species"]:
            rep.error(where, f"species {r['species']!r} differs from models.csv")
        if key not in models:
            rep.error(where, f"{key} missing from models.csv")

    for key, name in species.items():
        m, e = models.get(key), evidence.get(key)
        if not m:
            rep.error("models.csv", f"no model row for production key {key} {name}")
        elif m["species"] != name:
            rep.error("models.csv", f"{key} is {m['species']!r} but species.txt says {name!r}")
        elif m["status"] != "club":
            rep.error("species.txt", f"{key} {name} is a {m['status']}; candidates stay out of production")
        if not e:
            rep.error("evidence.csv", f"no evidence row for production key {key} {name}")
        elif e["status"] != "club":
            rep.error("evidence.csv", f"{key} {name} has status {e['status']!r}")
    for key, m in models.items():
        if m["status"] == "club" and key not in species:
            rep.error("models.csv", f"club row {key} {m['species']} absent from species.txt")
    for key, e in evidence.items():
        if e["status"] == "candidate" and e["landing"] != "observed":
            if key in species or key in guide:
                rep.error("species.txt", f"candidate {key} {e['species']} has no observed landing")
        g = guide.get(key)
        if g and g["lure"].endswith(CONFLICT_MARK) and e["lure"] != "conflict":
            rep.error("evidence.csv", f"{key} guide marks a lure conflict; evidence must say conflict")
        if g and e["lure"] == "conflict" and not g["lure"].endswith(CONFLICT_MARK):
            rep.warn("guide.txt", f"{key} {e['species']} has conflicting lure reports but no asterisk")

    lures = {}
    for n, r in read_csv(evidence_dir / "lures.csv", LURE_COLUMNS, rep):
        where = f"lures.csv:{n}"
        key = r["key"]
        if key in lures:
            rep.error(where, f"duplicate key {key}")
            continue
        lures[key] = r
        g = guide.get(key)
        if not g:
            rep.error(where, f"{key} not in guide.txt")
            continue
        if r["guide"] != g["lure"]:
            rep.error(where, f"guide column {r['guide']!r} differs from guide.txt {g['lure']!r}")
        claims = {r[s] for s in SOURCES if r[s]}
        for c in claims - LURES:
            rep.error(where, f"unknown claimed lure {c!r}")
        if len(claims) > 1 and not g["lure"].endswith(CONFLICT_MARK):
            rep.error(where, f"sources disagree {sorted(claims)} but the guide shows one lure")
        elif len(claims) == 1 and g["lure"] not in claims and not g["lure"].endswith(CONFLICT_MARK):
            rep.error(where, f"guide lure {g['lure']!r} contradicts every source {sorted(claims)}")
        elif len(claims) <= 1 and g["lure"].endswith(CONFLICT_MARK):
            rep.warn(where, f"guide marks a conflict but sources agree on {sorted(claims)}")
        elif not claims:
            rep.warn(where, "no source names a lure")
    for key, name in species.items():
        if key not in lures:
            rep.error("lures.csv", f"no lure row for production key {key} {name}")

    for key, g in guide.items():
        if g["tier"] == 1 and g["price"] > 50:
            rep.warn(f"guide.txt:{g['line']}", f"Shore-tier fish priced at ${g['price']}")
    return rep, species, guide, evidence


def summary(species, evidence):
    out = []
    for stage in STAGES:
        counts = {}
        for key in species:
            grade = evidence.get(key, {}).get(stage, "missing")
            counts[grade] = counts.get(grade, 0) + 1
        out.append(f"{stage:9} " + " ".join(f"{g}={counts[g]}" for g in sorted(counts)))
    return out


def main(argv=None):
    p = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    p.add_argument("--root", type=Path, default=REPO, help="tree containing Club/")
    p.add_argument("--evidence", type=Path, help="directory with models.csv and evidence.csv")
    p.add_argument("--summary", action="store_true", help="print evidence grades per stage")
    a = p.parse_args(argv)
    evidence_dir = a.evidence or (HERE if a.root == REPO else a.root)
    rep, species, guide, evidence = check(a.root, evidence_dir)
    for w in rep.warnings:
        print("warning", w)
    for e in rep.errors:
        print("error", e)
    if a.summary:
        print("\n".join(summary(species, evidence)))
    print(f"{len(species)} species, {len(guide)} guide rows, {len(evidence)} evidence rows, "
          f"{len(rep.errors)} errors, {len(rep.warnings)} warnings")
    return 1 if rep.errors else 0


if __name__ == "__main__":
    sys.exit(main())
