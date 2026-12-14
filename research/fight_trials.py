"""F02 · Offline analysis of read-only fight trial traces (F02 rows, or F04b rows without tension).

Every fight is one contiguous phase-9 block within one epoch and mode. Time zero is the
first hooked sample. The analysis never writes to the game and never infers a snap from a
generic loss: a break requires the rod's line-broken flag.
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
    """Physical reel intent from the pad, by raw hold-to-reel setting. None if unknown."""
    if s.buttons < 0:
        return None
    if s.mode == 1:
        return bool(s.buttons & BUTTON_X)
    if s.mode == 0:
        return math.hypot(s.rx, s.ry) >= STICK_REEL
    return None


def steer(s):
    if s.buttons < 0:
        return None
    return "left" if s.lx <= -STEER_DEAD else "right" if s.lx >= STEER_DEAD else "neutral"


def fights(samples):
    """Split into hooked blocks. Each keeps the exit phase and any following rod samples."""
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


def bursts(rows):
    """Contiguous runs of the struggle bit, in ms from the hook, with truncation marked."""
    t0, out, start = rows[0].timer, [], None
    for s in rows:
        on = s.rod >= 0 and bool(s.rod & STRUGGLE_BIT)
        if on and start is None:
            start = s
        elif not on and start is not None:
            out.append(dict(onset_ms=start.timer - t0, length_ms=s.timer - start.timer, complete=True))
            start = None
    if start is not None:
        out.append(dict(onset_ms=start.timer - t0, length_ms=rows[-1].timer - start.timer, complete=False))
    return out


def finite(values):
    return [v for v in values if v is not None and math.isfinite(v)]


def releases(rows):
    """Physical release edges during the fight, with the tension response over the next second.

    A tension signal should fall quickly after release. Report the drop and the time until the
    tension first falls below half of its value at release. Edges with a gap inside the window
    are excluded instead of interpolated.
    """
    out = []
    for i in range(1, len(rows)):
        a, b = intent(rows[i - 1]), intent(rows[i])
        if a is not True or b is not False or not math.isfinite(rows[i].tension):
            continue
        start, base = rows[i], rows[i].tension
        window = [s for s in rows[i:] if s.timer - start.timer <= RELEASE_WINDOW_MS]
        gaps = any(y.timer - x.timer > GAP_MS or y.ms - x.ms > GAP_MS for x, y in zip(window, window[1:]))
        resumed = any(intent(s) for s in window)
        half = next((s.timer - start.timer for s in window if s.tension <= base / 2), None) if base > 0 else None
        out.append(dict(at_ms=start.timer - rows[0].timer, tension=base,
                        drop=base - min(s.tension for s in window), half_ms=half,
                        struggle=bool(start.rod >= 0 and start.rod & STRUGGLE_BIT),
                        excluded="gap" if gaps else "resumed" if resumed else None))
    return out


def break_cue(rows, after):
    """Classify the first broken-flag sample against the tension history before it."""
    seq = list(rows) + ([after] if after is not None else [])
    hit = next((i for i, s in enumerate(seq) if s.rod >= 0 and s.rod & BROKEN_BIT), None)
    if hit is None:
        return None
    before = [s for s in seq[:hit] if math.isfinite(s.tension)]
    if not before:
        return dict(at_ms=seq[hit].timer - rows[0].timer, kind="unknown-no-tension")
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
        kind = "separate"          # no elevated tension: collision, snag or another rule
    elif last >= 0.99 * peak and run < 100:
        kind = "threshold"         # broke on reaching the peak
    else:
        kind = "accumulated"       # sustained or repeated overload before the break
    return dict(at_ms=seq[hit].timer - rows[0].timer, kind=kind, peak=peak, last=last,
                over_shake_ms=over, at_peak_ms=run)


def summarize(fight, index):
    rows = fight["rows"]
    tension = finite(s.tension for s in rows)
    gaps = sum(1 for x, y in zip(rows, rows[1:]) if y.ms - x.ms > GAP_MS or not 0 < y.timer - x.timer <= GAP_MS)
    b = bursts(rows)
    for burst in b:
        lo, hi = burst["onset_ms"], burst["onset_ms"] + burst["length_ms"]
        inside = [s for s in rows if lo <= s.timer - rows[0].timer < hi]
        t = finite(s.tension for s in inside)
        i = [intent(s) for s in inside]
        burst.update(peak_tension=max(t) if t else None, mean_tension=statistics.fmean(t) if t else None,
                     reel_fraction=(sum(1 for x in i if x) / len(i)) if inside and None not in i else None)
    exit_phase = fight["exit"]
    cue = break_cue(rows, fight.get("after"))
    outcome = ("snap" if cue else "landed-presentation" if exit_phase == 11 else
               "interrupted" if exit_phase in ("interrupted", "eof") else "loss-unknown")
    steering = {k: sum(1 for s in rows if steer(s) == k) for k in ("left", "right", "neutral")}
    return dict(fight=index, mode=rows[0].mode, epoch=rows[0].epoch, samples=len(rows),
                duration_ms=rows[-1].timer - rows[0].timer, gaps=gaps, exit=exit_phase, outcome=outcome,
                line_start=rows[0].line, line_end=rows[-1].line,
                tension_samples=len(tension), tension_max=max(tension) if tension else None,
                f94=sorted(set(finite(s.f94 for s in rows)))[:4], f9c=sorted(set(finite(s.f9c for s in rows)))[:4],
                pad=all(s.buttons >= 0 for s in rows), steering=steering,
                bursts=b, releases=releases(rows), break_cue=cue)


def compare(results):
    """Tension (fast release) versus a persistence candidate (later bursts), across fights."""
    rel = [r for f in results for r in f["releases"] if r["excluded"] is None and r["tension"] > 0]
    fast = [r for r in rel if r["half_ms"] is not None and r["half_ms"] <= 500]
    complete = [(f["fight"], i, b["length_ms"], b["peak_tension"]) for f in results
                for i, b in enumerate(f["bursts"]) if b["complete"]]
    later = [c for c in complete if c[1] > 0]
    first = [c for c in complete if c[1] == 0]
    onsets = [b["onset_ms"] for f in results for b in f["bursts"][1:]]
    spacing = [y["onset_ms"] - x["onset_ms"] for f in results for x, y in zip(f["bursts"], f["bursts"][1:])]
    return dict(
        fights=len(results), eligible=sum(1 for f in results if not f["gaps"]),
        release_edges=len(rel), release_fast_half=len(fast),
        release_half_ms_median=statistics.median([r["half_ms"] for r in fast]) if fast else None,
        excluded_releases=sum(1 for f in results for r in f["releases"] if r["excluded"]),
        complete_bursts=len(complete), first_burst_ms=[c[2] for c in first], later_burst_ms=[c[2] for c in later],
        burst_spacing_ms=spacing, later_onsets_ms=onsets,
        breaks=[f["break_cue"] for f in results if f["break_cue"]],
        outcomes={o: sum(1 for f in results if f["outcome"] == o) for o in {f["outcome"] for f in results}})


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
