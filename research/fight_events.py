"""Normalize annotated cast timelines or audit a private F04b recording offline."""
import argparse
from collections import Counter
import csv
import json
from pathlib import Path
import sys

from fights import FIELDS

# A deliberate action is a state change. Getter direction is independent evidence.
LABELS = {
    "bite": {""}, "struggle": {""}, "calm": {""}, "boat": {""},
    "steer": {"left", "right", "neutral", "unknown"},
    "reel": {"on", "off", "unknown"},
    "end": {"landed", "snap", "escape", "loss", "cancel", "interrupted", "no-bite"},
}
WINDOW_MS = 2000
REACTION_MS = 250


def response(events, start, stop):
    """Require reeling into the cue, then a sustained response until stop."""
    before = [v for t, k, v in events if k == "reel" and t < start]
    if not before or before[-1] != "on":
        return None
    state = "on"
    for t, kind, value in events:
        if kind != "reel" or not start <= t < stop or value == state:
            continue
        if value != "off" or t - start > REACTION_MS:
            return None
        state = value
    return "pause" if state == "off" else "reel"


def normalize(cast):
    events = cast["events"]
    reasons = []
    bursts = []
    bite = end = boat = None
    outcome = None
    previous = -1
    for event in events:
        if not isinstance(event, (list, tuple)) or len(event) != 3:
            return None, dict(cast, bursts=bursts, exclusions=["invalid-event"])
        t, kind, value = event
        if type(t) is not int or t < 0 or t < previous or end is not None:
            return None, dict(cast, bursts=bursts, exclusions=["invalid-timeline"])
        previous = t
        if kind == "boundary" and value in ("interruption", "eof"):
            reasons.append("interrupted")
        elif kind == "gap":
            reasons.append("gap")
        elif kind in ("phase", "direction", "rod-bit3", "boundary"):
            continue  # Observations never supply missing annotations.
        elif not isinstance(kind, str) or kind not in LABELS or not isinstance(value, str) or value not in LABELS[kind]:
            reasons.append("unknown-event")
        elif kind == "bite":
            if bite is not None:
                reasons.append("duplicate-bite")
            bite = t
        elif kind == "boat":
            boat = t
        elif kind == "struggle":
            if bite is None or t < bite or (bursts and bursts[-1]["calm_ms"] is None):
                reasons.append("unpaired-struggle")
            bursts.append(dict(struggle_ms=t, calm_ms=None))
        elif kind == "calm":
            if not bursts or bursts[-1]["calm_ms"] is not None or t <= bursts[-1]["struggle_ms"]:
                reasons.append("unpaired-calm")
            else:
                bursts[-1]["calm_ms"] = t
        elif kind == "end":
            end, outcome = t, value
        elif kind == "reel" and value == "unknown":
            reasons.append("unknown-reel")

    if cast.get("source") == "F04b":
        hooked = any(k == "phase" and v == 9 for _, k, v in events)
        reasons.append("unlabelled-fight" if hooked else "no-observed-hook")
    if cast.get("source") not in ("manual", "synthetic"):
        reasons.append("unannotated")
    if any(not isinstance(cast.get(k), str) or not cast[k].strip() for k in ("spot", "lure", "mode")):
        reasons.append("missing-context")
    if bite is None:
        reasons.append("no-bite" if outcome == "no-bite" else "missing-bite")
    if outcome is None:
        reasons.append("missing-end")
    elif outcome in ("interrupted", "no-bite"):
        reasons.append(outcome)
    elif outcome == "loss":
        outcome = "obstruction" if boat is not None and bite is not None and boat >= bite else "unknown"
    if not bursts:
        reasons.append("missing-struggle")
    if not any(k == "reel" for _, k, _ in events):
        reasons.append("missing-reel")
    if not any(k == "steer" for _, k, _ in events):
        reasons.append("missing-steering")

    for burst in bursts:
        start = burst["struggle_ms"]
        stop = min(start + WINDOW_MS, burst["calm_ms"] or start + WINDOW_MS,
                   end if end is not None else start)
        continuous = stop > start and "gap" not in reasons and "interrupted" not in reasons
        burst["response"] = response(events, start, stop) if continuous else None
        steering = [(t, v) for t, k, v in events if k == "steer" and t < stop]
        initial = [v for t, v in steering if t <= start]
        burst["steering_known"] = bool(initial and initial[-1] != "unknown" and
                                       all(v != "unknown" for t, v in steering if t > start))
    if bursts:
        first = bursts[0]
        if not first["response"]:
            reasons.append("unclear-response")
        if not first["steering_known"]:
            reasons.append("unclear-steering")
    audit = dict(cast, bursts=bursts, exclusions=sorted(set(reasons)))
    if reasons:
        return None, audit
    row = {key: cast[key] for key in FIELDS[:4]}
    row.update(response=first["response"], struggle_ms=first["struggle_ms"],
               calm_ms=first["calm_ms"], end_ms=end, outcome=outcome)
    return row, audit


def f04b(lines):
    """Keep one segment per observed lure entry, including returns without a fight."""
    root = Path(__file__).resolve().parents[1]
    sys.path[:0] = [str(root / "capabilities/reeling"), str(root)]
    try:
        from capabilities.reeling.replay import rows, signal
    finally:
        del sys.path[:2]

    segment = last = None
    number = 0
    for sample in rows(lines):
        if segment:
            events = segment["events"]
            if not sample or sample.epoch != last.epoch or sample.mode != last.mode or sample.ms <= last.ms:
                events.append([last.ms - origin, "boundary", "interruption"])
                yield segment
                segment = last = None
            else:
                t = sample.ms - origin
                wall, game = sample.ms - last.ms, sample.timer - last.timer
                if wall > 150 or not 0 < game <= 150:
                    events.append([t, "gap", [wall, game]])
                if sample.phase not in (8, 9) or (last.phase == 9 and sample.phase == 8):
                    events.append([t, "boundary", sample.phase])
                    yield segment
                    segment = None
        if not sample or sample.phase not in (8, 9):
            continue
        if not segment:
            number += 1
            origin = sample.ms
            segment = dict(cast=f"segment-{number}", source="F04b", mode=str(sample.mode),
                           origin_ms=origin,
                           epoch=sample.epoch, events=[])
            last = None
        events = segment["events"]
        t = sample.ms - origin
        if not last or last.phase != sample.phase:
            events.append([t, "phase", sample.phase])
        if sample.phase == 9:
            # F04b's "break" is a bit test, never a confirmed outcome.
            direction = signal(sample, check_pad=False)
            events.append([t, "direction", "break-bit" if direction == "break" else direction])
            bit = None if sample.rod < 0 else bool(sample.rod & 8)
            if not last or last.phase != 9 or bit != previous_bit:
                events.append([t, "rod-bit3", bit])
            previous_bit = bit
        last = sample
    if segment:
        segment["events"].append([last.ms - origin, "boundary", "eof"])
        yield segment


def export(casts, output, audit):
    writer = csv.DictWriter(output, fieldnames=FIELDS)
    writer.writeheader()
    seen = set()
    excluded = 0
    reasons = Counter()
    for cast in casts:
        name = cast["cast"]
        if not isinstance(name, str) or not name.strip() or name in seen:
            raise ValueError("missing or duplicate cast ID")
        seen.add(name)
        row, record = normalize(cast)
        print(json.dumps(record), file=audit)
        if row:
            writer.writerow(row)
        else:
            excluded += 1
            reasons.update(record["exclusions"])
    return dict(eligible=len(seen) - excluded, excluded=excluded, reasons=dict(reasons))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("input", type=argparse.FileType("r"))
    parser.add_argument("output", type=Path, help="new directory for CSV and audit")
    parser.add_argument("--f04b", action="store_true")
    args = parser.parse_args()
    casts = f04b(args.input) if args.f04b else map(json.loads, args.input)
    args.output.mkdir()
    with (args.output / "fights.csv").open("w", newline="") as out, (args.output / "audit.jsonl").open("w") as log:
        counts = export(casts, out, log)
    (args.output / "counts.json").write_text(json.dumps(counts, indent=2) + "\n")
    print(json.dumps(counts))
