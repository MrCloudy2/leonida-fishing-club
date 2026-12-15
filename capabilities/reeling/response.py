"""F04c · Join physical reel input with processed reel input and line response, offline.

Reads private ViceHook logs from the read-only F02 probe (full pad) and the F04b probe
(right-stick magnitude only). No game access, no writes, no scaling, no projection.

Every time is the game timer of a script tick. A physical edge first seen at row i happened
somewhere in (t[i-1], t[i]]. A response first seen at row j happened in (t[j-1], t[j]].
Every lag is therefore reported as bounds, never as a point. A wall or game gap above GAP_MS,
an unknown pad, a probe restart or a mode, epoch or phase change ends a measurement instead of
being interpolated.
"""
import argparse
from collections import Counter, defaultdict
from dataclasses import dataclass
import json
import math
from pathlib import Path
import statistics

F02 = ("ms timer epoch mode phase flags rod active input speed line tension f94 f9c "
       "buttons lt rt lx ly rx ry").split()
F04B = "ms timer epoch mode phase flags rod active input speed coefficient line stick".split()
FLOATS = {"input", "speed", "line", "tension", "f94", "f9c", "coefficient"}

BUTTON_X = 0x4000     # XInput X, the button-mode reel prompt
DEFLECTED = 16384     # half axis, the F04b replay threshold. Not a measured game dead zone.
NEUTRAL = 8000        # stick below this is neutral. Between the two is "partial".
GAP_MS = 150
STEADY_MS = 2000      # neutral for at least this long since the last physical input
ONSET_MS = 250        # a processed onset must follow a physical edge within this bound
ROTATE_DEG = 5.0      # minimum angle change per tick for rotation, both endpoints deflected
LINE_EPS = 1e-3
STRUGGLE = 8          # rod flag bit 3, struggle candidate
HOOKED = 9


@dataclass(frozen=True)
class Row:
    source: str
    ms: int
    timer: int
    epoch: int
    mode: int
    phase: int
    flags: int
    rod: int
    active: int
    input: float
    line: float
    tension: float
    buttons: int          # -1 when the pad was not read or not logged
    stick: float          # right-stick magnitude, NaN when unknown
    rx: int | None = None  # full vector only from F02 rows
    ry: int | None = None


def parse(lines):
    """Yield Rows, or None at a probe start, stop, fault or malformed row (a hard boundary)."""
    for text in lines:
        for tag, names, source in (("F02 row ", F02, "F02"), ("F04b row ", F04B, "F04b")):
            if tag in text:
                break
        else:
            if "F02 " in text or "F04b " in text:
                yield None
            continue
        cells = text.split(tag, 1)[1].strip().split(",")
        if len(cells) != len(names):
            yield None
            continue
        try:
            v = {k: float(c) if k in FLOATS else int(c) for k, c in zip(names, cells)}
        except ValueError:
            yield None
            continue
        if source == "F02":
            pad = v["buttons"] >= 0
            yield Row(source, v["ms"], v["timer"], v["epoch"], v["mode"], v["phase"], v["flags"], v["rod"],
                      v["active"], v["input"], v["line"], v["tension"], v["buttons"],
                      math.hypot(v["rx"], v["ry"]) if pad else math.nan,
                      v["rx"] if pad else None, v["ry"] if pad else None)
        else:
            yield Row(source, v["ms"], v["timer"], v["epoch"], v["mode"], v["phase"], v["flags"], v["rod"],
                      v["active"], v["input"], v["line"], math.nan, -1,
                      float(v["stick"]) if v["stick"] >= 0 else math.nan)


def physical(r):
    """'active', 'neutral', 'partial' or None (unknown). Button mode needs logged buttons."""
    if r.mode == 1:
        if r.buttons < 0:
            return None
        return "active" if r.buttons & BUTTON_X else "neutral"
    if r.mode == 0:
        if not math.isfinite(r.stick):
            return None
        return "active" if r.stick >= DEFLECTED else "neutral" if r.stick < NEUTRAL else "partial"
    return None


def rotation(a, b):
    """Signed degrees between two deflected right-stick vectors, or None if not measurable.

    Negative is clockwise with XInput axes (y up).
    """
    if a is None or None in (a.rx, a.ry, b.rx, b.ry) or physical(a) != "active" or physical(b) != "active":
        return None
    d = math.degrees(math.atan2(b.ry, b.rx) - math.atan2(a.ry, a.rx))
    return (d + 180) % 360 - 180


def control(prev, r):
    """Physical reel control for the row, using the previous row for stick rotation.

    Button mode and stick magnitude without vectors use physical(). With F02 stick vectors a
    deflected stick only counts as 'active' while it turns by at least ROTATE_DEG per tick. A
    deflected stick held still is 'held': a physical action that is neither reel input nor
    neutral, so time since the last input becomes unknown, as for 'partial'.
    """
    p = physical(r)
    if r.mode != 0 or r.rx is None or p != "active":
        return p
    d = rotation(prev, r)
    if d is None:
        return "partial"
    return "active" if abs(d) >= ROTATE_DEG else "held"


def processed(r):
    """Getter class from the processed reel input: inward, outward, zero or None."""
    if r.active not in (0, 1) or not math.isfinite(r.input):
        return None
    if r.active == 1 and r.flags == 1 and r.input > 0:
        return "inward"
    if r.active == 1 and r.flags == 2 and r.input < 0:
        return "outward"
    if r.input == 0:
        return "zero"
    return None


def joined(a, b):
    """True if two rows are consecutive observations of the same task without a gap."""
    return (a is not None and b is not None and a.source == b.source and a.epoch == b.epoch and a.mode == b.mode and a.epoch > 0
            and 0 < b.ms - a.ms <= GAP_MS and 0 < b.timer - a.timer <= GAP_MS)


def struggle(r):
    return r.rod >= 0 and bool(r.rod & STRUGGLE)


def segments(rows):
    """Contiguous runs of joined rows (any phase). Each run is one epoch and mode."""
    run = []
    for r in rows:
        if run and not joined(run[-1], r):
            yield run
            run = []
        if r is not None and r.epoch > 0:
            run.append(r)
    if run:
        yield run


def annotate(run):
    """Per row: time since the last physical input in this run, as (lo, hi) bounds or None.

    The last input was seen at t_a and the first neutral row after it at t_n, so the release
    happened in (t_a, t_n]. since = (t - t_n, t - t_a). A run that has not yet shown any physical
    input has since None and never_input True. An unknown or partial pad makes since unknown
    until the next active row.
    """
    out, last_active, first_neutral, known = [], None, None, True
    for k, r in enumerate(run):
        p = control(run[k - 1] if k else None, r)
        if p == "active":
            last_active, first_neutral, known = r.timer, None, True
        elif p == "neutral":
            if last_active is not None and first_neutral is None:
                first_neutral = r.timer
        else:
            known = False
        if p != "neutral" or not known:
            since = None
        elif last_active is None:
            since = None
        else:
            since = (r.timer - first_neutral, r.timer - last_active)
        out.append(dict(phys=p, since=since, never=p == "neutral" and known and last_active is None))
    return out


def window(info):
    """'input', 'tail', 'steady', 'straddle', 'never' or 'unknown' for one annotated row."""
    p = info["phys"]
    if p == "active":
        return "input"
    if p != "neutral":
        return "unknown"
    if info["never"]:
        return "never"
    if info["since"] is None:
        return "unknown"
    lo, hi = info["since"]
    return "steady" if lo >= STEADY_MS else "tail" if hi < STEADY_MS else "straddle"


def _bounds(rows, i, j):
    """Lag bounds between an edge first seen at row i and a response first seen at row j."""
    lo = max(0, rows[j - 1].timer - rows[i].timer) if j > i else 0
    return lo, rows[j].timer - rows[i - 1].timer


def fight_events(run, ann, start, stop):
    """Onsets and releases inside hooked rows run[start:stop] (the run supplies context)."""
    onsets, releases, uncoupled, misses, rises = [], [], [], 0, 0
    for i in range(max(start, 1), stop):
        a, b = run[i - 1], run[i]
        pa, pb = ann[i - 1]["phys"], ann[i]["phys"]
        ga, gb = processed(a), processed(b)
        # Processed onset: zero to nonzero. Unexplained only if the player is known hands-off at
        # both rows. A held or entering stick is a physical action whose rotation is unmeasured.
        if ga == "zero" and gb in ("inward", "outward") and pa != "active" and pb != "active":
            kind = "uncoupled" if pa == pb == "neutral" else "unmeasured"
            uncoupled.append(dict(at=b.timer, phys=(pa, pb), value=b.input, struggle=struggle(b), kind=kind))
        # Processed magnitude rising while the player is known neutral beyond the onset bound.
        # A rise within ONSET_MS of the last input is the same latency accepted for onsets.
        if (pb == "neutral" and ann[i]["since"] and ann[i]["since"][0] > ONSET_MS and ga == gb == "inward"
                and b.input > a.input + 1e-4):
            rises += 1
        if pa in ("neutral", "partial", "held") and pb == "active":
            onsets.append(_onset(run, i, stop))
        if pa == "active" and pb in ("neutral", "held", "partial"):
            releases.append(_release(run, ann, i, stop))
    # Physical input with no processed response beyond the onset bound (a miss), in ticks.
    # The edge happened after the last non-active row, so the bound starts there.
    before = None
    for i in range(start, stop):
        if ann[i]["phys"] != "active":
            before = run[i].timer
            continue
        if before is None and i > 0 and ann[i - 1]["phys"] != "active":
            before = run[i - 1].timer
        if processed(run[i]) == "zero" and (before is None or run[i].timer - before > ONSET_MS):
            misses += 1
    return onsets, releases, uncoupled, misses, rises


def _onset(run, i, stop):
    edge = run[i]
    if processed(run[i - 1]) in ("inward", "outward"):
        return dict(at=edge.timer, kind="already-active", struggle=struggle(edge))
    for j in range(i, stop):
        if physical(run[j]) is None or processed(run[j]) is None:
            return dict(at=edge.timer, kind="unknown", struggle=struggle(edge))
        if processed(run[j]) in ("inward", "outward"):
            lo, hi = _bounds(run, i, j)
            return dict(at=edge.timer, kind=processed(run[j]), lag=(lo, hi), ticks=j - i,
                        struggle=struggle(edge))
        if run[j].timer - edge.timer > 1000:
            break
    return dict(at=edge.timer, kind="no-response", struggle=struggle(edge))


def _release(run, ann, i, stop):
    """Release first seen at row i. Follow the span without reel input until the next input or the end."""
    edge = run[i]
    out = dict(at=edge.timer, struggle=struggle(run[i - 1]), getter_at_release=processed(run[i - 1]),
               input_at_release=run[i - 1].input)
    end = i
    while end < stop and ann[end]["phys"] in ("neutral", "held", "partial"):
        end += 1
    out["held_in_span"] = any(ann[k]["phys"] == "held" for k in range(i, end))
    if end < stop:
        reason = "re-press" if ann[end]["phys"] == "active" else "unknown-pad"
    else:
        reason = "fight-end"
    out.update(span=(run[end - 1].timer - edge.timer, (run[end].timer if end < len(run) else run[end - 1].timer)
                     - run[i - 1].timer), ended_by=reason)
    zero = next((k for k in range(i, end) if processed(run[k]) == "zero"), None)
    out["getter_zero"] = _bounds(run, i, zero) if zero is not None else None
    if zero is None:
        out["getter_zero_after"] = run[end - 1].timer - edge.timer  # censored lower bound
    stopped = next((k for k in range(i, end) if run[k].line >= run[k - 1].line - LINE_EPS), None)
    out["line_stop"] = _bounds(run, i, stopped) if stopped is not None else None
    if processed(run[i - 1]) == "inward":
        plateau = [run[k].input for k in range(i, zero if zero is not None else end)]
        out["tail_max"] = max(plateau) if plateau else None
    return out


def analyze(rows, label="log"):
    """Return (fights, rows_table, exclusions) for one log."""
    fights, table, exclusions = [], [], Counter()
    for run in segments(rows):
        ann = annotate(run)
        k = 0
        while k < len(run):
            if run[k].phase != HOOKED:
                k += 1
                continue
            stop = k
            while stop < len(run) and run[stop].phase == HOOKED:
                stop += 1
            exit_phase = run[stop].phase if stop < len(run) else "cut"
            f = dict(log=label, source=run[k].source, epoch=run[k].epoch, mode=run[k].mode,
                     hooked_rows=stop - k, duration_ms=run[stop - 1].timer - run[k].timer, exit=exit_phase,
                     pre_hook_rows=k)
            pad = [ann[x]["phys"] for x in range(k, stop)]
            f["pad_known"] = sum(p is not None for p in pad)
            if run[k].mode not in (0, 1):
                exclusions["mode-not-0-or-1"] += 1
                f["excluded"] = "mode"
            elif f["pad_known"] == 0:
                exclusions[f"{run[k].source}-mode{run[k].mode}-no-physical-input"] += 1
                f["excluded"] = "no-physical-input"
            if k == 0:
                f["hook_context"] = "run-starts-hooked"
            ons, rels, unc, misses, rises = fight_events(run, ann, k, stop)
            f.update(onsets=ons, releases=rels, uncoupled=unc, misses=misses, rises=rises,
                     carry=dict(getter_at_hook=processed(run[k]), window_at_hook=window(ann[k])))
            # Stick rotation per tick, F02 vectors only.
            rot = [rotation(run[x - 1], run[x]) for x in range(max(k, 1), stop)]
            f["rotation"] = _rotation_summary(run, max(k, 1), stop, rot)
            for x in range(k, stop):
                r = run[x]
                prev = run[x - 1] if x > 0 else None
                rate = ((r.line - prev.line) * 1000 / (r.timer - prev.timer)
                        if prev is not None and x > k and math.isfinite(r.line) and math.isfinite(prev.line) else None)
                same = prev is not None and x > k and processed(prev) == processed(r) and struggle(prev) == struggle(r)
                table.append(dict(mode=r.mode, fight=len(fights), struggle=struggle(r), window=window(ann[x]),
                                  getter=processed(r), input=r.input, rate=rate, source=r.source,
                                  dline=r.line - prev.line if same and rate is not None else None))
            fights.append(f)
            k = stop
    return fights, table, exclusions


def _rotation_summary(run, start, stop, rot):
    if run[start - 1].mode != 0 or run[start - 1].rx is None:
        return None
    out = Counter()
    for x, d in zip(range(start, stop), rot):
        g = processed(run[x])
        if d is None:
            key = "not-deflected" if physical(run[x]) != "active" else "deflected-unmeasured"
        else:
            key = "cw" if d <= -ROTATE_DEG else "ccw" if d >= ROTATE_DEG else "held"
        out[f"{key}/{g}"] += 1
    return dict(out)


def _q(values):
    values = sorted(v for v in values if v is not None)
    if not values:
        return None
    return dict(n=len(values), min=values[0], median=statistics.median(values), max=values[-1])


def summarize(fights, table):
    """Per mode: lags, false positives in matched neutral windows, line response and the path test."""
    out = {}
    for group in sorted({_group(f) for f in fights}):
        mode = fights[next(i for i, f in enumerate(fights) if _group(f) == group)]["mode"]
        fs = [f for f in fights if _group(f) == group and "excluded" not in f]
        idx = {i for i, f in enumerate(fights) if _group(f) == group and "excluded" not in f}
        rows = [t for t in table if t["fight"] in idx]
        ons = [o for f in fs for o in f["onsets"]]
        rels = [r for f in fs for r in f["releases"]]
        timed = [r for r in rels if r["getter_at_release"] == "inward"]
        zero = [r["getter_zero"] for r in timed if r["getter_zero"]]
        censored = [r for r in timed if not r["getter_zero"]]
        line = [r["line_stop"] for r in timed if r["line_stop"]]
        # Matched neutral comparison: tail versus steady rows within the same fight and state.
        cells = defaultdict(lambda: Counter())
        for t in rows:
            cells[t["fight"], t["struggle"]][t["window"], t["getter"]] += 1
        matched = Counter()
        for (fight, state), c in cells.items():
            if any(w == "tail" for w, _ in c) and any(w == "steady" for w, _ in c):
                for (w, g), n in c.items():
                    if w in ("tail", "steady"):
                        matched[("struggle" if state else "calm"), w, g] += n
        windows = Counter((t["window"], t["getter"]) for t in rows)
        rates = defaultdict(list)
        for t in rows:
            if t["rate"] is not None:
                rates["struggle" if t["struggle"] else "calm", t["window"], t["getter"]].append(t["rate"])
        # Line movement while the processed input is zero at both ends, whatever the hands did.
        payout = {}
        for state in (False, True):
            d = [t["dline"] for t in rows if t["getter"] == "zero" and t["struggle"] == state and t["dline"] is not None]
            payout["struggle" if state else "calm"] = dict(
                pairs=len(d), lengthening=sum(1 for v in d if v > LINE_EPS),
                total_out=round(sum(v for v in d if v > LINE_EPS), 3))
        positives_steady = sum(n for (w, g), n in windows.items() if w in ("steady", "never") and g in ("inward", "outward"))
        neutral_steady = sum(n for (w, g), n in windows.items() if w in ("steady", "never"))
        unmeasured = [u for f in fs for u in f["uncoupled"] if u["kind"] == "unmeasured"]
        uncoupled = [u for f in fs for u in f["uncoupled"] if u["kind"] == "uncoupled"]
        coupled = [o for o in ons if o["kind"] in ("inward", "outward")]
        late = [o for o in coupled if o["lag"][1] > ONSET_MS]
        misses = sum(f["misses"] for f in fs)
        active_rows = sum(n for (w, g), n in windows.items() if w == "input")
        rises = sum(f["rises"] for f in fs)
        tail_max = max((r["getter_zero"][1] for r in timed if r["getter_zero"]), default=None)
        checks = dict(
            fights=len(fs),
            pad_complete=all(f["pad_known"] == f["hooked_rows"] for f in fs),
            onsets_coupled=f"{len(coupled) - len(late)}/{len(coupled)}",
            processed_onsets_without_physical_input=len(uncoupled),
            processed_onsets_with_unmeasured_physical_input=len(unmeasured),
            steady_neutral_false_positive=f"{positives_steady}/{neutral_steady}",
            rises_without_input=rises,
            physical_input_without_response=f"{misses}/{active_rows}",
            release_tail_max_ms=tail_max,
            hook_carry=Counter(f["carry"]["window_at_hook"] + "/" + str(f["carry"]["getter_at_hook"]) for f in fs),
        )
        contradicted = (uncoupled or positives_steady or rises or late
                        or (active_rows and misses / active_rows > 0.05)
                        or (tail_max is not None and tail_max >= STEADY_MS))
        vectors = any(f["rotation"] is not None for f in fs)
        if not fs:
            verdict = "no-data"
        elif mode == 0 and not vectors:
            # Magnitude alone cannot show rotation, so a contradiction here only rejects
            # deflection as the physical control. It neither supports nor rejects the path.
            verdict = "insufficient-magnitude-only"
        elif contradicted:
            verdict = "contradicted"
        elif (not checks["pad_complete"] or len(fs) < 3 or len(zero) < 3 or neutral_steady == 0
              or not coupled or any(t["getter"] is None for t in rows)
              or any("hook_context" in f or f["exit"] == "cut" for f in fs)):
            verdict = "insufficient"
        else:
            verdict = "supported-observational"
        out[group] = dict(
            excluded_fights=sum(1 for f in fights if _group(f) == group and "excluded" in f),
            onset_kinds=Counter(o["kind"] for o in ons),
            onset_lag_lo=_q(o["lag"][0] for o in coupled), onset_lag_hi=_q(o["lag"][1] for o in coupled),
            releases=len(rels), releases_while_inward=len(timed), release_censored=len(censored),
            release_ended_by=Counter(r["ended_by"] for r in rels),
            getter_zero_lo=_q(z[0] for z in zero), getter_zero_hi=_q(z[1] for z in zero),
            line_stop_lo=_q(z[0] for z in line), line_stop_hi=_q(z[1] for z in line),
            tail_peak_input=_q(r.get("tail_max") for r in timed),
            windows={f"{w}/{g}": n for (w, g), n in sorted(windows.items(), key=str)},
            matched_neutral={"/".join(k): n for k, n in sorted(matched.items())},
            line_rate={"/".join(map(str, k)): dict(n=len(v), mean=round(statistics.fmean(v), 4))
                       for k, v in sorted(rates.items(), key=str)},
            rotation=_merge(f["rotation"] for f in fs),
            zero_input_line=payout,
            checks=checks, player_only_path=verdict)
    return out


def _group(f):
    """Summaries never pool stick vectors with magnitude-only stick data."""
    if f["mode"] == 0:
        return "stick-vector" if f["source"] == "F02" else "stick-magnitude"
    return "button" if f["mode"] == 1 else f"mode{f['mode']}"


def _merge(items):
    total = Counter()
    seen = False
    for c in items:
        if c is not None:
            seen = True
            total.update(c)
    return dict(sorted(total.items())) if seen else None


def lure_rotation(rows):
    """Diagnostic only: stick rotation versus processed input during lure retrieval (phase 8).

    Not hooked, so never part of the path verdict. It is the only source of reverse rotation here.
    """
    out = Counter()
    for run in segments(rows):
        for a, b in zip(run, run[1:]):
            if b.mode != 0 or b.phase != 8 or b.rx is None:
                continue
            d = rotation(a, b)
            key = "not-deflected" if d is None else "cw" if d <= -ROTATE_DEG else "ccw" if d >= ROTATE_DEG else "held"
            out[f"{key}/{processed(b)}"] += 1
    return out


def run_logs(paths):
    all_fights, all_rows, report = [], [], dict(exclusions={}, fights=[])
    lure = Counter()
    for index, path in enumerate(paths, 1):
        label = f"{index}:{Path(path).name}"
        with open(path, errors="replace") as handle:
            rows = list(parse(handle))
        fights, table, excl = analyze(rows, label)
        lure.update(lure_rotation(rows))
        offset = len(all_fights)
        for t in table:
            t["fight"] += offset
        all_fights += fights
        all_rows += table
        report["exclusions"][label] = dict(excl)
    for f in all_fights:
        report["fights"].append({k: f[k] for k in ("log", "source", "epoch", "mode", "hooked_rows", "duration_ms",
                                                   "exit", "pad_known")} | dict(
            excluded=f.get("excluded"), onsets=len(f["onsets"]), releases=len(f["releases"]),
            carry=f["carry"]))
    report["modes"] = summarize(all_fights, all_rows)
    report["lure_rotation"] = dict(sorted(lure.items()))
    return report, all_fights


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("logs", nargs="+", help="private ViceHook logs, each one session")
    parser.add_argument("--events", type=Path, help="write per-fight events as JSON lines (private)")
    args = parser.parse_args()
    report, fights = run_logs(args.logs)
    if args.events:
        with args.events.open("x") as out:
            for f in fights:
                print(json.dumps(f, default=list), file=out)
    print(json.dumps(report, indent=1, default=list))
