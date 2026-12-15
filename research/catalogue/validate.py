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

SIZES = ("Small", "Medium", "Large")
WATERS = ("freshwater", "saltwater")
LURES = {f"{s} {w}" for s in SIZES for w in WATERS}
LURES.add("Candy Cane")
CONFLICT_MARK = "*"
CONFLICT = re.compile(r"^(Small|Medium|Large) or (small|medium|large) (freshwater|saltwater)\*$")
UNKNOWN = "unknown"
MAX_PRICE = 1000  # Club design ceiling. Raise deliberately with a test.

STAGES = ("model", "label", "spawn", "lure", "fight", "animation", "landing")
GRADES = {"observed", "static", "claimed", "conflict", "unknown"}
STATUSES = ("club", "candidate")
EVIDENCE_COLUMNS = ("key", "species", "status") + STAGES + ("refs", "note")
MODEL_COLUMNS = ("key", "model", "discoverable", "species", "status")
SOURCES = ("leonidapedia", "toolkit", "gtavl")
LURE_COLUMNS = ("key", "species", "guide") + SOURCES
SPOT_SOURCES = ("toolkit", "gtavl")
HABITAT_COLUMNS = ("key", "species", "guide_spot", "guide_water", "observed_spot",
                   "leonidapedia_water", "toolkit_water", "gtavl_water",
                   "toolkit_spot", "gtavl_spot", "spot_agreement", "note")
AGREEMENT = {"agree", "partial", "conflict", "unknown"}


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


def lure_options(lure):
    """The set of plain lures a guide value allows, or None if it is not well formed."""
    if lure in LURES:
        return {lure}
    m = CONFLICT.match(lure)
    if not m:
        return None
    first, second, water = m.group(1), m.group(2).capitalize(), m.group(3)
    if first == second:
        return None
    return {f"{first} {water}", f"{second} {water}"}


def lure_water(lure):
    for w in WATERS:
        if lure.endswith(w) or lure.endswith(w + CONFLICT_MARK):
            return w
    return None


class Report:
    def __init__(self):
        self.errors, self.warnings = [], []

    def error(self, where, msg):
        self.errors.append(f"{where}: {msg}")

    def warn(self, where, msg):
        self.warnings.append(f"{where}: {msg}")


def lines(path, rep):
    if not path.is_file():
        rep.error(path.name, f"required file missing ({path})")
        return
    try:
        text = path.read_bytes().decode("utf-8")
    except UnicodeDecodeError as e:
        rep.error(path.name, f"not UTF-8: {e}")
        return
    for n, line in enumerate(text.split("\n"), 1):
        yield n, line


def read_species(path, rep):
    rows = {}
    for n, line in lines(path, rep):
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
    if not path.is_file():
        rep.error(path.name, f"required file missing ({path}); cannot check tiers")
        return 0
    m = LICENCES.search(path.read_text(encoding="utf-8", errors="replace"))
    if not m:
        rep.error(path.name, "licences table not found")
        return 0
    return len(re.findall(r"\{\"[^\"]+\",\d+,\d+\}", m.group(1)))


def read_guide(path, tiers, rep):
    rows = {}
    for n, line in lines(path, rep):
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
        if lure_options(lure) is None:
            if CONFLICT_MARK in lure:
                rep.error(where, f"conflict lure {lure!r} must read 'X or y water*' "
                                 "with two different sizes and one asterisk")
            else:
                rep.error(where, f"unknown lure {lure!r}")
        rows[key] = {"line": n, "tier": tier, "price": price, "spot": spot, "lure": lure}
    return rows


def read_csv(path, columns, rep):
    """Rows as (line, dict). Rows with the wrong field count are reported and skipped."""
    if not path.is_file():
        rep.error(path.name, f"required file missing ({path})")
        return []
    with path.open(newline="", encoding="utf-8") as f:
        reader = csv.reader(f)
        header = next(reader, None)
        if tuple(header or ()) != columns:
            rep.error(path.name, f"header must be {','.join(columns)}")
            return []
        out = []
        for row in reader:
            n = reader.line_num
            if not row:
                continue
            if len(row) != len(columns):
                rep.error(f"{path.name}:{n}", f"expected {len(columns)} fields, found {len(row)}")
                continue
            if any(v != v.strip() for v in row):
                rep.error(f"{path.name}:{n}", "field has surrounding spaces")
            out.append((n, dict(zip(columns, row))))
        return out


def keyed(rows, name, rep):
    """Index CSV rows by key, rejecting malformed and duplicate keys."""
    out = {}
    for n, r in rows:
        where = f"{name}:{n}"
        if not KEY.match(r["key"]):
            rep.error(where, f"bad key {r['key']!r}")
        elif r["key"] in out:
            rep.error(where, f"duplicate key {r['key']}")
        else:
            out[r["key"]] = dict(r, line=n)
    return out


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

    models = keyed(read_csv(evidence_dir / "models.csv", MODEL_COLUMNS, rep), "models.csv", rep)
    evidence = keyed(read_csv(evidence_dir / "evidence.csv", EVIDENCE_COLUMNS, rep), "evidence.csv", rep)
    lures = keyed(read_csv(evidence_dir / "lures.csv", LURE_COLUMNS, rep), "lures.csv", rep)
    habitat = keyed(read_csv(evidence_dir / "habitat.csv", HABITAT_COLUMNS, rep), "habitat.csv", rep)

    # One identity per key: models.csv is the reference for name and status.
    for key, m in models.items():
        where = f"models.csv:{m['line']}"
        if mm3_key(m["model"]) != key:
            rep.error(where, f"{m['model']} hashes to {mm3_key(m['model'])}, not {key}")
        if m["status"] not in STATUSES:
            rep.error(where, f"status {m['status']!r} must be club or candidate")
        if not m["discoverable"].startswith("discoverable_name_"):
            rep.error(where, f"discoverable {m['discoverable']!r} must start with discoverable_name_")
    for key, name in species.items():
        m = models.get(key)
        if not m:
            rep.error("models.csv", f"no model row for production key {key} {name}")
        elif m["species"] != name:
            rep.error("models.csv", f"{key} is {m['species']!r} but species.txt says {name!r}")
        elif m["status"] != "club":
            rep.error("species.txt", f"{key} {name} is a {m['status']}; candidates stay out of production")
    for key, m in models.items():
        if m["status"] == "club" and key not in species:
            rep.error("models.csv", f"club row {key} {m['species']} absent from species.txt")
        if key not in evidence:
            rep.error("evidence.csv", f"no evidence row for {m['status']} {key} {m['species']}")

    for name, table in (("evidence.csv", evidence), ("lures.csv", lures), ("habitat.csv", habitat)):
        for key, r in table.items():
            where = f"{name}:{r['line']}"
            m = models.get(key)
            if not m:
                rep.error(where, f"{key} {r['species']} missing from models.csv")
            elif r["species"] != m["species"]:
                rep.error(where, f"{key} is {m['species']!r} in models.csv, not {r['species']!r}")
            if name != "evidence.csv" and key not in species:
                rep.error(where, f"{key} {r['species']} is not a production key")
            if name == "evidence.csv" and m and r["status"] != m["status"]:
                rep.error(where, f"status {r['status']!r} differs from models.csv {m['status']!r}")

    for key, r in evidence.items():
        where = f"evidence.csv:{r['line']}"
        for stage in STAGES:
            if r[stage] not in GRADES:
                rep.error(where, f"{stage}={r[stage]!r} not in {sorted(GRADES)}")
        if any(r[s] == "observed" for s in STAGES) and not re.search(r"\bL\d", r["refs"]):
            rep.error(where, "an observed stage needs a local capture reference (L1, L2...)")
        if r["landing"] == "observed" and r["spawn"] != "observed":
            rep.error(where, "a landing implies the model spawned; mark spawn observed")
        if r["status"] == "candidate" and r["landing"] != "observed" and (key in species or key in guide):
            rep.error("species.txt", f"candidate {key} {r['species']} has no observed landing")
        g = guide.get(key)
        if g and g["lure"].endswith(CONFLICT_MARK) and r["lure"] != "conflict":
            rep.error(where, f"{key} guide marks a lure conflict; evidence must say conflict")
        if g and r["lure"] == "conflict" and not g["lure"].endswith(CONFLICT_MARK):
            rep.error(where, f"{key} evidence records a lure conflict the guide does not mark")
    for key, name in species.items():
        if key not in evidence:
            rep.error("evidence.csv", f"no evidence row for production key {key} {name}")

    check_lures(species, guide, lures, rep)
    check_habitat(species, guide, habitat, rep)

    for key, g in guide.items():
        if g["tier"] == 1 and g["price"] > 50:
            rep.warn(f"guide.txt:{g['line']}", f"Shore-tier fish priced at ${g['price']}")
    return rep, species, guide, evidence


def check_lures(species, guide, lures, rep):
    for key, r in lures.items():
        where = f"lures.csv:{r['line']}"
        g = guide.get(key)
        if not g:
            continue
        if r["guide"] != g["lure"]:
            rep.error(where, f"guide column {r['guide']!r} differs from guide.txt {g['lure']!r}")
        claims = set()
        for s in SOURCES:
            if r[s] == UNKNOWN:
                continue
            if r[s] not in LURES:
                rep.error(where, f"{s} lure {r[s]!r} must be a known lure or {UNKNOWN!r}")
            else:
                claims.add(r[s])
        allowed = lure_options(g["lure"])
        if allowed is None:
            continue  # already reported against guide.txt
        if not claims:
            rep.warn(where, "no source names a lure")
            continue
        if len(allowed) == 1:
            if len(claims) > 1:
                rep.error(where, f"sources disagree {sorted(claims)} but the guide shows one lure")
            elif allowed != claims:
                rep.error(where, f"guide lure {g['lure']!r} contradicts every source {sorted(claims)}")
        elif allowed != claims:
            rep.error(where, f"conflict lure {g['lure']!r} must list exactly the claimed lures {sorted(claims)}")
    for key, name in species.items():
        if key not in lures:
            rep.error("lures.csv", f"no lure row for production key {key} {name}")


def check_habitat(species, guide, habitat, rep):
    for key, r in habitat.items():
        where = f"habitat.csv:{r['line']}"
        g = guide.get(key)
        if not g:
            continue
        if r["guide_spot"] != g["spot"]:
            rep.error(where, f"guide_spot {r['guide_spot']!r} differs from guide.txt {g['spot']!r}")
        derived = lure_water(g["lure"]) or UNKNOWN
        if r["guide_water"] != derived:
            rep.error(where, f"guide_water {r['guide_water']!r} must be {derived!r} from the guide lure")
        waters = set()
        for s in SOURCES:
            v = r[f"{s}_water"]
            if v == UNKNOWN:
                continue
            if v not in WATERS:
                rep.error(where, f"{s}_water {v!r} must be freshwater, saltwater or {UNKNOWN!r}")
            else:
                waters.add(v)
        if len(waters) > 1:
            rep.error(where, f"sources disagree on water {sorted(waters)}")
        elif waters and derived != UNKNOWN and waters != {derived}:
            rep.error(where, f"guide water {derived!r} contradicts sources {sorted(waters)}")
        if r["observed_spot"] != UNKNOWN and not r["note"]:
            rep.error(where, "an observed spot needs a note with its local capture reference")
        spots = [r[f"{s}_spot"] for s in SPOT_SOURCES]
        if any(not v for v in spots + [r["observed_spot"]]):
            rep.error(where, f"empty spot field; write {UNKNOWN!r}")
        if r["spot_agreement"] not in AGREEMENT:
            rep.error(where, f"spot_agreement {r['spot_agreement']!r} not in {sorted(AGREEMENT)}")
        elif all(v == UNKNOWN for v in spots) != (r["spot_agreement"] == UNKNOWN):
            rep.error(where, "spot_agreement is unknown exactly when no source names a spot")
        if r["spot_agreement"] in ("partial", "conflict") and not r["note"]:
            rep.error(where, f"{r['spot_agreement']} spot agreement needs a note")
    for key, name in species.items():
        if key not in habitat:
            rep.error("habitat.csv", f"no habitat row for production key {key} {name}")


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
    p.add_argument("--evidence", type=Path, help="directory with the evidence CSV files")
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
