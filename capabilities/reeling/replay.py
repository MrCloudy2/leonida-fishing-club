"""Read private F04b logs offline. No interpolation or game output."""
from collections import Counter
from dataclasses import dataclass
import argparse
import math
from statistics import median

from skill import rank_for


@dataclass(frozen=True)
class Sample:
    ms: int
    timer: int
    epoch: int
    mode: int
    phase: int
    flags: int
    rod: int
    active: int
    amount: float
    speed: float
    coefficient: float
    line: float
    stick: int


def rows(lines):
    for line in lines:
        if "F04b " not in line:
            continue
        payload = line.split("F04b ", 1)[1]
        if not payload.startswith("row "):
            yield None  # restart, stop or fault
            continue
        fields = payload[4:].strip().split(",")
        try:
            if len(fields) != 13:
                raise ValueError
            yield Sample(*map(int, fields[:8]), *map(float, fields[8:12]), int(fields[-1]))
        except ValueError:
            yield None


def signal(r, *, check_pad=True):
    if r is None or r.phase not in (8, 9):
        return "outside"
    if (r.mode not in (0, 1) or r.epoch <= 0 or r.rod < 0
            or not all(map(math.isfinite, (r.amount, r.speed, r.coefficient, r.line)))
            or r.line <= 0 or not 0.01 < r.coefficient < 100):
        return "missing"
    if r.rod & 2:
        return "break"
    if r.rod not in (0, 8) or (check_pad and not 0 <= r.stick <= 46341):
        return "ambiguous"
    if r.phase == 8:
        return "lure"
    if r.flags == 0 and r.active == 0 and r.amount == 0:
        return "idle"
    if r.active == 1 and r.flags == 2 and r.amount < 0 and r.amount == -r.speed:
        return "outward"
    if r.active == 1 and r.flags == 1 and r.amount > 0 and r.amount == r.speed:
        # Setting 0 is also the engine fallback. Require corroborating stick motion.
        if check_pad and r.mode == 0 and r.stick < 16384:
            return "ambiguous"
        return "inward"
    return "ambiguous"


def interval(a, b, *, check_pad=True):
    if a is None or b is None:
        return "interruption"
    if not 0 < b.ms - a.ms <= 150:
        return "gap"
    if not 0 < b.timer - a.timer <= 150:
        return "pause"
    if (a.epoch, a.mode, a.phase, a.coefficient) != (b.epoch, b.mode, b.phase, b.coefficient):
        return "transition"
    left, right = signal(a, check_pad=check_pad), signal(b, check_pad=check_pad)
    if left != right:
        return "transition"
    if right in ("idle", "inward") and b.line > a.line:
        return "idle-lengthening" if right == "idle" else "opposed"
    if right == "inward" and b.line == a.line:
        return "stationary"
    return right


def project(a, b, free_roam=False):
    """Same signed reading for both ranks unless both endpoints qualify."""
    reason = interval(a, b)
    if reason == "inward" and free_roam is not True:
        reason = "unverified"
    if b is None or not math.isfinite(b.amount):
        return reason, None, None
    scale = rank_for(100).multiplier if reason == "inward" else 1.0
    return reason, b.amount * rank_for(0).multiplier, b.amount * scale


def report(samples, free_roam):
    counts = Counter()
    memory_candidates = Counter()
    totals = {}
    fights = {}
    phases = Counter()
    observations = {}
    coefficients = Counter()
    sequence = 0
    last = None
    for r in samples:
        reason, zero, four = project(last, r, free_roam)
        mode = r.mode if r else -1
        # Diagnostic only. Projection always uses the conservative checks.
        if interval(last, r, check_pad=False) == "inward":
            memory_candidates[mode] += 1
        if r:
            phases[mode, r.phase] += 1
            if r.phase in (8, 9, 11):
                observed = observations.setdefault((mode, r.phase), Counter())
                if math.isfinite(r.amount):
                    direction = "positive" if r.amount > 0 else "negative" if r.amount < 0 else "zero"
                    observed[direction] += 1
                if r.phase == 9 and r.rod >= 0 and r.rod & 8:
                    observed["rod-bit3"] += 1
            if math.isfinite(r.coefficient):
                coefficients[r.coefficient] += 1
        if r and r.phase == 9:
            if not last or (last.epoch, last.mode, last.phase) != (r.epoch, mode, 9):
                sequence += 1
                fights[sequence] = (mode, [], Counter())
            _, stick, events = fights[sequence]
            events[reason] += 1
            if r.rod >= 0 and r.rod & 8:
                events["rod-bit3"] += 1
            if signal(r) == "inward" and r.stick >= 0:
                stick.append(r.stick)
        last = r
        counts[mode, reason] += 1
        if reason == "inward":
            n, low, high = totals.get(mode, (0, 0, 0))
            totals[mode] = n + 1, low + zero, high + four
    print("mode/phase sample counts", dict(phases))
    print("memory-only candidate intervals by mode", dict(memory_candidates))
    print("coefficient counts", dict(coefficients))
    for key, observed in sorted(observations.items()):
        print("observed mode/phase", *key, dict(observed))
    for index, (mode, stick, events) in fights.items():
        typical = median(stick) if stick else "unknown"
        print(f"phase9 block {index} mode {mode} inward stick median {typical}", dict(events))
    for key, n in sorted(counts.items()):
        print(*key, n)
    for mode, (n, low, high) in sorted(totals.items()):
        print(f"mode {mode} eligible {n} projected mean input rank0={low/n:.6g} rank4={high/n:.6g}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("log", type=argparse.FileType("r"))
    parser.add_argument("--free-roam", action="store_true", help="operator confirms free-roam data only")
    args = parser.parse_args()
    report(rows(args.log), args.free_roam)
