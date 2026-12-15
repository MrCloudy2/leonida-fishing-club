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
BRANCHES = {"success", "failure", "cancel"}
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


def whole(value, low=0, high=None):
    """Strict integer: bool is never an integer here."""
    return type(value) is int and value >= low and (high is None or value <= high)


def text(value):
    return isinstance(value, str) and bool(value)


def malformed(kind, e):
    """Schema of authoritative records. Returns a reason or None."""
    if not whole(e.get("req"), 1):
        return "missing request token"
    if kind == "submit" and not (whole(e.get("slot"), 0, 15) and text(e.get("blob"))):
        return "malformed submit"
    if kind in ("complete", "result") and not (isinstance(e.get("hr"), str) and e["hr"] in RESULTS):
        return "invalid result code"
    if kind == "cancel" and type(e.get("effective")) is not bool:
        return "malformed cancel"
    if kind == "result" and e["hr"] == "ok":
        if not (text(e.get("blob")) and whole(e.get("count"))):
            return "malformed result"
        if e["count"] > 0 and not text(e.get("digest")):
            return "malformed result"
    if kind == "activate" and not (whole(e.get("slot"), 0, 15) and text(e.get("digest"))
                                   and text(e.get("branch")) and e["branch"] in BRANCHES and text(e.get("phase"))):
        return "malformed activation"
    return None


class Trace:
    """Coverage exists only between a fresh epoch and the first loss, end,
    gap, conflict, clock fault or malformed authoritative record. Records of
    a closed epoch never promote anything. Any later record that contradicts
    a confirmation, in or after coverage, contests it."""

    def __init__(self):
        self.epochs, self.epoch = set(), None
        self.last = -1
        self.expect, self.seen = {}, {}
        self.requests, self.high = {}, 0
        self.latest_delivered = None
        self.confirmed, self.contested = [], set()
        self.activated_at, self.accepted = {}, {}
        self.counts = Counter()

    def window(self, epoch, accepted):
        """An unclean close loses an unknown tail after the last accepted
        record of each source. A request still live in that tail, that is
        activated after it, may have lost a cancel or failure record."""
        return {key for key, at in self.activated_at.items()
                if key[0] == epoch and any(at > last for last in accepted.values())}

    def shut(self, clean=False):
        if self.epoch is not None and not clean:
            self.contested |= self.window(self.epoch, self.accepted)
        self.epoch = None

    def invalidate(self, why):
        for r in self.requests.values():
            if r.state in OPEN:
                r.state = "unknown"
                self.counts["invalidated"] += 1
        self.latest_delivered = None
        return Verdict("unknown", why)

    def contest(self, epoch, reqs):
        for c in self.confirmed:
            if c[0] == epoch and c[1] in reqs:
                self.contested.add(c[:2])

    def close(self, why, epoch=None, req=None):
        """Fail closed: end coverage until a fresh, never-seen epoch."""
        if whole(req, 1):
            self.contest(epoch, {req})
        self.invalidate(why)
        self.shut()
        self.counts["rejected"] += 1
        return Verdict("rejected", why, req if whole(req, 1) else None)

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
        kind, src, t, epoch, seq = (e.get(k) for k in ("kind", "src", "t", "epoch", "seq"))
        req = e.get("req")
        authoritative = src in ("port", "title")

        # Exact duplicates are idempotent wherever and whenever they arrive.
        # A different record under the same key contests both requests.
        if authoritative and text(epoch) and whole(seq, 1):
            key = epoch, src, seq
            body = json.dumps(e, sort_keys=True)
            if key in self.seen:
                if self.seen[key][0] == body:
                    self.counts["duplicate"] += 1
                    return Verdict("ignored", "duplicate record")
                reqs = {self.seen[key][1]} | ({req} if whole(req, 1) else set())
                self.contest(epoch, reqs)
                if epoch == self.epoch:
                    return self.close("conflicting record", epoch)
                return self.reject("conflicting record")
        else:
            key = None

        if not whole(t):
            return self.close("invalid clock", epoch, req)
        if t < self.last:
            return self.close("clock regression", epoch, req)
        tie = t == self.last
        self.last = t

        if not text(kind) or not text(epoch):
            return self.close("invalid kind or epoch", epoch, req)
        if kind in HINTS and src == "host" and epoch == self.epoch:
            self.counts["hint"] += 1
            return Verdict("hint", "observation only")
        if kind == "epoch":
            if src != "host" or not text(epoch):
                return self.close("invalid epoch")
            self.invalidate("new epoch")
            self.shut()  # a new epoch without a clean end is a crash
            if epoch in self.epochs:
                # Epochs are not unique, so no earlier claim in it stands.
                self.contest(epoch, {c[1] for c in self.confirmed})
                return self.reject("epoch reuse")
            self.epochs.add(epoch)
            self.epoch, self.expect = epoch, {"port": 1, "title": 1}
            self.accepted = {"port": t, "title": t}
            self.requests, self.high = {}, 0
            return Verdict("ignored", "coverage begins")
        if kind in ("lost", "end") and src == "host":
            if self.epoch is None:
                return Verdict("unknown", "no coverage")
            if epoch != self.epoch:
                return self.close("undeclared epoch", self.epoch)
            self.invalidate(kind)
            # Only an end that names every source's final sequence is clean.
            last = e.get("last")
            clean = (kind == "end" and isinstance(last, dict) and set(last) == set(self.expect)
                     and all(whole(last[s]) and last[s] == self.expect[s] - 1 for s in last))
            self.shut(clean)
            if kind == "lost":
                return Verdict("unknown", "coverage lost")
            return Verdict("unknown", "capture ended" if clean else "unverified end")

        if epoch in self.epochs and epoch != self.epoch:
            # A closed epoch: anything naming a confirmed request contests it.
            if authoritative or kind == "timeout":
                self.contest(epoch, {req} if whole(req, 1) else set())
            return self.reject("stale or foreign epoch", req if whole(req, 1) else None)
        if self.epoch is None:
            return Verdict("unknown", "no coverage")
        if epoch != self.epoch:
            return self.close("undeclared epoch", self.epoch, req)

        if not (kind in PORT and src == "port" or kind in TITLE and src == "title"
                or kind == "timeout" and src == "host"):
            return self.close("unexpected " + str(src) + " " + str(kind), epoch, req)
        if authoritative and key is None:
            return self.close("missing sequence", epoch, req)
        why = malformed(kind, e)
        if why:
            return self.close(why, epoch, req)
        if authoritative:
            want = self.expect[src]
            if seq != want:
                return self.close("sequence gap" if seq > want else "reordered record", epoch, req)
            self.seen[key] = body, req
            self.expect[src] = seq + 1
            self.accepted[src] = t

        if kind == "submit":
            if req <= self.high:
                return self.poison(req, "request token reuse")
            self.high = req
            self.requests[req] = Request(e["slot"], e["blob"], t)
            return Verdict("pending", "submitted", req)

        r = self.requests.get(req)
        if r is None:
            return self.close("unknown request", epoch, req)
        if r.state == "activated":
            return self.poison(req, "event after activation")
        if r.state not in OPEN:
            return self.reject("request already " + r.state, req)

        if kind == "timeout":
            r.state = "timeout"
            return Verdict("unknown", "timeout", req)
        if kind == "complete":
            if e["hr"] in ("abort", "error"):
                r.state = "failed" if e["hr"] == "error" else "canceled"
                return Verdict("unknown", "completed with " + e["hr"], req)
            return Verdict(r.state, "completed, not delivered", req)
        if kind == "cancel":
            if e["effective"]:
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
            hr = e["hr"]
            if hr == "buffer_too_small":
                return Verdict(r.state, "retryable small buffer", req)
            if hr != "ok":
                r.state = "failed"
                return Verdict("unknown", "result " + hr, req)
            if r.state == "delivered":
                return self.poison(req, "second delivery")
            if r.blob != "payload" or e["blob"] != "payload":
                r.state = "not_story"
                return Verdict("unknown", "not a story payload", req)
            if e["count"] < 1:
                r.state = "failed"
                return Verdict("unknown", "empty result", req)
            r.state, r.digest, r.delivered_at = "delivered", e["digest"], t
            self.latest_delivered = req
            return Verdict("delivered", "payload delivered, not applied", req)

        # activate
        if e["phase"] != "post_deserialize":
            return self.poison(req, "not after deserialization")
        if e["branch"] in ("failure", "cancel"):
            r.state = "failed" if e["branch"] == "failure" else "canceled"
            return Verdict("unknown", "title " + e["branch"], req)
        if r.state != "delivered":
            return self.poison(req, "activation before delivery")
        if tie or t <= r.delivered_at:
            return self.poison(req, "ambiguous ordering")
        if r.cancel_requested:
            return self.poison(req, "cancel raced completion")
        if e["slot"] != r.slot:
            return self.poison(req, "wrong slot")
        if e["digest"] != r.digest:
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
        self.activated_at[(self.epoch, req)] = t
        return Verdict("confirmed", "token-bound title activation", req)

    def summary(self):
        # A trace that stops without a clean end has an unverified tail.
        contested = self.contested | (self.window(self.epoch, self.accepted)
                                      if self.epoch is not None else set())
        supported = [c for c in self.confirmed if c[:2] not in contested]
        return dict(supported=len(supported), contested=len(contested),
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
