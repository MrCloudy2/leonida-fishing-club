"""F05 · Replay private probe logs through the tension cue at every rank, offline.

Reads ViceHook logs from the read-only F02 probe (tension and full pad). Rows are parsed with
the F04c parser. Every rank sees the identical row stream. Nothing is written except an
optional summary of derived statistics, and no game, launcher or service is touched.

A fight is one hooked cast: consecutive hooked rows with one epoch and hold setting and no
probe boundary. Inside a fight only *observed segments* count: maximal runs in which every
step advances both clocks by 1..GAP_MS and every tension is a finite value in 0..1. Gaps,
pauses, clock reversals and unreadable values end a segment. Time across them is reported as
unobserved, never as hooked time, and no reference swing, delay, flicker, contradiction or
release crosses them.

Timing: an event first seen at row i happened in (t[i-1], t[i]]. A cue is drawn from the
sample at row j, so a cue delay is reported as bounds (t[j] - t[i], t[j] - t[i-1]).
The pad is used only to locate physical releases for the tail analysis, never by the cue.
"""
import argparse
from collections import Counter
import json
import math
from pathlib import Path
import statistics
import sys

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
sys.path.append(str(HERE.parent / "reeling"))

import display as D  # noqa: E402
import response as R  # noqa: E402

SWING = 0.04          # a reference rise or ease must move at least this much
CONTRA_MS = 300       # a cue is contradicted if tension moved the other way over this span
CONTRA = 0.03
SHORT_MS = 500        # a shown direction lasting less than this counts as flicker
RISE_MS = 300         # tension counts as rising at a release if it rose within this span
PAUSE_MS = 600        # a release needs this long without input (F02), so taps are not releases
RELEASED = ("neutral", "held", "partial")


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


def usable(r):
    return math.isfinite(r.tension) and D.LOW <= r.tension <= D.HIGH


def joined(a, b):
    return 0 < b.timer - a.timer <= D.GAP_MS and 0 < b.ms - a.ms <= D.GAP_MS


def segments(rows, s, e):
    """Observed segments inside rows[s:e] as (start, stop) with at least two rows."""
    out, a = [], None
    for i in range(s, e):
        if not usable(rows[i]):
            if a is not None and i - a >= 2:
                out.append((a, i))
            a = None
            continue
        if a is not None and not joined(rows[i - 1], rows[i]):
            if i - a >= 2:
                out.append((a, i))
            a = i
        elif a is None:
            a = i
    if a is not None and e - a >= 2:
        out.append((a, e))
    return out


def swings(rows, s, e):
    """Reference rises and eases in one observed segment (zigzag with SWING minimum).

    Returns (direction, onset_row, end_row). onset_row is the first row past the turning point;
    end_row is the extreme. A swing that qualifies on the last row is kept.
    """
    val = lambda k: rows[k].tension  # noqa: E731
    out, lo, hi, ext, d = [], s, s, None, None
    for i in range(s + 1, e):
        v = val(i)
        if d is None:
            if v > val(hi):
                hi = i
            if v < val(lo):
                lo = i
            if val(hi) - val(lo) >= SWING:
                d = "rising" if hi > lo else "easing"
                pivot, ext = (lo, hi) if d == "rising" else (hi, lo)
                out.append([d, _onset(rows, pivot, ext), ext])
            continue
        if (d == "rising" and v >= val(ext)) or (d == "easing" and v <= val(ext)):
            ext = i
            out[-1][2] = i
        elif abs(val(ext) - v) >= SWING:
            d = "easing" if d == "rising" else "rising"
            out.append([d, _onset(rows, ext, i), i])
            ext = i
    return [tuple(x) for x in out]


def _onset(rows, pivot, i):
    """First row after the latest row at the turning value, up to row i that confirmed the swing.

    A brief blip that returns to the turning value does not start the swing early.
    """
    last = max(k for k in range(pivot, i + 1) if rows[k].tension == rows[pivot].tension)
    return min(last + 1, i)


def fight_metrics(rows, vs, segs, rank):
    observed, shown, hidden = 0, 0, Counter()
    delays, missed, carried = [], [], 0
    changes = short = chevrons = contra = contra_ms = 0
    examples = []
    for s, e in segs:
        for i in range(s, e - 1):
            dt = rows[i + 1].timer - rows[i].timer
            observed += dt
            if vs[i].shown:
                shown += dt
            else:
                hidden[vs[i].reason] += dt
        for d, a, b in swings(rows, s, e):
            if vs[a - 1].shown and vs[a - 1].direction == d:
                carried += 1          # the cue already showed this direction from an earlier move
                continue
            j = next((k for k in range(a, b + 1) if vs[k].shown and vs[k].direction == d), None)
            if j is None:
                missed.append(dict(direction=d, at=rows[a].timer, size=round(abs(rows[b].tension - rows[a - 1].tension), 2)))
            else:
                delays.append(dict(direction=d, lo=rows[j].timer - rows[a].timer, hi=rows[j].timer - rows[a - 1].timer))
        cur, since = None, None
        for i in range(s, e):
            d = vs[i].direction if vs[i].shown else None
            if d != cur:
                if cur is not None and d is not None:
                    changes += 1
                    short += rows[i].timer - since < SHORT_MS
                cur, since = d, rows[i].timer
            if (i > s and vs[i].shown and vs[i - 1].shown and vs[i].direction == vs[i - 1].direction
                    and vs[i].strength != vs[i - 1].strength):
                chevrons += 1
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
                    examples.append(dict(at=rows[i].timer - rows[segs[0][0]].timer, cue=v.direction, moved=round(moved, 2)))
    return dict(rank=rank, observed_ms=observed, shown_ms=shown, hidden_ms=dict(hidden), delays=delays,
                missed=missed, carried=carried, chevron_changes=chevrons, changes=changes, short=short,
                contradicted_ticks=contra, contradicted_ms=contra_ms, examples=examples)


def releases(rows, vs, segs):
    """Physical releases of at least PAUSE_MS while tension was rising, per observed segment.

    The pad locates the release only. Button mode keeps processed input for 1.2-1.7 s after a
    release (F04c), so tension may keep rising with the player's hands off. Stick has no tail.
    A release span ends at the next press, an unknown pad or the segment end (gap, pause,
    reversal, unreadable tension or fight end). A span shorter than PAUSE_MS is a tap or
    undetermined and is skipped. 'first_decrease' is the first row where tension fell. 'cue_stop'
    is the first row where the cue was shown with a direction other than rising. A hidden cue
    or the span end before either event censors that measurement, with the reason.
    """
    out = []
    for s, e in segs:
        for i in range(s + 2, e):
            if R.control(rows[i - 2], rows[i - 1]) != "active" or R.control(rows[i - 1], rows[i]) not in RELEASED:
                continue
            end = i
            while end < e and R.control(rows[end - 1], rows[end]) in RELEASED:
                end += 1
            if end == e:
                ended_by = "segment-end"
            else:
                ended_by = "press" if R.control(rows[end - 1], rows[end]) == "active" else "unknown-pad"
            if rows[end - 1].timer - rows[i].timer < PAUSE_MS:
                continue
            k = i - 1
            while k > s and rows[i - 1].timer - rows[k - 1].timer <= RISE_MS:
                k -= 1
            if rows[i - 1].tension <= rows[k].tension:
                continue
            rec = dict(mode=rows[i].mode, at=rows[i].timer, struggle=R.struggle(rows[i - 1]), ended_by=ended_by,
                       observed_ms=rows[end - 1].timer - rows[i].timer)
            drop = next((k for k in range(i, end) if rows[k].tension < rows[k - 1].tension), None)
            peak = max(rows[k].tension for k in range(i - 1, drop if drop is not None else end))
            rec["rise_after"] = round(peak - rows[i - 1].tension, 2)
            if drop is None:
                rec["first_decrease"], rec["first_decrease_censored"] = None, ended_by
            else:
                rec["first_decrease"] = (rows[drop].timer - rows[i].timer, rows[drop].timer - rows[i - 1].timer)
                rec["first_decrease_censored"] = None
            rec["cue_stop"], rec["cue_censored"] = None, ended_by
            for k in range(i, end):
                v = vs[k]
                if not v.shown:
                    rec["cue_censored"] = f"cue-hidden:{v.reason}"
                    break
                if v.direction != "rising":
                    rec["cue_stop"] = (rows[k].timer - rows[i].timer, rows[k].timer - rows[i - 1].timer)
                    rec["cue_censored"] = None
                    break
            out.append(rec)
    return out


def _stats(values):
    if not values:
        return None
    return dict(n=len(values), min=min(values), median=statistics.median(values), max=max(values))


def classify(rows, s, e):
    """Exclusion reason for a hooked block, or None if it can be replayed."""
    if rows[s].source != "F02":
        return "no-tension-field"            # F04b logs carry no tension
    if rows[s].mode not in D.SUPPORTED_MODES:
        return "unsupported-mode"
    if not segments(rows, s, e):
        return "no-valid-tension"
    return None


def analyze(logs, ranks=tuple(D.RANKS)):
    """Return a summary of derived statistics only (no raw rows)."""
    per_rank = {r: [] for r in ranks}
    rel = {r: [] for r in ranks}
    inventory, excluded = [], []
    for label, rows in logs:
        vs = None
        for s, e in fights(rows):
            finite = [rows[i].tension for i in range(s, e) if usable(rows[i])]
            info = dict(log=label, source=rows[s].source, mode=rows[s].mode, rows=e - s,
                        max_tension=max(finite) if finite else None,
                        exit=rows[e].phase if e < len(rows) and rows[e] is not None else "cut")
            why = classify(rows, s, e)
            if why:
                excluded.append(dict(info, reason=why))
                continue
            segs = segments(rows, s, e)
            info.update(segments=len(segs), observed_ms=sum(rows[b - 1].timer - rows[a].timer for a, b in segs),
                        unobserved_breaks=len(segs) - 1 + sum(1 for i in range(s, e) if not usable(rows[i])))
            inventory.append(info)
            if vs is None:
                vs = {r: views(rows, r) for r in ranks}
            for r in ranks:
                m = fight_metrics(rows, vs[r], segs, r)
                m["fight"] = len(inventory)
                per_rank[r].append(m)
                for x in releases(rows, vs[r], segs):
                    x["fight"] = len(inventory)
                    rel[r].append(x)
    summary = dict(fights=inventory, excluded=excluded, ranks={})
    for r in ranks:
        ms = per_rank[r]
        dur = sum(m["observed_ms"] for m in ms)
        rate = lambda n: round(n * 60000 / dur, 1) if dur else None  # noqa: E731
        hidden = Counter()
        for m in ms:
            hidden.update(m["hidden_ms"])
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
                first_decrease_upper=_stats([x["first_decrease"][1] for x in xs if x["first_decrease"]]),
                first_decrease_lower=_stats([x["first_decrease"][0] for x in xs if x["first_decrease"]]),
                first_decrease_censored=dict(Counter(x["first_decrease_censored"] for x in xs if not x["first_decrease"])),
                cue_stop_upper=_stats([x["cue_stop"][1] for x in xs if x["cue_stop"]]),
                cue_censored=dict(Counter(x["cue_censored"] for x in xs if not x["cue_stop"])))
        p = D.PROFILES[r]
        summary["ranks"][r] = dict(
            tier=p.tier, window_ms=p.window_ms, hold_ms=p.hold_ms,
            observed_ms=dur, coverage=round(sum(m["shown_ms"] for m in ms) / dur, 3) if dur else None,
            hidden_ms=dict(hidden), delay=by_dir,
            changes_per_min=rate(sum(m["changes"] for m in ms)),
            short_changes=sum(m["short"] for m in ms),
            carried=sum(m["carried"] for m in ms),
            chevron_changes_per_min=rate(sum(m["chevron_changes"] for m in ms)),
            contradicted_ms=sum(m["contradicted_ms"] for m in ms),
            contradicted_share=round(sum(m["contradicted_ms"] for m in ms) / dur, 4) if dur else None,
            examples=[dict(fight=m["fight"], **x) for m in ms for x in m["examples"]][:6],
            releases=modes)
    return summary


def _f(value, spec, none="-"):
    return none if value is None else format(value, spec)


def report(summary):
    fs = summary["fights"]
    lines = [f"{len(fs)} replayed fights: " + (", ".join(
        f"#{n} {'button' if f['mode'] == 1 else 'stick'} {f['observed_ms'] / 1000:.1f}s observed"
        f"{'' if f['segments'] == 1 else ' in %d segments' % f['segments']} max {f['max_tension']:.2f}"
        for n, f in enumerate(fs, 1)) or "none")]
    for x in summary["excluded"]:
        lines.append(f"excluded {x['log']} {x['source']} mode {x['mode']} ({x['rows']} rows): {x['reason']}")
    lines += ["", "rank tier         cover  rise delay hi med/max  ease delay hi med/max  missed r/e  "
                  "changes/min  short  contradicted  carried"]
    for r, x in summary["ranks"].items():
        def d(k):
            u = x["delay"][k]["upper"]
            return f"{u['median']:>5.0f}/{u['max']:<5.0f}" if u else "    -/-    "
        lines.append(f"{r:>4} {x['tier']:<12} {_f(x['coverage'], '>5.1%', '    -'):>6}  {d('rising'):>16}  {d('easing'):>16}  "
                     f"{x['delay']['rising']['missed']:>4}/{x['delay']['easing']['missed']:<4}  "
                     f"{_f(x['changes_per_min'], '>11'):>11}  {x['short_changes']:>5}  "
                     f"{_f(x['contradicted_share'], '>11.2%'):>11}  {x['carried']:>7}")
    lines += ["", "releases >= 600 ms while tension rose: mode, rank, n, rose after, first decrease (upper med/max, "
                  "measured), cue stops rising (upper med/max, measured), censored"]
    for r, x in summary["ranks"].items():
        for name, m in x["releases"].items():
            if not m["releases"]:
                continue
            ts, cs = m["first_decrease_upper"], m["cue_stop_upper"]
            lines.append(f"  {name:<6} r{r} n={m['releases']:<3} rose={m['rose_after']:<3} "
                         f"first decrease {ts['median'] if ts else '-'}/{ts['max'] if ts else '-'} ms ({ts['n'] if ts else 0}) "
                         f"cue {cs['median'] if cs else '-'}/{cs['max'] if cs else '-'} ms ({cs['n'] if cs else 0}) "
                         f"censored {m['first_decrease_censored'] or '-'} / {m['cue_censored'] or '-'}")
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
