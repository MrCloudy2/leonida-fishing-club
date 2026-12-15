"""F05 · Standalone side-by-side demo of the tension cue at two or more ranks, offline.

Without --log it replays a deterministic synthetic fight. With --log it replays one hooked
fight from a private F02-probe log. Every rank sees exactly the same samples. Output is a
monochrome text timeline and optionally a self-contained HTML page with inline SVG. Neither
contacts the game, a launcher, a service or the network.
"""
import argparse
import html
from pathlib import Path
import sys
import time

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))

import display as D  # noqa: E402
import replay as P  # noqa: E402
import synthetic as S  # noqa: E402

INTERRUPTIONS = ((6000, "nan"), (9000, "pause"), (15000, "gap"), (19000, "jump"), (22000, "reload"))


def synthetic_rows(interruptions=False):
    rows = S.fight(duration=26000, events=INTERRUPTIONS if interruptions else ())
    return list(P.R.parse(S.log_lines(rows)))


def select(rows, fight, whole=False):
    """Indices (start, stop) of the chosen fight, extended by a few exit rows.

    whole joins every hooked block, for the synthetic cast whose reload splits it in two.
    """
    fs = P.fights(rows)
    if not fs:
        raise SystemExit("no hooked fight in the input")
    if not 1 <= fight <= len(fs):
        raise SystemExit(f"fight must be 1..{len(fs)}")
    s, e = fs[fight - 1]
    if whole:
        e = fs[-1][1]
    return s, min(len(rows), e + 4)


def frames(rows, s, e, ranks, step_ms):
    """Yield (t, tension, {rank: View}) every step_ms of wall time within rows[s:e].

    Wall time keeps a pause visible: the game timer stands still while frames are drawn.
    A row where any rank starts hiding for a new reason is always shown, so short
    interruptions and the cast exit never fall between two steps.
    """
    vs = {r: P.views(rows, r) for r in ranks}
    t0 = next(rows[k].ms for k in range(s, e) if rows[k] is not None)
    nxt, last = 0, None
    for k in range(s, e):
        if rows[k] is None:
            continue
        t = rows[k].ms - t0
        hidden = tuple(None if vs[r][k].shown else vs[r][k].reason for r in ranks)
        if t >= nxt or (hidden != last and any(h not in (None, "warming") for h in hidden)):
            yield t, rows[k].tension, {r: vs[r][k] for r in ranks}
            nxt = t + step_ms
        last = hidden


def text(rows, s, e, ranks, step_ms, out=None, play=0.0):
    out = out or sys.stdout
    head = f"{'time':>6} {'line':>5}  " + "  ".join(f"rank {r} ({D.PROFILES[r].tier})".ljust(58) for r in ranks)
    print(head, file=out)
    print("-" * len(head), file=out)
    last = None
    for t, tension, v in frames(rows, s, e, ranks, step_ms):
        if play and last is not None:
            time.sleep((t - last) / 1000 / play)
        last = t
        line = "  nan" if tension != tension else f"{tension:5.2f}"
        print(f"{t / 1000:6.2f} {line}  " + "  ".join(v[r].text().ljust(58) for r in ranks), file=out, flush=bool(play))
    print("\nline = raw tension for the analyst only. The cue columns are what a player would see.", file=out)


GLYPH = {"rising": "▲", "easing": "▼", "steady": "■"}


def page(rows, s, e, ranks, title):
    """A self-contained HTML page. Shapes and words carry every state; color is decoration."""
    pts = [(rows[k].timer, rows[k].tension) for k in range(s, e) if rows[k] is not None]
    t0, t1 = pts[0][0], pts[-1][0]
    W, lane, top = 960, 46, 150
    x = lambda t: 50 + (t - t0) * (W - 70) / max(1, t1 - t0)  # noqa: E731
    y = lambda v: top - 10 - v * 240  # noqa: E731  tension 0..0.5 fills the chart, no marks
    trace = " ".join(f"{x(t):.1f},{y(v):.1f}" for t, v in pts if v == v)
    svg = [f'<svg viewBox="0 0 {W} {top + lane * len(ranks) + 40}" role="img" aria-label="{html.escape(title)}">',
           f'<defs><pattern id="hatch" width="6" height="6" patternUnits="userSpaceOnUse" patternTransform="rotate(45)">'
           f'<line x1="0" y1="0" x2="0" y2="6" class="hatch"/></pattern></defs>',
           f'<polyline points="{trace}" class="trace"/>',
           f'<text x="50" y="16" class="lbl">raw line tension (analyst view, no scale marks)</text>']
    for sec in range(0, (t1 - t0) // 1000 + 1, 5):
        svg.append(f'<text x="{x(t0 + sec * 1000):.1f}" y="{top + lane * len(ranks) + 30}" class="lbl">{sec}s</text>')
    for n, r in enumerate(ranks):
        vs = P.views(rows, r)
        ly = top + n * lane
        svg.append(f'<text x="0" y="{ly + 28}" class="lbl">rank {r}</text>')
        idx = [k for k in range(s, e) if rows[k] is not None]
        runs = []                       # merge equal consecutive states into one block
        for a, b in zip(idx, idx[1:] + [idx[-1]]):
            v = vs[a]
            key = (v.shown, v.reason, v.direction, v.strength)
            if runs and runs[-1][0] == key:
                runs[-1][2] = rows[b].timer
            else:
                runs.append([key, rows[a].timer, rows[b].timer, v])
        for _, ta, tb, v in runs:
            xa, xb = x(ta), x(tb)
            if not v.shown:
                svg.append(f'<rect x="{xa:.1f}" y="{ly + 8}" width="{max(0.5, xb - xa):.1f}" height="28" fill="url(#hatch)">'
                           f'<title>hidden: {v.reason}</title></rect>')
                continue
            h = 8 + 8 * v.strength if v.direction != "steady" else 6
            svg.append(f'<rect x="{xa:.1f}" y="{ly + 22 - h / 2:.1f}" width="{max(0.5, xb - xa):.1f}" height="{h}" '
                       f'class="{v.direction}"><title>{GLYPH[v.direction]} {v.direction}</title></rect>')
        prev = None
        for a in idx:
            v = vs[a]
            key = v.direction if v.shown else v.reason
            if key != prev:
                label = f"{GLYPH[v.direction]}" if v.shown else ("·" + v.reason if v.reason not in ("ok", "warming") else "·")
                svg.append(f'<text x="{x(rows[a].timer) + 1:.1f}" y="{ly + 6}" class="tag">{html.escape(label)}</text>')
                prev = key
    svg.append("</svg>")
    legend = ("▲ rising (taller block = faster) · ▼ easing · ■ steady · hatched = hidden, with the reason. "
              "No zone, threshold, countdown or break prediction is drawn, because none is verified.")
    rows_html = "".join(f"<tr><td>{r}</td><td>{D.PROFILES[r].tier}</td><td>{D.PROFILES[r].window_ms} ms</td>"
                        f"<td>{D.PROFILES[r].hold_ms} ms</td><td>{'yes' if D.PROFILES[r].level else 'no'}</td>"
                        f"<td>{'yes' if D.PROFILES[r].peak else 'no'}</td></tr>" for r in ranks)
    return f"""<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>Tension cue by rank</title>
<style>
:root {{ --bg:#fbfaf7; --fg:#1d1d1b; --muted:#6b6a65; --rise:#1d1d1b; --ease:#6b6a65; --steady:#a9a79f; }}
@media (prefers-color-scheme: dark) {{ :root {{ --bg:#161615; --fg:#ecebe6; --muted:#a3a29b; --rise:#ecebe6; --ease:#a3a29b; --steady:#5f5e59; }} }}
body {{ background:var(--bg); color:var(--fg); font:15px/1.5 system-ui, sans-serif; margin:0 auto; padding:16px; max-width:1000px; }}
svg {{ width:100%; height:auto; }}
.trace {{ fill:none; stroke:var(--fg); stroke-width:1.5; }}
.rising {{ fill:var(--rise); }} .easing {{ fill:var(--ease); }} .steady {{ fill:var(--steady); }}
.hatch {{ stroke:var(--muted); stroke-width:1; }}
.lbl, .tag {{ fill:var(--muted); font-size:11px; }}
table {{ border-collapse:collapse; }} td, th {{ padding:2px 10px; border-bottom:1px solid var(--steady); text-align:left; }}
</style></head><body>
<h1>Tension cue by rank</h1>
<p>{html.escape(title)}. Every rank sees the identical samples.</p>
{''.join(svg)}
<p>{legend}</p>
<table><tr><th>rank</th><th>tier</th><th>trend window</th><th>minimum hold</th><th>level bar</th><th>recent peak</th></tr>{rows_html}</table>
</body></html>
"""


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--log", help="private F02-probe log; omit for the synthetic fight")
    ap.add_argument("--fight", type=int, default=1, help="hooked fight number within --log (1-based)")
    ap.add_argument("--ranks", default="0,4", help="comma-separated ranks 0..4 (default 0,4)")
    ap.add_argument("--landings", help="comma-separated landing counts, mapped with the F04 trial table")
    ap.add_argument("--interruptions", action="store_true", help="synthetic fight with NaN, pause, gap, jump and reload")
    ap.add_argument("--step", type=int, default=250, help="text timeline step in game ms")
    ap.add_argument("--play", type=float, default=0.0, help="animate at this speed (1 = real time)")
    ap.add_argument("--html", type=Path, help="also write a self-contained page here (keep real-log pages private)")
    a = ap.parse_args(argv)
    if a.landings:
        sys.path.append(str(HERE.parent / "reeling"))
        import skill
        ranks = [skill.rank_for(int(n)).rank for n in a.landings.split(",")]
    else:
        ranks = [int(r) for r in a.ranks.split(",")]
    for r in ranks:
        if r not in D.RANKS:
            raise SystemExit("ranks are 0..4")
    if a.log:
        rows = next(P.stream([a.log]))[1]
        title = f"Private log, hooked fight {a.fight}"
    else:
        rows = synthetic_rows(a.interruptions)
        title = "Synthetic fight" + (" with interruptions" if a.interruptions else "")
    s, e = select(rows, a.fight, whole=not a.log)
    text(rows, s, e, ranks, a.step, play=a.play)
    if a.html:
        a.html.parent.mkdir(parents=True, exist_ok=True)
        a.html.write_text(page(rows, s, e, ranks, title))
        print(f"wrote {a.html}")


if __name__ == "__main__":
    main()
