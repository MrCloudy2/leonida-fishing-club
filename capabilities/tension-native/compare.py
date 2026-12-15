"""F05b · Offline comparison harness: hidden, rank 0 and rank 4 on the same input, native and Python.

Without --log it uses the deterministic synthetic fight with every interruption. With --log it
reads private F02-probe logs read-only, and every output must go under ignored captures/ or
.build/. For each input it

1. replays the identical sample stream through display.py and the native cue at every rank
   and counts identical views (bit-for-bit, see differential.py),
2. summarises what each rank shows (shown share of hooked samples, hidden reasons),
3. measures native cost and how often the draw list changes at 60 frames per second,
4. renders contact sheets of hidden / rank 0 / rank 4 for one fight at game resolutions.

Only derived counts are printed or written. No raw rows are copied. Nothing touches the game.
"""
import argparse
from collections import Counter
import json
from pathlib import Path
import struct
import subprocess
import sys
import zlib

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent
sys.path.insert(0, str(HERE))

import differential as X  # noqa: E402

P = X.P
D = X.D
RES = "1280x720,1920x1080,2560x1440,3840x2160"


def recompress(path):
    """Rewrite a stored-deflate PNG from the native tool with zlib level 9 (same pixels)."""
    data = path.read_bytes()
    out, pos, idat = [data[:8]], 8, b""
    chunks = []
    while pos < len(data):
        n, kind = struct.unpack(">I4s", data[pos:pos + 8])
        body = data[pos + 8:pos + 8 + n]
        pos += 12 + n
        if kind == b"IDAT":
            idat += body
        else:
            chunks.append((kind, body))
    raw = zlib.decompress(idat)
    for kind, body in chunks:
        if kind == b"IEND":
            z = zlib.compress(raw, 9)
            out.append(struct.pack(">I", len(z)) + b"IDAT" + z + struct.pack(">I", zlib.crc32(b"IDAT" + z)))
        out.append(struct.pack(">I", len(body)) + kind + body + struct.pack(">I", zlib.crc32(kind + body)))
    path.write_bytes(b"".join(out))


def summarise(lines, hooked):
    """Shown share and hidden reasons over samples whose phase was hooked."""
    shown, reasons = 0, Counter()
    for line, h in zip(lines, hooked):
        if not h:
            continue
        cells = line.split()
        if cells[0] == "1":
            shown += 1
        else:
            reasons[cells[1]] += 1
    n = sum(hooked)
    return {"hooked_samples": n, "shown": round(shown / n, 4) if n else None, "hidden": dict(reasons)}


def bench(tool, ops_path):
    res = subprocess.run([str(tool), "bench", "--ops", str(ops_path), "--repeat", "50"], capture_output=True,
                         text=True, check=True)
    rows = {}
    for line in res.stdout.splitlines()[2:]:
        c = line.split()
        rows[int(c[0])] = {"feed_ns": float(c[1]), "frame_ns": float(c[2]), "paint_us_1080p": float(c[3]),
                           "items_mean": float(c[4]), "items_max": int(c[5]), "list_changes_per_min": float(c[6])}
    return rows


def under_ignored(path):
    p = path.resolve()
    return any(p.is_relative_to(ROOT / d) for d in ("captures", ".build"))


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--log", action="append", default=[], help="private F02-probe log (read-only); repeatable")
    ap.add_argument("--fight", type=int, default=1, help="fight to render, numbered across all logs")
    ap.add_argument("--out", type=Path, default=ROOT / ".build" / "tension-native" / "compare")
    ap.add_argument("--res", default=RES)
    ap.add_argument("--tool", type=Path, default=X.TOOL)
    ap.add_argument("--no-preview", action="store_true")
    ap.add_argument("--quiet", action="store_true", help="print only the summary path")
    a = ap.parse_args(argv)
    if a.log and not under_ignored(a.out):
        raise SystemExit("outputs from private logs must stay under captures/ or .build/")
    a.out.mkdir(parents=True, exist_ok=True)

    inputs = []
    if a.log:
        for label, rows in P.stream(a.log):
            inputs.append((label.split(":", 1)[0], rows))
    else:
        rows = list(P.R.parse(X.S.log_lines(X.S.fight(duration=26000, events=(
            (3000, "nan"), (5000, "pause"), (7000, "gap"), (9000, "jump"), (11000, "reload"))))))
        inputs.append(("synthetic", rows))

    summary = {"inputs": [], "ranks": {}, "fights": 0, "samples": 0}
    per_rank = {r: {"lines": 0, "equal": 0, "shown": 0, "hooked": 0, "hidden": Counter()} for r in D.RANKS}
    fights = []
    for label, rows in inputs:
        ops = X.rows_to_ops(rows)
        hooked = [r is not None and r.phase == D.HOOKED and r.source == "F02" for r in rows]
        fs = P.fights(rows)
        summary["inputs"].append({"input": label, "rows": len(rows), "hooked_fights": len(fs)})
        summary["fights"] += len(fs)
        summary["samples"] += len(rows)
        fights += [(rows, s, e) for s, e in fs]
        for r in D.RANKS:
            want, got = X.reference(ops, r), X.native(ops, r, a.tool)
            pr = per_rank[r]
            pr["lines"] += len(want)
            pr["equal"] += sum(1 for x, y in zip(want, got) if x == y) if len(want) == len(got) else 0
            s = summarise(got, hooked)
            pr["hooked"] += s["hooked_samples"]
            pr["shown"] += round((s["shown"] or 0) * s["hooked_samples"])
            pr["hidden"].update(s["hidden"])
    for r, pr in per_rank.items():
        summary["ranks"][r] = {"identical_views": f'{pr["equal"]}/{pr["lines"]}',
                               "shown_share_of_hooked_samples": round(pr["shown"] / pr["hooked"], 4) if pr["hooked"] else None,
                               "hidden_reasons": dict(pr["hidden"])}
    if not fights:
        raise SystemExit("no hooked fight in the input")
    if not 1 <= a.fight <= len(fights):
        raise SystemExit(f"--fight must be 1..{len(fights)}")
    rows, s, e = fights[a.fight - 1]
    if not a.log:
        s, e = fs[0][0], fs[-1][1]          # the synthetic reload splits one cast into blocks
    lo = max(0, s - 8)
    ops_path = a.out / "fight.ops"          # derived samples only; stays in the ignored output
    ops_path.write_text(X.render(X.rows_to_ops(rows[lo:min(len(rows), e + 4)])))
    summary["cost"] = bench(a.tool, ops_path)
    if not a.no_preview:
        res = subprocess.run([str(a.tool), "preview", "--ops", str(ops_path), "--out", str(a.out), "--res", a.res],
                             capture_output=True, text=True, check=True)
        for png in sorted(a.out.glob("*.png")):
            recompress(png)
        summary["preview"] = sorted(p.name for p in a.out.glob("*.png"))
        summary["frame_hashes"] = "hashes.txt"
        if not a.quiet:
            print(res.stdout, end="")
    (a.out / "summary.json").write_text(json.dumps(summary, indent=1) + "\n")
    bad = [r for r, pr in per_rank.items() if pr["equal"] != pr["lines"]]
    if not a.quiet:
        print(json.dumps({k: summary[k] for k in ("inputs", "ranks", "cost")}, indent=1))
    print(f"wrote {a.out / 'summary.json'}")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
