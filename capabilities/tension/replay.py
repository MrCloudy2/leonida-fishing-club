"""F05 · Replay private probe logs through the tension cue at every rank, offline.

Reads ViceHook logs from the read-only F02 probe (tension and full pad). Rows are parsed with
the F04c parser. Every rank sees the identical row stream. Nothing is written except an
optional summary of derived statistics, and no game, launcher or service is touched.

Timing: an event first seen at row i happened in (t[i-1], t[i]]. A cue is drawn from the
sample at row j, so a cue delay is reported as bounds (t[j] - t[i], t[j] - t[i-1]).
The pad is used only to locate physical releases for the tail analysis, never by the cue.
"""
import argparse
import json
import math
from pathlib import Path
import statistics
import sys

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
sys.path.insert(0, str(HERE.parent / "reeling"))

import display as D  # noqa: E402
import response as R  # noqa: E402

SWING = 0.04          # a reference rise or ease must move at least this much
CONTRA_MS = 300       # a cue is contradicted if tension moved the other way over this span
CONTRA = 0.03
SHORT_MS = 500        # a shown direction lasting less than this counts as flicker
RISE_MS = 300         # tension counts as rising at a release if it rose within this span
PAUSE_MS = 600        # a release needs this long without input (F02), so taps are not releases


def sample(r):
    if r is None:
        return None
    return D.Sample(r.timer, r.ms, r.epoch, r.mode, r.phase, r.tension, r.source == "F02")


def stream(paths):
    """Yield (log label, rows) per log. A row is an R.Row or None at a probe boundary."""
    for n, p in enumerate(paths, 1):
        with open(p, errors="replace") as fh:
            yield f"{n}:{Path(p).name}", list(R.parse(fh))


def views(rows, rank):
    """Run one fresh cue over a whole log. Boundaries reach the cue as an unsupported sample."""
    cue, out = D.TensionCue(rank), []
    for r in rows:
        if r is None:
            out.append(cue.feed(D.Sample(0, 0, 0, -1, -1, math.nan, False)))
        else:
            out.append(cue.feed(sample(r)))
    return out


def fights(rows):
    """(start, stop) index ranges of hooked rows with one epoch and mode and no boundary."""
    k, out = 0, []
    while k < len(rows):
        r = rows[k]
        if r is None or r.phase != D.HOOKED:
            k += 1
            continue
        s = k
        while (k < len(rows) and rows[k] is not None and rows[k].phase == D.HOOKED
               and rows[k].epoch == r.epoch and rows[k].mode == r.mode):
            k += 1
        out.append((s, k))
    return out


def swings(rows, s, e):
    """Reference rises and eases from the raw series (zigzag with SWING minimum).

    Returns (direction, onset_row, end_row). onset_row is the first row past the turning point.
    """
    out, base, ext, d = [], s, s, None
    for i in range(s + 1, e):
        v = rows[i].tension
        if not math.isfinite(v):
            continue
        if d is None:
            if v > rows[ext].tension:
                ext = i
            if v < rows[base].tension:
                base = i
            if rows[ext].tension - rows[base].tension >= SWING:
                d = "rising" if ext > base else "easing"
                pivot = base if d == "rising" else ext
                out.append([d, _onset(rows, pivot, i), None])
                base = ext = i
            continue
        if (d == "rising" and v >= rows[ext].tension) or (d == "easing" and v <= rows[ext].tension):
            ext = i
            out[-1][2] = i
            continue
        if abs(rows[ext].tension - v) >= SWING:
            d = "easing" if d == "rising" else "rising"
            out[-1][2] = ext
            out.append([d, _onset(rows, ext, i), i])
            base = ext
            ext = i
    return [tuple(x) for x in out if x[2] is not None]


def _onset(rows, pivot, i):
    """First row after the latest row at the turning value, up to row i that confirmed the swing.

    A brief blip that returns to the turning value does not start the swing early.
    """
    last = max(k for k in range(pivot, i + 1) if rows[k].tension == rows[pivot].tension)
    return min(last + 1, i)


def fight_metrics(rows, vs, s, e, rank):
    t = [rows[i].timer for i in range(s, e)]
    dur = t[-1] - t[0]
    hidden, shown = {}, 0
    for i in range(s, e - 1):
        dt = rows[i + 1].timer - rows[i].timer
        if vs[i].shown:
            shown += dt
        else:
            hidden[vs[i].reason] = hidden.get(vs[i].reason, 0) + dt
    delays, missed, carried = [], [], 0
    for d, a, b in swings(rows, s, e):
        if vs[a - 1].shown and vs[a - 1].direction == d:
            carried += 1          # the cue already showed this direction from an earlier move
            continue
        j = next((k for k in range(a, b + 1) if vs[k].shown and vs[k].direction == d), None)
        if j is None:
            missed.append(dict(direction=d, at=rows[a].timer - t[0], size=round(abs(rows[b].tension - rows[a - 1].tension), 2)))
        else:
            delays.append(dict(direction=d, lo=rows[j].timer - rows[a].timer, hi=rows[j].timer - rows[a - 1].timer))
    changes, short, seg_start, cur = 0, 0, None, None
    for i in range(s, e):
        v = vs[i]
        d = v.direction if v.shown else None
        if d != cur:
            if cur is not None and d is not None:
                changes += 1
                if rows[i].timer - seg_start < SHORT_MS:
                    short += 1
            cur, seg_start = d, rows[i].timer
    chevrons = sum(1 for i in range(s + 1, e) if vs[i].shown and vs[i - 1].shown
                   and vs[i].direction == vs[i - 1].direction and vs[i].strength != vs[i - 1].strength)
    contra, contra_ms, examples = 0, 0, []
    for i in range(s, e - 1):
        v = vs[i]
        if not v.shown or v.direction == "steady":
            continue
        k = i
        while k > s and rows[i].timer - rows[k - 1].timer <= CONTRA_MS:
            k -= 1
        moved = rows[i].tension - rows[k].tension
        if (v.direction == "rising" and moved <= -CONTRA) or (v.direction == "easing" and moved >= CONTRA):
            contra += 1
            contra_ms += rows[i + 1].timer - rows[i].timer
            if len(examples) < 3:
                examples.append(dict(at=rows[i].timer - t[0], cue=v.direction, moved=round(moved, 2)))
    return dict(rank=rank, duration_ms=dur, shown_ms=shown, hidden_ms=hidden, delays=delays, missed=missed,
                carried=carried, chevron_changes=chevrons,
                changes=changes, short=short, contradicted_ticks=contra, contradicted_ms=contra_ms,
                examples=examples)


def releases(rows, vs, s, e):
    """Physical releases while tension was rising. Compare the line with the cue after release.

    The pad locates the release only. Button mode keeps processed input for 1.2-1.7 s after a
    release (F04c), so tension may keep rising with the player's hands off. Stick has no tail.
    Returns dicts with bounds for 'tension stops rising' and 'cue stops showing rising'.
    """
    out = []
    for i in range(max(s, 1) + 1, e):
        a, b = R.control(rows[i - 2], rows[i - 1]), R.control(rows[i - 1], rows[i])
        if a != "active" or b not in ("neutral", "held", "partial"):
            continue
        k = i - 1
        while k > s and rows[i - 1].timer - rows[k - 1].timer <= RISE_MS:
            k -= 1
        if rows[i - 1].tension <= rows[k].tension:
            continue
        end = i
        while end < e and R.control(rows[end - 1], rows[end]) != "active":
            end += 1
        if rows[end - 1].timer - rows[i].timer < PAUSE_MS:
            continue
        rec = dict(mode=rows[i].mode, at=rows[i].timer, struggle=R.struggle(rows[i - 1]))
        stop = None
        peak = rows[i - 1].tension
        for k in range(i, end):
            if rows[k].tension < rows[k - 1].tension:
                stop = k
                break
            peak = max(peak, rows[k].tension)
        rec["rise_after"] = round(peak - rows[i - 1].tension, 2)
        rec["tension_stop"] = (rows[stop].timer - rows[i].timer, rows[stop].timer - rows[i - 1].timer) if stop else None
        cue = next((k for k in range(i, end) if not (vs[k].shown and vs[k].direction == "rising")), None)
        rec["cue_stop"] = (rows[cue].timer - rows[i].timer, rows[cue].timer - rows[i - 1].timer) if cue is not None else None
        rec["censored_ms"] = rows[end - 1].timer - rows[i].timer
        rec["ended_by"] = "press" if end < e else "fight-end"
        out.append(rec)
    return out


def _stats(values):
    if not values:
        return None
    return dict(n=len(values), min=min(values), median=statistics.median(values), max=max(values))


def analyze(logs, ranks=tuple(D.RANKS)):
    """Return a summary of derived statistics only (no raw rows)."""
    per_rank = {r: [] for r in ranks}
    rel = {r: [] for r in ranks}
    inventory = []
    for label, rows in logs:
        vs = {r: views(rows, r) for r in ranks}
        for s, e in fights(rows):
            if e - s < 3:
                continue
            inventory.append(dict(log=label, mode=rows[s].mode, rows=e - s,
                                  duration_ms=rows[e - 1].timer - rows[s].timer,
                                  max_tension=max(rows[i].tension for i in range(s, e) if math.isfinite(rows[i].tension)),
                                  exit=rows[e].phase if e < len(rows) and rows[e] is not None else "cut"))
            for r in ranks:
                m = fight_metrics(rows, vs[r], s, e, r)
                m["fight"] = len(inventory)
                per_rank[r].append(m)
                for x in releases(rows, vs[r], s, e):
                    x["fight"] = len(inventory)
                    rel[r].append(x)
    summary = dict(fights=inventory, ranks={})
    for r in ranks:
        ms = per_rank[r]
        dur = sum(m["duration_ms"] for m in ms)
        hidden = {}
        for m in ms:
            for k, v in m["hidden_ms"].items():
                hidden[k] = hidden.get(k, 0) + v
        delays = [d for m in ms for d in m["delays"]]
        by_dir = {d: dict(upper=_stats([x["hi"] for x in delays if x["direction"] == d]),
                          lower=_stats([x["lo"] for x in delays if x["direction"] == d]),
                          missed=sum(1 for m in ms for x in m["missed"] if x["direction"] == d))
                  for d in ("rising", "easing")}
        modes = {}
        for mode, name in ((1, "button"), (0, "stick")):
            xs = [x for x in rel[r] if x["mode"] == mode]
            modes[name] = dict(
                releases=len(xs),
                rose_after=sum(1 for x in xs if x["rise_after"] > 0),
                rise_after=_stats([x["rise_after"] for x in xs]),
                tension_stop_upper=_stats([x["tension_stop"][1] for x in xs if x["tension_stop"]]),
                cue_stop_upper=_stats([x["cue_stop"][1] for x in xs if x["cue_stop"]]),
                tension_censored=sum(1 for x in xs if not x["tension_stop"]),
                cue_censored=sum(1 for x in xs if not x["cue_stop"]))
        p = D.PROFILES[r]
        summary["ranks"][r] = dict(
            tier=p.tier, window_ms=p.window_ms, hold_ms=p.hold_ms,
            hooked_ms=dur, coverage=round(sum(m["shown_ms"] for m in ms) / dur, 3) if dur else None,
            hidden_ms=hidden, delay=by_dir,
            changes_per_min=round(sum(m["changes"] for m in ms) * 60000 / dur, 1) if dur else None,
            short_changes=sum(m["short"] for m in ms),
            carried=sum(m["carried"] for m in ms),
            chevron_changes_per_min=round(sum(m["chevron_changes"] for m in ms) * 60000 / dur, 1) if dur else None,
            contradicted_ms=sum(m["contradicted_ms"] for m in ms),
            contradicted_share=round(sum(m["contradicted_ms"] for m in ms) / dur, 4) if dur else None,
            examples=[dict(fight=m["fight"], **x) for m in ms for x in m["examples"]][:6],
            releases=modes)
    return summary


def report(summary):
    lines = [f"{len(summary['fights'])} hooked fights: " + ", ".join(
        f"#{n} {'button' if f['mode'] == 1 else 'stick'} {f['duration_ms'] / 1000:.1f}s max {f['max_tension']:.2f}"
        for n, f in enumerate(summary["fights"], 1)), ""]
    lines.append("rank tier         cover  rise delay hi med/max  ease delay hi med/max  missed r/e  "
                 "changes/min  short  contradicted  carried")
    for r, x in summary["ranks"].items():
        def d(k):
            u = x["delay"][k]["upper"]
            return f"{u['median']:>5.0f}/{u['max']:<5.0f}" if u else "    -/-    "
        lines.append(f"{r:>4} {x['tier']:<12} {x['coverage']:>5.1%}  {d('rising'):>16}  {d('easing'):>16}  "
                     f"{x['delay']['rising']['missed']:>4}/{x['delay']['easing']['missed']:<4}  "
                     f"{x['changes_per_min']:>11}  {x['short_changes']:>5}  {x['contradicted_share']:>11.2%}  {x['carried']:>7}")
    lines.append("")
    lines.append("releases while tension rose: mode, rank, n, rose after, tension stops (upper med/max), "
                 "cue stops rising (upper med/max), censored")
    for r, x in summary["ranks"].items():
        for name, m in x["releases"].items():
            if not m["releases"]:
                continue
            ts, cs = m["tension_stop_upper"], m["cue_stop_upper"]
            lines.append(f"  {name:<6} r{r} n={m['releases']:<3} rose={m['rose_after']:<3} "
                         f"tension {ts['median'] if ts else '-'}/{ts['max'] if ts else '-'} ms  "
                         f"cue {cs['median'] if cs else '-'}/{cs['max'] if cs else '-'} ms  "
                         f"censored {m['tension_censored']}/{m['cue_censored']}")
    return "\n".join(lines)


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("logs", nargs="+", help="private F02-probe logs (read only)")
    ap.add_argument("--json", type=Path, help="write derived statistics here (keep under ignored captures/)")
    a = ap.parse_args(argv)
    summary = analyze(list(stream(a.logs)))
    print(report(summary))
    if a.json:
        a.json.write_text(json.dumps(summary, indent=1, default=str))


if __name__ == "__main__":
    main()
