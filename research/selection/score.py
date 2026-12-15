"""F03 scorer: timestamped species and weight predictions on held-out sessions.

Each landing is predicted from information strictly before cutoff = landing - margin.
Training data comes only from other sessions (leave one session out). A prediction
is scored against the landing's ground truth (independent label, detector, or the
trace entity at the reveal) and never against a later label used as a feature.

    python3 research/selection/score.py OUT_FROM_TIMELINE [--margin-ms 1000]
"""
import argparse
import json
import statistics
import sys
from collections import Counter
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import timeline  # noqa: E402

PREDICTORS = ("prior", "recent", "majority")


def train(landings, held_out):
    rows = [r for r in landings if r["session"] != held_out and r["truth"]]
    counts = Counter(r["truth"] for r in rows)
    weights = {}
    for r in rows:
        oz = r.get("label_oz")
        if oz is None and r.get("lb") is not None:
            oz = r["lb"] * 16
        if oz is not None:
            weights.setdefault(r["truth"], []).append(oz)
    return counts, {k: statistics.median(v) for k, v in weights.items()}


def predict(name, landing, events, counts, cutoff):
    """Return (key, emitted_at) using only events before cutoff, or (None, None)."""
    if name == "prior":
        if not counts:
            return None, None
        top = max(sorted(counts), key=counts.get)
        return top, None  # known before the session starts
    if landing["origin"] != "trace":
        return None, None
    seen = timeline.sightings(events, landing, cutoff)
    if not seen:
        return None, None
    if name == "recent":
        e = seen[-1]
        return e["key"], e["t"]
    tally = Counter(e["key"] for e in seen)
    best = max(sorted(tally), key=lambda k: (tally[k], max(e["t"] for e in seen if e["key"] == k)))
    return best, max(e["t"] for e in seen)


def score(events, landings, margin_ms=1000):
    if type(margin_ms) is not int or margin_ms < 0:
        raise ValueError("margin_ms must be a nonnegative integer")
    sessions = sorted({r["session"] for r in landings})
    rows = []
    for held in sessions:
        counts, med = train(landings, held)
        for r in (x for x in landings if x["session"] == held):
            cutoff = (r["t"] - margin_ms) if r["t"] is not None else None
            row = {"id": r["id"], "session": held, "origin": r["origin"], "kind": r.get("kind", "unknown"),
                   "truth": r["truth"], "truth_source": r["truth_source"],
                   "capped_before": r.get("capped_before"), "logged_before": r.get("logged_before")}
            for name in PREDICTORS:
                key, at = predict(name, r, events, counts, cutoff) if cutoff is not None else (None, None)
                if at is not None and at >= cutoff:
                    raise AssertionError(f"{name} used an event at or after cutoff for {r['id']}")
                row[name] = key
                row[f"{name}_lead_ms"] = (r["t"] - at) if at is not None else None
                row[f"{name}_hit"] = (key == r["truth"]) if key and r["truth"] else None
                truth_oz = r.get("label_oz")
                if truth_oz is None and r.get("lb") is not None:
                    truth_oz = r["lb"] * 16
                if key in med and truth_oz is not None:
                    row[f"{name}_oz_error"] = abs(med[key] - truth_oz)
            if r.get("first_seen") is not None:
                # Retrospective: needs the landing to know which entity was hooked. Not a prediction.
                row["oracle_identity_lead_ms"] = r["t"] - r["first_seen"]
            if r.get("weight_lead_ms") is not None:
                row["weight_lead_ms"] = r["weight_lead_ms"]
            rows.append(row)
    return rows


def summarise(rows, chance=None):
    out = {}
    scored = [r for r in rows if r["truth"]]
    out["landings"] = len(rows)
    out["with_truth"] = len(scored)
    out["excluded"] = Counter(r["truth_source"] for r in rows if not r["truth"])
    out["truth_sources"] = Counter(r["truth_source"] for r in scored)
    out["kinds"] = Counter(r["kind"] for r in scored)
    for name in PREDICTORS:
        emitted = [r for r in scored if r[name]]
        hits = [r for r in emitted if r[f"{name}_hit"]]
        errs = [r[f"{name}_oz_error"] for r in emitted if f"{name}_oz_error" in r]
        leads = [r[f"{name}_lead_ms"] for r in emitted if r[f"{name}_lead_ms"] is not None]
        out[name] = {
            "coverage": f"{len(emitted)}/{len(scored)}",
            "correct": f"{len(hits)}/{len(emitted)}",
            "misses": len(emitted) - len(hits),
            "no_prediction": len(scored) - len(emitted),
            "by_kind": {k: f"{sum(1 for r in emitted if r['kind'] == k and r[name + '_hit'])}/"
                           f"{sum(1 for r in emitted if r['kind'] == k)}" for k in sorted({r['kind'] for r in emitted})},
            "median_lead_ms": statistics.median(leads) if leads else None,
            "median_oz_error": round(statistics.median(errs), 1) if errs else None,
        }
    trace = [r for r in scored if r["origin"] == "trace"]
    out["trace_only"] = {name: f"{sum(1 for r in trace if r[name + '_hit'])}/{sum(1 for r in trace if r[name])}"
                         for name in PREDICTORS}
    oracle = [r["oracle_identity_lead_ms"] for r in rows if "oracle_identity_lead_ms" in r]
    out["oracle_identity_lead_ms"] = {"n": len(oracle), "median": statistics.median(oracle) if oracle else None,
                                      "note": "retrospective; requires the landing to pick the entity"}
    wl = [r["weight_lead_ms"] for r in rows if "weight_lead_ms" in r]
    out["weight_first_seen_before_landing_ms"] = {"n": len(wl), "max": max(wl) if wl else None}
    if chance is not None:
        out["chance"] = chance
    return out


def distributions(landings):
    """Observed frequency and weight per species. Not rarity."""
    by = {}
    for r in landings:
        if not r["truth"]:
            continue
        oz = r.get("label_oz")
        if oz is None and r.get("lb") is not None:
            oz = r["lb"] * 16
        d = by.setdefault(r["truth"], {"n": 0, "sessions": set(), "oz": []})
        d["n"] += 1
        d["sessions"].add(r["session"])
        if oz is not None:
            d["oz"].append(oz)
    out = {}
    for k, d in sorted(by.items(), key=lambda kv: -kv[1]["n"]):
        oz = sorted(d["oz"])
        q = statistics.quantiles(oz, n=10, method="inclusive") if len(oz) >= 2 else None
        out[k] = {"n": d["n"], "sessions": len(d["sessions"]), "weighed": len(oz),
                  "p10_oz": round(q[0], 1) if q else None,
                  "p50_oz": round(statistics.median(oz), 1) if oz else None,
                  "p90_oz": round(q[-1], 1) if q else None}
    return out


def main(argv=None):
    p = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    p.add_argument("dir", type=Path, help="timeline output directory")
    p.add_argument("--margin-ms", type=int, default=1000)
    a = p.parse_args(argv)
    if a.margin_ms < 0:
        p.error("--margin-ms must be nonnegative")
    events = [json.loads(x) for x in (a.dir / "timeline.jsonl").read_text().splitlines()]
    landings = [json.loads(x) for x in (a.dir / "landings.jsonl").read_text().splitlines()]
    rows = score(events, landings, a.margin_ms)
    with (a.dir / f"scores-{a.margin_ms}.jsonl").open("w") as f:
        for r in rows:
            f.write(json.dumps(r) + "\n")
    result = {"margin_ms": a.margin_ms, "summary": summarise(rows), "distributions": distributions(landings)}
    (a.dir / f"summary-{a.margin_ms}.json").write_text(json.dumps(result, indent=1, default=list) + "\n")
    print(json.dumps(result, indent=1, default=list))
    return 0


if __name__ == "__main__":
    sys.exit(main())
