"""S03 offline only. S02 logs have no way to emit a title completion."""
import argparse
from collections import Counter
from dataclasses import dataclass, replace
from decimal import Decimal
from itertools import groupby
import json
from pathlib import Path
import re


@dataclass(frozen=True)
class Result:
    outcome: str
    reason: str
    source: int | None = None
    candidate: int | None = None
    destination: int | None = None


class Replay:
    """One ordered stream. Operation numbers increase across all capture epochs."""
    def __init__(self):
        self.last = -1
        self.high = 0
        self.online = False
        self.destination = None
        self.seen = {}
        self.invalidate("no coverage")

    def invalidate(self, why):
        self.pending = None
        self.delivered = False
        self.state = Result("unknown", why, destination=self.destination)
        return self.state

    def step(self, tick, kind, slot=None, op=None, checkpoint=None, cash=None):
        # cash is deliberately ignored, including on a known checkpoint return.
        if type(tick) is not int or tick < 0 or tick < self.last:
            self.online = False
            return self.invalidate("clock regression")
        if tick == self.last and kind in ("begin", "delivered", "synthetic_applied"):
            self.online = False
            return self.invalidate("ambiguous ordering")
        self.last = tick
        if kind in ("ready", "lost", "restart"):
            self.online = kind == "ready"
            self.destination = None
            return self.invalidate("awaiting slot evidence" if self.online else kind)
        if not self.online:
            return self.invalidate("no coverage")
        if kind in ("gap", "cancel", "failed", "sweep", "timeout"):
            return self.invalidate(kind)
        if kind in ("header", "heartbeat", "fade", "quiet", "save_status", "new-container"):
            return self.state
        if type(slot) is not int or not 0 <= slot <= 15:
            return self.invalidate("missing or invalid slot")
        if kind in ("destination", "autosave"):
            self.destination = slot
            self.state = replace(self.state, destination=slot)
            return self.state
        if kind == "payload":
            if self.pending and self.pending[0] != slot:
                return self.invalidate("competing read")
            if not self.pending:
                self.state = Result("candidate", "unbound payload", candidate=slot,
                                    destination=self.destination)
            return self.state

        if type(op) is not int or op <= 0 or not isinstance(checkpoint, str) or not checkpoint:
            return self.invalidate("missing operation or checkpoint")
        key = slot, op, checkpoint
        if kind == "begin":
            if op <= self.high:
                return self.invalidate("reused operation")
            self.high = op
            self.invalidate("load started")
            self.pending = key
            return self.state
        if key != self.pending:
            self.high = max(self.high, op)
            return self.invalidate("unmatched or reordered operation")
        if kind == "delivered":
            self.delivered = True
            self.state = Result("candidate", "payload delivered", candidate=slot,
                                destination=self.destination)
            return self.state
        if kind != "synthetic_applied" or not self.delivered:
            return self.invalidate("no ordered independent completion")
        history = self.seen.setdefault(slot, [])
        why = "synthetic title applied"
        if checkpoint in history and checkpoint != history[-1]:
            why += " (known checkpoint return)"
        history.append(checkpoint)
        self.pending = None
        self.delivered = False
        self.state = Result("confirmed", why, source=slot, destination=self.destination)
        return self.state


def synthetic(rows):
    replay = Replay()
    for row in rows:
        yield replay.step(*row)


def watcher(lines):
    """S02 monotonic seconds, rounded to centiseconds. Preserve ties as a batch."""
    def parse():
        for line in lines:
            stamp, kind, value = line.split()
            if kind not in {"ready", "payload", "header", "new-container", "destination"}:
                raise ValueError("unexpected watcher event")
            ticks = Decimal(stamp) * 100
            if ticks < 0 or ticks != int(ticks):
                raise ValueError("invalid watcher clock")
            slot = None if value == "-" else int(value)
            if (kind == "ready") != (slot is None) or (slot is not None and not 0 <= slot <= 15):
                raise ValueError("invalid slot")
            yield int(ticks), kind, slot

    replay = Replay()
    for tick, batch in groupby(parse(), key=lambda event: event[0]):
        events = list(batch)
        slots = {s for _, k, s in events if k == "payload"}
        for _, kind, slot in events:
            if kind == "payload" and len(slots) > 1:
                result = replay.step(tick, "sweep")
            else:
                result = replay.step(tick, kind, slot)
            yield kind, slot, result
    yield "end", None, replay.invalidate("capture ended")


def evidence(directory):
    # The second log is a partial copy of the third in S02. Never concatenate them.
    prefix = (directory / "run2.log").read_bytes()
    if not (directory / "run2b.log").read_bytes().startswith(prefix):
        raise ValueError("unexpected overlapping log")
    for run in ("run1", "run2", "run2b", "run3"):
        with (directory / (run + ".events")).open() as stream:
            events = list(watcher(stream))
        counts = Counter(k for k, _, _ in events)
        reads = Counter(r.outcome for k, _, r in events if k == "payload")
        yield dict(stream=run, headers=counts["header"], reads=counts["payload"],
                   candidates=reads["candidate"], unknown=reads["unknown"],
                   candidate_slots=[r.candidate for k, _, r in events
                                    if k == "payload" and r.outcome == "candidate"],
                   confirmed=reads["confirmed"],
                   destinations=[s for k, s, _ in events if k == "destination"],
                   end=events[-1][2].reason)
    for run in ("run1", "run2b", "run3"):
        lines = (directory / (run + ".log")).read_text(errors="replace").splitlines()
        hints = Counter()
        for line in lines:
            m = re.search(r"ViceMenu: Lua Identity: S02 (candidate|unknown (?:loading|fade|gap))\b", line)
            if m:
                hints[m[1]] += 1
        yield dict(stream=run, wall_clock_only=dict(hints), alignment="unknown")

    # Stopped snapshots have an ordinal order only, no link to a title operation.
    snapshots = directory / "compare.txt"
    if snapshots.exists():
        history = {}
        for line in snapshots.read_text().splitlines():
            step, slot, label, *_ = line.split()
            if label == "unknown":
                continue
            seen = history.setdefault(int(slot), [])
            if seen and seen[-1] != label:
                yield dict(snapshot=int(step), slot=int(slot),
                           content="return" if label in seen else "changed",
                           load="unknown")
            seen.append(label)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--s02", type=Path, help="directory of saved S02 logs only")
    args = parser.parse_args()
    if args.s02:
        for report in evidence(args.s02):
            print(json.dumps(report))
    else:
        fixtures = json.loads(Path(__file__).with_name("loads.json").read_text())
        for name, rows in fixtures.items():
            results = list(synthetic(rows))
            sources = [r.source for event, r in zip(rows, results)
                       if event[1] == "synthetic_applied" and r.outcome == "confirmed"]
            print("synthetic", name, "confirmed sources", sources, "final", results[-1])


if __name__ == "__main__":
    main()
