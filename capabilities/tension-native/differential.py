"""F05b · Differential test: the native cue against the merged Python reference, every rank.

Builds op streams (samples, rank changes and between-sample frame queries), runs them through
capabilities/tension/display.py and through the native `tool ops`, and requires identical
output lines. Floats are printed with %.17g on both sides, so equality is bit for bit.

Streams: the F05 synthetic fights in both hold settings with every interruption type, and
seeded fuzz with long gaps, exact gap edges, pauses, clock reversals, NaN, infinities,
out-of-range values, exact jump edges, reloads, mode and task changes, unsupported rows,
valid and invalid rank changes during a cast, 1 ms ticks and very large timers.
No game data. Private logs go through compare.py instead.
"""
import argparse
import math
from pathlib import Path
import random
import subprocess
import sys

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent / "tension"))
sys.path.append(str(HERE.parent / "reeling"))

import display as D  # noqa: E402
import replay as P  # noqa: E402
import synthetic as S  # noqa: E402

TOOL = HERE.parent.parent / ".build" / "tension-native" / "tool"


def fmt(x):
    return "%.17g" % x


def view_line(v):
    return " ".join([
        "1" if v.shown else "0", v.reason, "None" if v.rank is None else str(v.rank), str(v.tier),
        str(v.direction), str(v.strength),
        "None" if v.level is None else fmt(v.level), "None" if v.peak is None else fmt(v.peak),
        "None" if v.peak_age_ms is None else str(v.peak_age_ms)])


def sample_op(s):
    return f"F {s.timer} {s.wall} {s.epoch} {s.mode} {s.phase} {s.tension!r} {1 if s.supported else 0}"


def reference(ops, rank):
    """Expected output lines from display.py for one op stream."""
    cue, out = D.TensionCue(rank), []
    for op in ops:
        if op[0] == "F":
            out.append(view_line(cue.feed(op[1])))
        elif op[0] == "A":
            out.append(view_line(cue.at(op[1])))
        else:
            try:
                cue.set_rank(op[1])
                out.append("R 1")
            except ValueError:
                out.append("R 0")
    return out


def render(ops):
    lines = []
    for op in ops:
        if op[0] == "F":
            lines.append(sample_op(op[1]))
        else:
            lines.append(f"{op[0]} {op[1]}")
    return "\n".join(lines) + "\n"


def native(ops, rank, tool=TOOL):
    res = subprocess.run([str(tool), "ops", "--rank", str(rank)], input=render(ops), capture_output=True,
                         text=True, check=True)
    return res.stdout.splitlines()


def rows_to_ops(rows):
    """F02-probe rows (R.Row or None at a boundary) as ops, exactly as replay.views feeds them."""
    out = []
    for r in rows:
        if r is None:
            out.append(("F", D.Sample(0, 0, 0, -1, -1, math.nan, False)))
        else:
            out.append(("F", P.sample(r)))
    return out


def synthetic_streams():
    """The F05 synthetic fights: both hold settings, clean and with every interruption."""
    events = ((3000, "nan"), (5000, "pause"), (7000, "gap"), (9000, "jump"), (11000, "reload"),
              (13000, "mode"), (15000, "unsupported"), (17000, "gap"), (19000, "pause"))
    out = {}
    for mode in (0, 1):
        for name, ev in (("clean", ()), ("events", events)):
            rows = list(P.R.parse(S.log_lines(S.fight(duration=26000, mode=mode, events=ev, seed=11 + mode))))
            out[f"synthetic-{name}-mode{mode}"] = rows_to_ops(rows)
    return out


def fuzz(seed, n=4000):
    """A seeded stream that walks through every hiding condition and rank change."""
    rng = random.Random(seed)
    ops, timer, wall, epoch, mode, phase, value = [], 10_000 + seed, 2_000_000, 1, 1, 9, 20
    big = rng.random() < 0.3
    if big:
        timer += 2 ** 40
        wall += 2 ** 41
    fine = rng.random() < 0.25          # 1-5 ms ticks: fills the windows with many points
    for k in range(n):
        step = rng.randint(1, 5) if fine else rng.randint(40, 75)
        timer += step
        wall += step
        tension = value / 100
        supported = True
        e = rng.random()
        if e < 0.010:
            gap = rng.choice((150, 151, 300, 2000, 60_000))
            timer += gap - step
            wall += gap - step
        elif e < 0.018:
            timer -= step                      # paused: game timer stands still
        elif e < 0.022:
            timer -= rng.randint(step, 500)    # game clock reversed
        elif e < 0.026:
            wall -= step + rng.randint(0, 1)   # wall clock did not advance
        elif e < 0.030:
            tension = math.nan
        elif e < 0.033:
            tension = rng.choice((math.inf, -math.inf, -0.01, 1.01, -0.0, 1.0))
        elif e < 0.038:
            tension = min(1.0, max(0.0, tension + rng.choice((0.1, -0.1, 0.11, 0.1000000001, 0.5))))
        elif e < 0.042:
            epoch += 1
        elif e < 0.046:
            mode = rng.choice((0, 1, 2, -1))
        elif e < 0.052:
            phase = rng.choice((4, 9, 11, 9, 9))
        elif e < 0.055:
            supported = False
        elif e < 0.065:
            ops.append(("R", rng.choice((0, 1, 2, 3, 4, -1, 5, 99))))
        if mode not in (0, 1) and rng.random() < 0.3:
            mode = 1
        if phase != 9 and rng.random() < 0.2:
            phase = 9
        ops.append(("F", D.Sample(timer, wall, epoch, mode, phase, tension, supported)))
        if rng.random() < 0.15:
            ops.append(("A", wall + rng.choice((0, 1, 50, 149, 150, 151, 400, -10))))
        # Random walk in 0.01 steps like the script: up by 2 during struggles, down by 3.
        if (k // 150) % 2 == 0:
            value = min(100, value + rng.choice((0, 0, 1, 2, 2, 3)))
        else:
            value = max(0, value - rng.choice((0, 1, 3, 3, 4)))
        if rng.random() < 0.02:
            value = rng.randint(0, 100)
    return ops


def scripted():
    """Hand-built edge cases: exact boundaries that random walks rarely hit."""
    ops, t = [], 1000
    def f(dt, dw=None, v=0.2, **kw):
        nonlocal t
        f.timer += dt
        f.wall += dt if dw is None else dw
        ops.append(("F", D.Sample(f.timer, f.wall, kw.get("epoch", 1), kw.get("mode", 1), kw.get("phase", 9), v,
                                   kw.get("supported", True))))
    f.timer, f.wall = 1000, 5000
    ops.append(("A", 0))                        # before any sample
    for k in range(30):
        f(55, v=round(0.1 + 0.01 * k, 2))
    f(150, v=0.4)                               # exactly the gap limit: not a gap
    f(151, v=0.4)                               # one more: a gap
    f(55, 150, v=0.41)                          # wall exactly at the limit
    f(55, 151, v=0.42)                          # wall gap only
    f(0, 55, v=0.42)                            # pause
    f(-1, 55, v=0.42)                           # reversal
    f(55, 0, v=0.42)                            # wall stood still
    ops.append(("R", 4))                        # mid-cast rank change: next cast only
    for k in range(20):
        f(55, v=round(0.42 + 0.01 * k, 2))
    f(55, v=round(0.61 + 0.10, 2))              # exactly +0.10: allowed
    f(55, v=0.81 + 1e-9)                        # just over the jump
    f(55, v=1.0)
    f(55, v=1.0000000001)
    f(55, phase=11, v=0.0)                      # task ends: the rank change applies now
    for k in range(25):
        f(55, v=round(0.01 * k, 2))
    ops.append(("A", f.wall + 150))
    ops.append(("A", f.wall + 151))
    for bad in (-1, 5):
        ops.append(("R", bad))
    return ops


def all_streams(seeds):
    streams = synthetic_streams()
    streams["scripted"] = scripted()
    for s in seeds:
        streams[f"fuzz-{s}"] = fuzz(s)
    return streams


def check_profiles(tool=TOOL):
    lines = subprocess.run([str(tool), "profiles"], capture_output=True, text=True, check=True).stdout.splitlines()
    want = []
    for r in D.RANKS:
        p = D.PROFILES[r]
        want.append(f"{r} {p.tier} {p.window_ms} {p.hold_ms} {fmt(p.on_rate)} {fmt(p.off_rate)} "
                    f"[{','.join(fmt(x) for x in p.strength)}] {int(p.level)} {int(p.peak)} {p.slow_ms} {fmt(p.slow_rate)}")
    return lines == want, lines, want


def compare(streams, ranks=range(5), tool=TOOL):
    """Returns (checked lines, list of mismatches)."""
    total, bad = 0, []
    for name, ops in streams.items():
        # Python's set_rank rejects a float; the native op line carries an integer. Keep both sides honest.
        ops = [op for op in ops if not (op[0] == "R" and type(op[1]) is not int)]
        for r in ranks:
            want, got = reference(ops, r), native(ops, r, tool)
            total += len(want)
            if want != got:
                k = next((i for i, (a, b) in enumerate(zip(want, got)) if a != b), min(len(want), len(got)))
                bad.append((name, r, k, want[k] if k < len(want) else None, got[k] if k < len(got) else None))
    return total, bad


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--seeds", type=int, default=24, help="number of fuzz streams")
    ap.add_argument("--tool", type=Path, default=TOOL)
    ap.add_argument("--write-ops", type=Path, help="also write the synthetic event stream here for previews")
    a = ap.parse_args(argv)
    if sys.version_info < (3, 12):
        # CPython 3.12 made sum() over floats compensated; the native slope follows 3.12+.
        print("SKIPPED: the bit-for-bit reference needs Python 3.12 or newer")
        return 0
    ok, got, want = check_profiles(a.tool)
    if not ok:
        print("profile tables differ\n native:", *got, "\n python:", *want, sep="\n")
        return 1
    streams = all_streams(range(a.seeds))
    total, bad = compare(streams, tool=a.tool)
    shown = sum(1 for ops in streams.values() for op in ops if op[0] == "F")
    print(f"profiles equal; {len(streams)} streams, {shown} samples, {total} compared lines over 5 ranks")
    for name, r, k, want, got in bad[:10]:
        print(f"MISMATCH {name} rank {r} line {k}\n  python: {want}\n  native: {got}")
    if a.write_ops:
        a.write_ops.parent.mkdir(parents=True, exist_ok=True)
        a.write_ops.write_text(render(streams["synthetic-events-mode1"]))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
