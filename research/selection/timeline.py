"""F03 timeline: normalise archived traces, Club landings and phase logs offline.

Every event keeps its source file and line. Nothing here reads a later label to
decide an earlier event. Labels are attached to landings only for scoring.

    python3 research/selection/timeline.py OUT --trace T.log --club C.log \
        --phase P.log --labels labels.csv

OUT must not exist. It receives timeline.jsonl (private), landings.jsonl,
casts.json, sources.json and counts.json. Keep OUT under ignored captures/.
"""
import argparse
import csv
import hashlib
import json
import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
REPO = HERE.parent.parent

STAMP = re.compile(r"^\[(\d\d):(\d\d):(\d\d)\.(\d{3})\] ")
CALL = re.compile(r"thread \d+ +([A-Za-z0-9_]+)\((.*)\)(?: -> (.*))?$")
ENTITY = re.compile(r"entity ([0-9a-f]+:[0-9a-f]+)")
CLUB = re.compile(r"Fishing Club: #(\d+) model ([0-9A-F]{16}) ([0-9.]+) lb")
CLUB_SESSION = re.compile(r"Lua Club: (?:Landing|Club ready)\t(\d+)")
HAND_BONE = "1079470075"
WEIGHT_NATIVE = "_0x214712413F4F66B0"
# Rod-side script floats (F02) and blackboard writes seen on the angler, not the fish.
ANGLER_NATIVES = {"_0xD24BF2C8F2E87588", "_0x13271B19192BEE83", "_SET_PED_BLACKBOARD_HASH"}
INDEPENDENT = {"screenshot", "live confirmed", "species confirmed only"}
KINDS = {"normal", "mission", "record", "unknown"}


def stamp_ms(line):
    m = STAMP.match(line)
    if not m:
        return None
    h, mi, s, ms = map(int, m.groups())
    return ((h * 60 + mi) * 60 + s) * 1000 + ms


def clock(ms):
    s, ms = divmod(ms, 1000)
    m, s = divmod(s, 60)
    h, m = divmod(m, 60)
    return f"{h:02}:{m:02}:{s:02}.{ms:03}"


def parse_clock(text):
    h, m, s = text.split(":")
    sec, _, frac = s.partition(".")
    return ((int(h) * 60 + int(m)) * 60 + int(sec)) * 1000 + int((frac + "000")[:3])


def load_species(path=REPO / "Club" / "species.txt"):
    out = {}
    for line in path.read_text(encoding="utf-8").splitlines():
        if line:
            key, name = line.split(" ", 1)
            out[key] = name
    return out


# ---------------------------------------------------------------- sources

def dedupe(paths):
    """Collapse identical files and files whose lines are all contained in another.

    Returns (kept, dropped) where dropped maps a path to (reason, kept path).
    Larger files win, then the earlier argument. Containment is by exact line set,
    so an excerpt or a live prefix of a later full log is dropped, not double counted.
    """
    info = []
    for i, p in enumerate(paths):
        data = Path(p).read_bytes()
        info.append((p, hashlib.sha256(data).hexdigest(), set(data.decode("utf-8", "replace").splitlines()), i))
    info.sort(key=lambda x: (-len(x[2]), x[3]))
    kept, dropped = [], {}
    for p, digest, lines, _ in info:
        for q, qdigest, qlines, _ in kept:
            if digest == qdigest:
                dropped[p] = ("identical", q)
                break
            if lines <= qlines:
                dropped[p] = ("contained", q)
                break
        else:
            kept.append((p, digest, lines, 0))
    order = {p: i for i, p in enumerate(paths)}
    return sorted((k[0] for k in kept), key=order.get), dropped


# ---------------------------------------------------------------- traces

def parse_trace(path, species, breaks=(), prefix="trace-0-"):
    """Trace windows and calls. A new model window while one is open starts a new session."""
    events, session, open_window, window = [], 0, False, 0
    breaks = sorted(breaks)
    last_t = None
    for n, line in enumerate(Path(path).read_text(encoding="utf-8", errors="replace").splitlines(), 1):
        t = stamp_ms(line)
        if t is None:
            continue
        while breaks and t >= breaks[0]:
            breaks.pop(0)
            session += 1
            open_window = False
        if last_t is not None and t < last_t:
            session += 1  # clock reversal: a new launch or day
            open_window = False
        last_t = t
        base = {"t": t, "session": f"{prefix}{session}", "source": str(path), "line": n}
        if "trace on: GET_ENTITY_MODEL" in line:
            if open_window:
                events.append(dict(base, kind="window_unterminated", window=window))
                session += 1
                base["session"] = f"{prefix}{session}"
            window += 1
            open_window = True
            events.append(dict(base, kind="window_on", window=window))
            continue
        if "trace off: GET_ENTITY_MODEL" in line:
            m = re.search(r"called (\d+) times, (\d+) distinct", line)
            events.append(dict(base, kind="window_off", window=window,
                               calls=int(m[1]) if m else None, distinct=int(m[2]) if m else None))
            open_window = False
            continue
        m = CALL.search(line)
        if not m or not open_window:
            continue
        name, args, ret = m.groups()
        e = ENTITY.search(args)
        ent = e[1] if e else None
        base["window"] = window
        if name == "GET_ENTITY_MODEL" and ret:
            key = ret.replace("0x", "").upper().zfill(16)
            events.append(dict(base, kind="model", entity=ent, key=key, fish=key in species))
        elif name == "GET_ENTITY_BONE_INDEX_BY_NAME" and HAND_BONE in args:
            events.append(dict(base, kind="bone", entity=ent))
        elif name == WEIGHT_NATIVE:
            parts = [a.strip() for a in args.split(",")]
            events.append(dict(base, kind="weight", entity=ent, tag=parts[1], lb=float(parts[2])))
        elif name in ANGLER_NATIVES:
            events.append(dict(base, kind="angler", entity=ent, native=name))
    return events


def trace_landings(events, species, cap=40):
    """One landing per entity at its first hand-bone query, with only causal context."""
    out, seen_bone = [], set()
    by_window = {}
    for e in events:
        by_window.setdefault((e["session"], e.get("window")), []).append(e)
    for (session, window), evs in by_window.items():
        if window is None:
            continue
        logged = [e for e in evs if e["kind"] == "model"]
        off = next((e for e in evs if e["kind"] == "window_off"), None)
        start = next((e["t"] for e in evs if e["kind"] == "window_on"), evs[0]["t"])
        for b in (e for e in evs if e["kind"] == "bone"):
            identity = (session, b["entity"])
            if b["entity"] is None or identity in seen_bone:
                continue
            seen_bone.add(identity)
            before = [e for e in logged if e["t"] <= b["t"]]
            landed = next((e for e in before if e["entity"] == b["entity"]), None)
            weight = next((e for e in evs if e["kind"] == "weight" and e["entity"] == b["entity"]
                           and abs(e["t"] - b["t"]) <= 250), None)
            angler = [e for e in evs if e["kind"] == "angler" and e["t"] < b["t"]
                      and e["entity"] != b["entity"]]
            out.append({
                "id": f"{session}:{window}:{b['line']}",
                "origin": "trace", "session": session, "t": b["t"], "clock": clock(b["t"]),
                "window": window, "window_start": start,
                "logged_before": len(before), "cap": cap,
                "capped_before": len(before) >= cap,
                "window_distinct": off["distinct"] if off else None,
                "key": landed["key"] if landed else None,
                "identity_source": "trace-entity" if landed else None,
                "first_seen": landed["t"] if landed else None,
                "lb": weight["lb"] if weight else None,
                "weight_tag": weight["tag"] if weight else None,
                "weight_lead_ms": (b["t"] - weight["t"]) if weight else None,
                "angler_lead_ms": (b["t"] - angler[0]["t"]) if angler else None,
                "angler_shared": bool(angler) and any(
                    x["kind"] == "bone" and x["entity"] != b["entity"] and angler[0]["t"] < x["t"] < b["t"]
                    for x in evs),
                "entity": b["entity"],
            })
    return sorted(out, key=lambda r: (r["session"], r["t"]))


def sightings(events, landing, cutoff):
    """Catalogue fish entities first logged in the landing's window strictly before cutoff."""
    first = {}
    for e in events:
        if (e["kind"] == "model" and e["fish"] and e["window"] == landing["window"]
                and e["session"] == landing["session"] and e["t"] < cutoff):
            first.setdefault(e["entity"], e)
    return sorted(first.values(), key=lambda e: e["t"])


# ---------------------------------------------------------------- Club detector

def parse_club(path):
    """Detector landings: '#n model KEY W lb' lines, with the latest Club session id seen."""
    out, session = [], None
    for n, line in enumerate(Path(path).read_text(encoding="utf-8", errors="replace").splitlines(), 1):
        m = CLUB_SESSION.search(line)
        if m:
            session = m[1]
        m = CLUB.search(line)
        if m:
            # events.log prefixes lines with a date and file name before the bracketed clock
            t = stamp_ms(line[line.find("["):]) if "[" in line else None
            out.append({"origin": "club", "source": str(path), "line": n, "club_session": session,
                        "seq": int(m[1]), "key": m[2], "lb": float(m[3]), "t": t,
                        "clock": clock(t) if t is not None else None})
    return out


def club_landings(paths):
    """Unique detector landings across overlapping copies, by (session, sequence)."""
    seen, out, dupes = {}, [], 0
    for p in paths:
        rows = parse_club(p)
        text = Path(p).read_text(encoding="utf-8", errors="replace")
        sessions = CLUB_SESSION.findall(text)
        for r in rows:
            sid = r["club_session"] or (sessions[0] if sessions else f"file:{Path(p).name}")
            ident = (sid, r["seq"])
            payload = (r["key"], r["lb"])
            if ident in seen:
                if seen[ident] != payload:
                    raise ValueError("conflicting payloads for one Club session and sequence")
                dupes += 1
                continue
            seen[ident] = payload
            r["session"] = f"club-{sid}"
            r["id"] = f"club:{sid}:{r['seq']}"
            r["identity_source"] = "detector"
            out.append(r)
    return out, dupes


# ---------------------------------------------------------------- phase logs (F02/F04 probes)

def parse_phase(path):
    """Phase column from F02/F04b rows: 8 lure, 9 hooked, 11 catch screen."""
    rows = []
    for line in Path(path).read_text(encoding="utf-8", errors="replace").splitlines():
        m = re.search(r"F0\w+ row (\d+),(-?\d+),(-?\d+),(-?\d+),(-?\d+),", line)
        if m:
            rows.append((int(m[1]), int(m[5])))
    return rows


def casts(rows):
    """Segment casts from (ms, phase) rows.

    A cast opens on phase 8, or on 9 if the cast itself was not sampled. Phase 9 marks
    a hook and 11 after a hook a catch screen. Any other phase closes the cast:
    landed, hooked-lost (hooked, no catch screen) or failed (never hooked). A return
    from 9 to 8 closes the previous cast. A log that ends or a clock that reverses
    leaves the cast open.
    """
    out, cur, prev = [], None, None

    def close(outcome=None):
        nonlocal cur
        if cur:
            cur["outcome"] = outcome or ("landed" if cur["landed"] else
                                         "hooked-lost" if cur["hooked"] else "failed")
            out.append(cur)
        cur = None

    for ms, phase in rows:
        if prev is not None and ms < prev:
            close("open")
        prev = ms
        if phase == 8:
            if cur and cur["hooked"]:
                close()
            if cur is None:
                cur = {"start": ms, "hooked": False, "landed": False, "cast_seen": True}
        elif phase == 9:
            if cur is None:
                cur = {"start": ms, "hooked": False, "landed": False, "cast_seen": False}
            cur["hooked"] = True
        elif phase == 11:
            if cur and cur["hooked"]:
                cur["landed"] = True
        else:
            close()
    if cur:
        close("landed" if cur["landed"] else "open")
    return [{"start": c["start"], "outcome": c["outcome"], "cast_seen": c["cast_seen"]} for c in out]


# ---------------------------------------------------------------- labels

def read_labels(path):
    """Owner labels: local_time,species,oz,source[,kind]. Only independent sources score."""
    out = []
    with open(path, newline="", encoding="utf-8") as f:
        for n, r in enumerate(csv.DictReader(f), 2):
            src = r["source"].strip()
            kind = (r.get("kind") or "unknown").strip() or "unknown"
            if kind not in KINDS:
                raise ValueError(f"{path}:{n}: kind {kind!r} not in {sorted(KINDS)}")
            out.append({"t": parse_clock(r["local_time"]), "species": r["species"].strip(),
                        "oz": int(r["oz"]) if r["oz"].strip() else None, "source": src,
                        "independent": src in INDEPENDENT,
                        "weight_independent": src in ("screenshot", "live confirmed") and bool(r["oz"].strip()),
                        "kind": kind, "line": n})
    return out


def attach_labels(landings, labels, species, window_ms=60000, early_ms=2000):
    """Match a label to the latest landing in [label - window_ms, label + early_ms].

    Labels carry whole seconds and a screenshot can be stamped just before the
    traced bone query, hence the small early allowance.

    Labels derived from traces or later entity matches are kept for audit but never
    become ground truth (leakage). A label matches at most one landing.
    """
    names = {v: k for k, v in species.items()}
    used = set()
    for lab in sorted(labels, key=lambda x: x["t"]):
        cands = [r for r in landings if r["origin"] == "trace" and r["t"] - early_ms <= lab["t"] <= r["t"] + window_ms]
        if len({r["session"] for r in cands}) > 1:
            lab["matched"] = None
            continue
        cands = [r for r in cands if r["id"] not in used]
        if not cands:
            lab["matched"] = None
            continue
        r = max(cands, key=lambda x: x["t"])
        used.add(r["id"])
        lab["matched"] = r["id"]
        r["label_source"] = lab["source"]
        r["kind"] = lab["kind"]
        if lab["independent"]:
            r["label_key"] = names.get(lab["species"])
            if lab["weight_independent"]:
                r["label_oz"] = lab["oz"]
        else:
            r["label_excluded"] = "label derived from trace or later match"
    return labels


def truth(r):
    """Ground truth key and its provenance, or (None, reason)."""
    if r.get("label_key"):
        return r["label_key"], "independent-label"
    if r["origin"] == "club":
        return r["key"], "detector"
    if r.get("key"):
        return r["key"], "trace-entity"
    return None, r.get("label_excluded") or "no identity before cap"


# ---------------------------------------------------------------- driver

def build(trace=(), club=(), phase=(), labels=None, breaks=(), species=None, cap=40):
    species = species or load_species()
    report = {"sources": {}}
    landings, events = [], []
    for kind, paths in (("trace", trace), ("club", club), ("phase", phase)):
        kept, dropped = dedupe(list(paths))
        report["sources"][kind] = {"kept": kept, "dropped": {k: list(v) for k, v in dropped.items()}}
        if kind == "trace":
            for i, p in enumerate(kept):
                ev = parse_trace(p, species, breaks, prefix=f"trace-{i}-")
                events.extend(ev)
                landings.extend(trace_landings(ev, species, cap))
        elif kind == "club":
            rows, dupes = club_landings(kept)
            report["sources"]["club"]["duplicate_landings"] = dupes
            landings.extend(rows)
        else:
            allc, per = [], {}
            for p in kept:
                c = casts(parse_phase(p))
                allc.extend(c)
                per[p] = {o: sum(1 for x in c if x["outcome"] == o) for o in ("landed", "hooked-lost", "failed", "open")}
            report["casts_by_file"] = per
            report["casts"] = {o: sum(1 for c in allc if c["outcome"] == o)
                               for o in ("landed", "hooked-lost", "failed", "open")}
            report["casts"]["total"] = len(allc)
    label_rows = attach_labels(landings, read_labels(labels), species) if labels else []
    report["labels"] = {
        "total": len(label_rows),
        "independent": sum(1 for l in label_rows if l["independent"]),
        "excluded_leakage": sum(1 for l in label_rows if not l["independent"]),
        "unmatched": sum(1 for l in label_rows if l.get("matched") is None),
    }
    for r in landings:
        key, prov = truth(r)
        r["truth"], r["truth_source"] = key, prov
        r.setdefault("kind", "unknown")
        if r["origin"] == "trace" and r.get("label_key") and r.get("key") and r["label_key"] != r["key"]:
            r["label_disagrees"] = True
    return events, landings, report


def main(argv=None):
    p = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    p.add_argument("out", type=Path)
    p.add_argument("--trace", nargs="*", default=[])
    p.add_argument("--club", nargs="*", default=[])
    p.add_argument("--phase", nargs="*", default=[])
    p.add_argument("--labels")
    p.add_argument("--break", dest="breaks", action="append", default=[],
                   help="HH:MM:SS session break in trace clocks (repeatable)")
    a = p.parse_args(argv)
    if a.out.exists():
        p.error(f"{a.out} exists; use a fresh destination")
    events, landings, report = build(a.trace, a.club, a.phase, a.labels,
                                     [parse_clock(b) for b in a.breaks])
    a.out.mkdir(parents=True)
    with (a.out / "timeline.jsonl").open("w") as f:
        for e in events:
            f.write(json.dumps(e) + "\n")
    with (a.out / "landings.jsonl").open("w") as f:
        for r in landings:
            f.write(json.dumps(r) + "\n")
    report["landings"] = {"trace": sum(r["origin"] == "trace" for r in landings),
                          "club": sum(r["origin"] == "club" for r in landings)}
    (a.out / "counts.json").write_text(json.dumps(report, indent=1) + "\n")
    print(json.dumps({k: v for k, v in report.items() if k != "sources"}, indent=1))
    return 0


if __name__ == "__main__":
    sys.exit(main())
