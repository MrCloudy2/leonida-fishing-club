"""Fabricated F03 inputs in the archived formats, for controls and tests only.

    python3 research/selection/synthetic.py OUT --mode signal|null|cap [--seed 1]

signal  the hooked fish is always the last fish entity logged before the hook.
null    the hooked fish is logged first, then decoys of random species follow.
cap     like signal, but the logger stops after a few distinct entities, so the
        hooked fish is never logged (models the real 40-entity trace cap).

Each mode writes trace-1.txt and trace-2.txt (two sessions), club.txt and an
identical club-copy.txt, phase.txt and labels.csv. Every value is invented.
"""
import argparse
import random
import sys
from pathlib import Path

KEYS = ["C70D3751ADB2F360", "55583DCC6F7F4F4D", "8B19306E7F81E808", "C141C11066A12B8F"]
NAMES = ["Atlantic Spanish Mackerel", "Stoplight Parrotfish", "Common Snook", "Atlantic Spadefish"]
NOT_FISH = "0000000000ABCDEF"


def ts(ms):
    s, ms = divmod(ms, 1000)
    m, s = divmod(s, 60)
    h, m = divmod(m, 60)
    return f"[{h:02}:{m:02}:{s:02}.{ms:03}]"


def trace(rng, mode, start_ms, landings, cap):
    lines, labels, t = [], [], start_ms
    ent = 0
    for i in range(landings):
        t += 30000
        lines.append(f"{ts(t)} trace on: GET_ENTITY_MODEL")
        logged = 0
        species = rng.randrange(len(KEYS))
        hooked = f"aaaa{start_ms:x}:{i:04x}"

        def model(ent_id, key):
            nonlocal t, logged
            if logged >= cap:
                return
            logged += 1
            t += 700
            lines.append(f"{ts(t)} thread 7  GET_ENTITY_MODEL(entity {ent_id}) -> 0x{key}")

        model(f"bbbb:{ent:04x}", NOT_FISH)
        ent += 1
        decoys = [(f"cccc:{ent + j:04x}", KEYS[rng.randrange(len(KEYS))]) for j in range(4)]
        ent += 4
        if mode == "null":
            model(hooked, KEYS[species])
            for d in decoys:
                model(*d)
        else:
            for d in decoys:
                model(*d)
            model(hooked, KEYS[species])
        t += 2000
        lines.append(f"{ts(t)} thread 7  _0xD24BF2C8F2E87588(entity dddd:0001, 0.25)")  # angler, hook proxy
        t += 12000
        weight = round(rng.uniform(0.8, 2.5), 5)
        lines.append(f"{ts(t)} thread 7  GET_ENTITY_BONE_INDEX_BY_NAME(entity {hooked}, 1079470075) -> 22")
        lines.append(f"{ts(t)} thread 7  _0x214712413F4F66B0(entity {hooked}, 265458721, {weight})")
        labels.append((t + 5000, NAMES[species], round(weight * 16), "screenshot", "normal"))
        t += 3000
        lines.append(f"{ts(t)} trace off: GET_ENTITY_MODEL called 999 times, {logged} distinct calls logged")
    return lines, labels


def write(out, mode="signal", seed=1):
    rng = random.Random(seed)
    out = Path(out)
    out.mkdir(parents=True, exist_ok=False)
    cap = 3 if mode == "cap" else 40
    labels = []
    for n, start in ((1, 36000000), (2, 50400000)):
        lines, lab = trace(rng, mode, start, 6, cap)
        (out / f"trace-{n}.txt").write_text("\n".join(lines) + "\n")
        labels += lab
    # A trace-derived label: must never become ground truth.
    labels.append((labels[-1][0] + 1, NAMES[0], 20, "inferred from later entity match", "unknown"))
    with (out / "labels.csv").open("w") as f:
        f.write("local_time,species,oz,source,kind\n")
        for t, name, oz, src, kind in labels:
            f.write(f"{ts(t)[1:9]},{name},{oz},{src},{kind}\n")
    club = []
    for s, sid in enumerate(("111", "222")):
        club.append(f"{ts(60000000 + s * 1000)} ViceMenu: Lua Club: Club ready\t{sid}\tnext contract\tFirst Cast")
        for q in range(1, 4):
            k = KEYS[(s + q) % 2]
            t = 60000000 + s * 1000 + q * 60000
            club.append(f"{ts(t)} Fishing Club: #{q} model {k} 1.5{q} lb")
            club.append(f"{ts(t + 100)} ViceMenu: Lua Club: Landing\t{sid}\t{q}\t{k}\t1.5{q}\tpending\t0")
    (out / "club.txt").write_text("\n".join(club) + "\n")
    (out / "club-copy.txt").write_text("\n".join(club) + "\n")
    rows = []
    ms = 1000

    def row(phase, n=3):
        nonlocal ms
        for _ in range(n):
            ms += 50
            rows.append(f"{ts(ms)} F02 row {ms},{ms},0,1,{phase},0,0,0,nan,nan")

    for seq in ([4, 8, 4], [4, 8, 9, 11, -1], [4, 8, 9, 4], [4, 8, 9, 8, 9, 11, -1], [4, 8]):
        for ph in seq:
            row(ph)
    (out / "phase.txt").write_text("\n".join(rows) + "\n")
    return out


def main(argv=None):
    p = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    p.add_argument("out")
    p.add_argument("--mode", choices=("signal", "null", "cap"), default="signal")
    p.add_argument("--seed", type=int, default=1)
    a = p.parse_args(argv)
    print(write(a.out, a.mode, a.seed))
    return 0


if __name__ == "__main__":
    sys.exit(main())
