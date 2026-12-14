"""F02 · Offline analysis of read-only fight trial traces (F02 rows, or F04b rows without tension).

Every fight is one contiguous phase-9 block within one epoch and mode. Time zero is the
first hooked sample. The analysis never writes to the game and never infers a snap from a
generic loss: the rod flag marks a candidate for independent verification.
"""
import argparse
from collections import namedtuple
import json
import math
from pathlib import Path
import statistics

F02 = ("ms timer epoch mode phase flags rod active input speed line tension f94 f9c "
       "buttons lt rt lx ly rx ry").split()
F04B = "ms timer epoch mode phase flags rod active input speed coefficient line stick".split()
Sample = namedtuple("Sample", F02)

STRUGGLE_BIT = 8      # rod flag bit 3, struggle candidate (F04b)
BROKEN_BIT = 2        # rod flag bit 1, line broken (set by the script via the flag native)
BUTTON_X = 0x4000     # XInput X, the button-mode reel prompt in F04b
STICK_REEL = 16384    # conservative half-axis, as in F04b replay
STEER_DEAD = 8000
GAP_MS = 150
RELEASE_WINDOW_MS = 1000
RELEASE_MIN_MS = 600  # a pause, not the gap between two taps
TAP_MS = 400          # button mode: a press keeps reeling on for this long
SHAKE = 0.5           # vanilla tension shake threshold read by the probe


def _num(value, kind):
    if kind is float:
        x = float(value)
        return x
    return int(value)


def parse(lines):
    """Yield Samples, or None for a malformed row or a probe restart (a segment boundary)."""
    for line in lines:
        if " start ms," in line and ("F02 start" in line or "F04b start" in line):
            yield None
            continue
        for tag, names in (("F02 row ", F02), ("F04b row ", F04B)):
            if tag in line:
                break
        else:
            continue
        cells = line.split(tag, 1)[1].strip().split(",")
        if len(cells) != len(names):
            yield None
            continue
        try:
            raw = dict(zip(names, cells))
            floats = {"input", "speed", "line", "tension", "f94", "f9c", "coefficient"}
            values = {k: (_num(v, float) if k in floats else _num(v, int)) for k, v in raw.items()}
        except ValueError:
            yield None
            continue
        if tag == "F04b row ":
            values.update(tension=math.nan, f94=math.nan, f9c=math.nan, buttons=-1, lt=-1, rt=-1,
                          lx=0, ly=0, rx=0, ry=0)
            values.pop("coefficient"); values.pop("stick")
        yield Sample(**values)


def intent(s):
    """Instantaneous physical reel control from the pad, by raw hold-to-reel setting. None if unknown."""
    if s.buttons < 0:
        return None
    if s.mode == 1:
        return bool(s.buttons & BUTTON_X)
    if s.mode == 0:
        return math.hypot(s.rx, s.ry) >= STICK_REEL
    return None


def reeling(rows):
    """Physical reeling per row. Button mode is tapped, so a press within TAP_MS keeps it on."""
    out, last_press = [], None
    for s in rows:
        now = intent(s)
        if now is None:
            out.append(None)
            continue
        if s.mode == 1:
            if now:
                last_press = s.timer
            out.append(last_press is not None and s.timer - last_press <= TAP_MS)
        else:
            out.append(now)
    return out


def steer(s):
    if s.buttons < 0:
        return None
    return "left" if s.lx <= -STEER_DEAD else "right" if s.lx >= STEER_DEAD else "neutral"


def fights(samples):
    """Split into hooked blocks. Each keeps the exit phase and the first following sample."""
    fight = None
    for s in samples:
        if fight is not None:
            last = fight["rows"][-1]
            if s is None or s.epoch != last.epoch or s.mode != last.mode or s.ms <= last.ms:
                fight["exit"] = "interrupted"
                yield fight
                fight = None
            elif s.phase != 9:
                fight["exit"] = s.phase
                fight["after"] = s
                yield fight
                fight = None
                continue
            else:
                fight["rows"].append(s)
                continue
        if s is not None and s.phase == 9:
            fight = dict(rows=[s], exit=None, after=None)
    if fight is not None:
        fight["exit"] = "eof"
        yield fight


def finite(values):
    return [v for v in values if v is not None and math.isfinite(v)]


def _median(values):
    values = finite(values)
    return statistics.median(values) if values else None


def bursts(rows):
    """Runs of the struggle bit in ms from the hook, each with the following calm.

    pull is the median rod +0x94 inside the run, calm_pull the median in the calm after it.
    A run or calm cut by the end of the fight is incomplete and gives no length comparison.
    """
    t0, runs, start = rows[0].timer, [], 0
    for i in range(1, len(rows) + 1):
        if i == len(rows) or _bit(rows[i]) != _bit(rows[start]):
            runs.append((_bit(rows[start]), start, i))
            start = i
    out = []
    for k, (on, a, b) in enumerate(runs):
        if not on:
            continue
        end = rows[b].timer if b < len(rows) else rows[-1].timer
        burst = dict(onset_ms=rows[a].timer - t0, length_ms=end - rows[a].timer, complete=b < len(rows),
                     pull=_median(s.f94 for s in rows[a:b]), calm_ms=None, calm_pull=None)
        if k + 1 < len(runs):
            _, c, d = runs[k + 1]
            burst["calm_pull"] = _median(s.f94 for s in rows[c:d])
            if d < len(rows):
                burst["calm_ms"] = rows[d].timer - rows[c].timer
            # Tension decay after the struggle ends, regardless of reeling.
            zero = next((s.timer - rows[c].timer for s in rows[c:d] if s.tension <= 0), None)
            burst.update(tension_at_calm=rows[c].tension if math.isfinite(rows[c].tension) else None,
                         calm_zero_ms=zero)
        out.append(burst)
    return out


def _bit(s):
    return s.rod >= 0 and bool(s.rod & STRUGGLE_BIT)


def releases(rows):
    """Physical releases with positive tension, and the tension response while released.

    The release time is the last press (or stick sample) before at least RELEASE_MIN_MS without
    reeling. Report the drop, the time to half and to zero within RELEASE_WINDOW_MS. A gap inside
    the window excludes the edge instead of interpolating.
    """
    on = reeling(rows)
    out = []
    for i in range(1, len(rows)):
        if on[i - 1] is not True or on[i] is not False:
            continue
        # The physical release is the last reeling input before this row.
        j = i - 1
        if rows[j].mode == 1:
            while j > 0 and not intent(rows[j]):
                j -= 1
        start, base = rows[j], rows[j].tension
        if not math.isfinite(base) or base <= 0:
            continue
        stop = next((k for k in range(i, len(rows)) if on[k] is not False), len(rows))
        window = [s for s in rows[j:stop] if s.timer - start.timer <= RELEASE_WINDOW_MS]
        span = (rows[stop].timer if stop < len(rows) else rows[-1].timer) - start.timer
        gaps = any(not 0 < y.timer - x.timer <= GAP_MS or y.ms - x.ms > GAP_MS
                   for x, y in zip(window, window[1:]))
        missing = any(s.buttons < 0 or not math.isfinite(s.tension) for s in window)
        missing |= stop < len(rows) and on[stop] is None and span <= RELEASE_WINDOW_MS
        half = next((s.timer - start.timer for s in window if s.tension <= base / 2), None)
        zero = next((s.timer - start.timer for s in window if s.tension <= 0), None)
        out.append(dict(at_ms=start.timer - rows[0].timer, tension=base,
                        drop=base - min(s.tension for s in window), half_ms=half, zero_ms=zero, span_ms=span,
                        struggle=_bit(start),
                        excluded="gap" if gaps else "missing" if missing else "short" if span < RELEASE_MIN_MS else None))
    return out


def idle_struggle(rows):
    """Largest tension rise during struggle samples without physical reeling (expected near zero)."""
    on = reeling(rows)
    rises = [b.tension - a.tension for a, b, x, y in zip(rows, rows[1:], on, on[1:])
             if x is False and y is False and _bit(a) and _bit(b)
             and math.isfinite(a.tension) and math.isfinite(b.tension)]
    return dict(pairs=len(rises), max_rise=max(rises) if rises else None)


def break_cue(rows, after):
    """Classify the first broken-flag sample against the tension history before it."""
    seq = list(rows) + ([after] if after is not None else [])
    hit = next((i for i, s in enumerate(seq) if s.rod >= 0 and s.rod & BROKEN_BIT), None)
    if hit is None:
        return None
    before = [s for s in seq[:hit] if math.isfinite(s.tension)]
    if not before:
        return dict(at_ms=seq[hit].timer - rows[0].timer, kind="unknown-no-tension")
    if len(before) != hit or any(not 0 < y.timer - x.timer <= GAP_MS or y.ms - x.ms > GAP_MS
                                 for x, y in zip(before, seq[1:hit + 1])):
        return dict(at_ms=seq[hit].timer - rows[0].timer, kind="unknown-incomplete-history")
    peak = max(s.tension for s in before)
    last = before[-1].tension
    over, run = 0, 0
    for x, y in zip(before, before[1:]):
        if x.tension >= SHAKE:
            over += y.timer - x.timer
    for x in reversed(before):
        if x.tension < 0.99 * peak:
            break
        run = before[-1].timer - x.timer
    if peak < SHAKE:
        kind = "peak-below-shake"
    elif last >= 0.99 * peak and run < 100:
        kind = "brief-peak"
    else:
        kind = "other-elevated"
    return dict(at_ms=seq[hit].timer - rows[0].timer, kind=kind, peak=peak, last=last,
                over_shake_ms=over, at_peak_ms=run)


def summarize(fight, index):
    rows = fight["rows"]
    tension = finite(s.tension for s in rows)
    gaps = sum(1 for x, y in zip(rows, rows[1:]) if y.ms - x.ms > GAP_MS or not 0 < y.timer - x.timer <= GAP_MS)
    exit_phase = fight["exit"]
    cue = break_cue(rows, fight.get("after"))
    outcome = ("break-candidate" if cue else "landed-presentation" if exit_phase == 11 else
               "interrupted" if exit_phase in ("interrupted", "eof") else "loss-unknown")
    on = reeling(rows)
    known = [x for x in on if x is not None]
    return dict(fight=index, mode=rows[0].mode, epoch=rows[0].epoch, samples=len(rows),
                duration_ms=rows[-1].timer - rows[0].timer, gaps=gaps, exit=exit_phase, outcome=outcome,
                line_start=rows[0].line, line_end=rows[-1].line,
                tension_samples=len(tension), tension_max=max(tension) if tension else None,
                pad=len(known) == len(rows), reel_fraction=(sum(known) / len(known)) if known else None,
                steering={k: sum(1 for s in rows if steer(s) == k) for k in ("left", "right", "neutral")},
                bursts=bursts(rows), releases=releases(rows), idle_struggle=idle_struggle(rows),
                break_cue=cue)


def _ratio(a, b):
    return round(a / b, 4) if a is not None and b else None


def compare(results):
    """Tension (fast release) versus a persistence candidate (later bursts), across fights."""
    usable = [f for f in results if not f["gaps"]]
    rel = [r for f in usable for r in f["releases"] if r["excluded"] is None]
    pull_ratios = [_ratio(y["pull"], x["pull"]) for f in usable for x, y in zip(f["bursts"], f["bursts"][1:])]
    calm_ratios = [_ratio(b["calm_pull"], b["pull"]) for f in usable for b in f["bursts"] if b["calm_pull"] is not None]
    by_index = {}
    for f in usable:
        for i, b in enumerate(f["bursts"]):
            entry = by_index.setdefault(i, dict(length_ms=[], calm_ms=[], onset_ms=[]))
            entry["onset_ms"].append(b["onset_ms"])
            if b["complete"]:
                entry["length_ms"].append(b["length_ms"])
            if b["calm_ms"] is not None:
                entry["calm_ms"].append(b["calm_ms"])
    tensions = [f["tension_max"] for f in usable if f["tension_max"] is not None]
    idle = [f["idle_struggle"]["max_rise"] for f in usable if f["idle_struggle"]["max_rise"] is not None]
    calm_zero = [b["calm_zero_ms"] for f in usable for b in f["bursts"]
                 if b.get("tension_at_calm") and b.get("calm_zero_ms") is not None]
    return dict(
        fights=len(results), without_gaps=len(usable),
        outcomes={o: sum(1 for f in results if f["outcome"] == o) for o in sorted({f["outcome"] for f in results})},
        tension_max=max(tensions) if tensions else None, tension_over_shake=sum(1 for t in tensions if t >= SHAKE),
        idle_struggle_max_rise=max(idle) if idle else None,
        releases=len(rel), release_half_ms=sorted(r["half_ms"] for r in rel if r["half_ms"] is not None),
        release_zero_ms=sorted(r["zero_ms"] for r in rel if r["zero_ms"] is not None),
        release_unresolved=sum(1 for r in rel if r["half_ms"] is None),
        excluded_releases=sum(1 for f in usable for r in f["releases"] if r["excluded"]),
        calm_zero_ms=sorted(calm_zero),
        pull_ratios=[r for r in pull_ratios if r is not None], calm_ratios=[r for r in calm_ratios if r is not None],
        by_burst=by_index, breaks=[f["break_cue"] for f in results if f["break_cue"]])


def analyze(lines):
    results = [summarize(f, i) for i, f in enumerate(fights(parse(lines)))]
    return results, compare(results)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("logs", nargs="+", type=Path, help="private ViceHook logs, one session each")
    parser.add_argument("--output", type=Path, help="new directory for fights.jsonl and summary.json")
    args = parser.parse_args()
    report = {}
    all_results = []
    for path in args.logs:
        with path.open(errors="replace") as handle:
            results, summary = analyze(handle)
        session = path.stem
        for r in results:
            r["session"] = session
        all_results += results
        report[session] = summary
    report["pooled"] = compare(all_results)
    if args.output:
        args.output.mkdir()
        with (args.output / "fights.jsonl").open("w") as out:
            for r in all_results:
                print(json.dumps(r), file=out)
        (args.output / "summary.json").write_text(json.dumps(report, indent=2) + "\n")
    print(json.dumps(report, indent=1))
