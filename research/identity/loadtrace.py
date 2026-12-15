"""S05 offline correlation validator for one proposed diagnostic trace.

A confirmation needs one port request token carried from a successful story
payload result to a title-side success callback after deserialization, in
one process epoch, with gap-free sequence coverage. Reads, world changes,
fades, thread re-election and delivery alone are hints. Nothing here reads
live files. The S02 and S04 adapters emit aggregates only.
"""
import argparse
from collections import Counter
from dataclasses import dataclass
from decimal import Decimal
import json
from pathlib import Path

PORT = {"submit", "complete", "cancel", "result", "abandon"}
TITLE = {"activate"}
HOST = {"epoch", "lost", "timeout", "end"}
# Anything observable without the proposed hooks. Never promotes a request.
HINTS = {"fs_payload", "fs_header", "fs_destination", "loading", "fade", "playing",
         "inactive", "world_change", "player_changed", "thread_new", "thread_stop",
         "thread_repeat", "save_status", "heartbeat", "gap_hint"}
RESULTS = {"ok", "buffer_too_small", "abort", "error"}
OPEN = ("pending", "delivered")


@dataclass(frozen=True)
class Verdict:
    outcome: str  # hint, ignored, pending, delivered, confirmed, rejected, unknown
    reason: str
    req: int | None = None


class Request:
    def __init__(self, slot, blob, t):
        self.slot, self.blob, self.t = slot, blob, t
        self.state, self.digest, self.delivered_at = "pending", None, None
        self.cancel_requested = False


def record(row):
    """Fixture rows are [t, src, epoch, seq, kind, {fields}]. Files use dicts."""
    if isinstance(row, dict):
        return dict(row)
    t, src, epoch, seq, kind, *rest = row
    return dict(t=t, src=src, epoch=epoch, seq=seq, kind=kind, **(rest[0] if rest else {}))


class Trace:
    def __init__(self):
        self.epochs, self.epoch = set(), None
        self.last = -1
        self.expect, self.seen = {}, {}
        self.requests, self.high = {}, 0
        self.latest_delivered = None
        self.confirmed, self.contested = [], set()
        self.counts = Counter()

    def invalidate(self, why):
        for req, r in self.requests.items():
            if r.state in OPEN:
                r.state = "unknown"
                self.counts["invalidated"] += 1
        self.latest_delivered = None
        return Verdict("unknown", why)

    def poison(self, req, why):
        r = self.requests.get(req)
        if r is not None:
            if r.state == "activated":
                self.contested.add((self.epoch, req))
            r.state = "poisoned"
        self.counts["rejected"] += 1
        return Verdict("rejected", why, req)

    def reject(self, why, req=None):
        self.counts["rejected"] += 1
        return Verdict("rejected", why, req)

    def step(self, row):
        e = record(row)
        kind, src, t = e.get("kind"), e.get("src"), e.get("t")
        if type(t) is not int or t < 0:
            return self.invalidate("invalid clock")
        if t < self.last:
            return self.invalidate("clock regression")
        tie = t == self.last
        self.last = t

        if kind in HINTS:
            self.counts["hint"] += 1
            return Verdict("hint", "observation only")
        if kind == "epoch":
            if src != "host" or not isinstance(e.get("epoch"), str) or not e["epoch"]:
                return self.reject("invalid epoch")
            self.invalidate("new epoch")
            if e["epoch"] in self.epochs:
                # Epochs are not unique, so no earlier claim in it stands.
                self.contested |= {c[:2] for c in self.confirmed if c[0] == e["epoch"]}
                self.epoch = None
                return self.reject("epoch reuse")
            self.epochs.add(e["epoch"])
            self.epoch, self.seen = e["epoch"], {}
            self.expect = {"port": 1, "title": 1}
            self.requests, self.high = {}, 0
            return Verdict("ignored", "coverage begins")
        if self.epoch is None:
            return Verdict("unknown", "no coverage")
        if e.get("epoch") != self.epoch:
            return self.reject("stale or foreign epoch", e.get("req"))
        if kind == "lost":
            self.expect = {}
            return self.invalidate("coverage lost")
        if kind == "end":
            return self.invalidate("capture ended")

        if kind in PORT and src != "port" or kind in TITLE and src != "title":
            return self.reject("wrong source for " + str(kind), e.get("req"))
        if kind not in PORT | TITLE | {"timeout"}:
            return self.reject("unknown kind")
        seq = e.get("seq")
        if kind != "timeout":
            if type(seq) is not int or seq <= 0:
                return self.reject("missing sequence")
            key = src, seq
            body = json.dumps(e, sort_keys=True)
            if key in self.seen:
                if self.seen[key] == body:
                    self.counts["duplicate"] += 1
                    return Verdict("ignored", "duplicate record")
                self.expect = {}
                return self.invalidate("conflicting record")
            self.seen[key] = body
            want = self.expect.get(src)
            if want is not None and seq < want:
                return self.invalidate("reordered record")
            gap = want is not None and seq > want
            self.expect[src] = seq + 1
            if gap:
                self.invalidate("sequence gap")

        req = e.get("req")
        if type(req) is not int or req <= 0:
            return self.reject("missing request token")
        if kind == "submit":
            slot = e.get("slot")
            if req <= self.high:
                return self.poison(req, "request token reuse")
            self.high = req
            if type(slot) is not int or not 0 <= slot <= 15:
                return self.reject("invalid slot", req)
            self.requests[req] = Request(slot, e.get("blob"), t)
            return Verdict("pending", "submitted", req)

        r = self.requests.get(req)
        if r is None:
            return self.reject("unknown request", req)
        if r.state == "activated":
            return self.poison(req, "event after activation")
        if r.state not in OPEN:
            return self.reject("request already " + r.state, req)

        if kind == "timeout":
            r.state = "timeout"
            return Verdict("unknown", "timeout", req)
        if kind == "complete":
            if e.get("hr") not in RESULTS:
                return self.poison(req, "invalid result code")
            if e["hr"] in ("abort", "error"):
                r.state = "failed" if e["hr"] == "error" else "canceled"
                return Verdict("unknown", "completed with " + e["hr"], req)
            return Verdict(r.state, "completed, not delivered", req)
        if kind == "cancel":
            if e.get("effective") is True:
                if r.state == "delivered":
                    return self.poison(req, "cancel after delivery")
                r.state = "canceled"
                return Verdict("unknown", "canceled", req)
            r.cancel_requested = True
            return Verdict(r.state, "late cancel requested", req)
        if kind == "abandon":
            r.state = "abandoned"
            return Verdict("unknown", "result discarded", req)
        if kind == "result":
            hr = e.get("hr")
            if hr == "buffer_too_small":
                return Verdict(r.state, "retryable small buffer", req)
            if hr not in RESULTS:
                return self.poison(req, "invalid result code")
            if hr != "ok":
                r.state = "failed"
                return Verdict("unknown", "result " + hr, req)
            if r.state == "delivered":
                return self.poison(req, "second delivery")
            digest = e.get("digest")
            if r.blob != "payload" or e.get("blob") != "payload":
                r.state = "not_story"
                return Verdict("unknown", "not a story payload", req)
            if type(e.get("count")) is not int or e["count"] < 1 or not isinstance(digest, str) or not digest:
                r.state = "failed"
                return Verdict("unknown", "empty or unlabelled result", req)
            r.state, r.digest, r.delivered_at = "delivered", digest, t
            self.latest_delivered = req
            return Verdict("delivered", "payload delivered, not applied", req)

        # activate
        if e.get("phase") != "post_deserialize":
            return self.poison(req, "not after deserialization")
        branch = e.get("branch")
        if branch in ("failure", "cancel"):
            r.state = "failed" if branch == "failure" else "canceled"
            return Verdict("unknown", "title " + branch, req)
        if branch != "success":
            return self.poison(req, "no title success branch")
        if r.state != "delivered":
            return self.poison(req, "activation before delivery")
        if tie or t <= r.delivered_at:
            return self.poison(req, "ambiguous ordering")
        if r.cancel_requested:
            return self.poison(req, "cancel raced completion")
        if e.get("slot") != r.slot:
            return self.poison(req, "wrong slot")
        if e.get("digest") != r.digest:
            return self.poison(req, "wrong payload")
        if self.latest_delivered != req:
            return self.poison(req, "stale activation")
        rivals = [q for q, o in self.requests.items()
                  if q != req and o.blob == "payload" and o.state in OPEN]
        if rivals:
            for q in rivals:
                self.poison(q, "competing request")
            return self.poison(req, "competing request")
        r.state = "activated"
        self.latest_delivered = None
        self.confirmed.append((self.epoch, req, r.slot, r.digest))
        return Verdict("confirmed", "token-bound title activation", req)

    def summary(self):
        supported = [c for c in self.confirmed if c[:2] not in self.contested]
        return dict(supported=len(supported), contested=len(self.contested),
                    slots=[c[2] for c in supported], **{k: self.counts[k] for k in
                    ("hint", "rejected", "invalidated", "duplicate")})


def run(rows):
    trace = Trace()
    verdicts = [trace.step(row) for row in rows]
    return verdicts, trace.summary()


# Heuristic pairs are what a speculative reader would accept: a story payload
# read followed by a world or gameplay hint. Counted only to show rejection.
WORLD = {"playing", "world_change", "player_changed", "thread_new"}


def heuristic_pairs(rows):
    pairs, armed = 0, False
    for e in map(record, rows):
        if e["kind"] == "fs_payload":
            armed = True
        elif armed and e["kind"] in WORLD:
            pairs, armed = pairs + 1, False
    return pairs


def s02_rows(stream, epoch):
    yield dict(t=0, src="host", epoch=epoch, kind="epoch")
    for line in stream:
        stamp, kind, value = line.split()
        ticks = Decimal(stamp) * 100  # S02 rounds to centiseconds
        if ticks < 0 or ticks != int(ticks):
            raise ValueError("invalid watcher clock")
        mapped = {"payload": "fs_payload", "header": "fs_header",
                  "destination": "fs_destination"}.get(kind)
        if kind not in {"ready", "payload", "header", "new-container", "destination"}:
            raise ValueError("unexpected watcher event")
        if mapped:
            yield dict(t=int(ticks) * 10 + 1, src="host", epoch=epoch, kind=mapped)


S04_HINTS = {"thread_new", "thread_stop", "thread_repeat"}


def s04_rows(stream, epoch):
    rows = [json.loads(line) for line in stream]
    base = rows[0][0] if rows else 0
    yield dict(t=0, src="host", epoch=epoch, kind="epoch")
    for tick, kind, slot in rows:
        phase = kind.split()[0]
        if kind == "payload":
            mapped = "fs_payload"
        elif kind == "header":
            mapped = "fs_header"
        elif kind == "gap":
            mapped = "gap_hint"
        elif kind in S04_HINTS or phase in {"loading", "fade", "playing", "inactive"}:
            mapped = kind if kind in S04_HINTS else phase
        elif kind in {"ready", "start", "watch_end", "log_lost", "new-container", "destination"}:
            continue
        else:
            raise ValueError("unexpected live evidence")
        yield dict(t=tick - base + 1, src="host", epoch=epoch, kind=mapped)


def evidence(directory):
    """Aggregate replay of private captures. No timestamps, paths or labels."""
    sources = [(f"s02-{run}", directory / f"{run}.events", s02_rows)
               for run in ("run1", "run2", "run2b", "run3")]
    sources += [("s04-first", directory / "s04" / "first.events", s04_rows),
                ("s04-controlled", directory / "s04" / "events", s04_rows)]
    for name, path, adapt in sources:
        if not path.exists():
            yield dict(stream=name, available=False)
            continue
        with path.open() as f:
            rows = list(adapt(f, name))
        kinds = Counter(r["kind"] for r in rows)
        _, summary = run(rows)
        yield dict(stream=name, available=True, story_reads=kinds["fs_payload"],
                   port_results=0, title_activations=0,
                   heuristic_pairs=heuristic_pairs(rows),
                   supported=summary["supported"],
                   verdict="no pair: token-bound delivery and activation absent")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="action")
    check = sub.add_parser("check", help="validate one JSONL trace in the S05 contract")
    check.add_argument("trace", type=Path)
    real = sub.add_parser("evidence", help="aggregate replay of private S02/S04 captures")
    real.add_argument("captures", type=Path)
    args = parser.parse_args()
    if args.action == "check":
        with args.trace.open() as f:
            print(json.dumps(run(json.loads(line) for line in f if line.strip())[1]))
    elif args.action == "evidence":
        for report in evidence(args.captures):
            print(json.dumps(report))
    else:
        fixtures = json.loads(Path(__file__).with_name("loadtrace.json").read_text())
        for name, case in fixtures.items():
            summary = run(case["rows"])[1]
            status = "ok" if summary["supported"] == case["supported"] else "MISMATCH"
            print("synthetic", name, "supported", summary["supported"], status)


if __name__ == "__main__":
    main()
