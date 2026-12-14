"""Offline protocol model. One coordinator, one disposable SQLite file, no game API."""
from dataclasses import asdict, dataclass
import hashlib
import json
import re
import sqlite3


@dataclass(frozen=True)
class Context:
    account: str
    slot: str
    lineage: str
    character: str
    checkpoint: str
    session: str

    def save(self):
        return json.dumps([self.account, self.slot, self.lineage])

    def owner(self):
        if not all(asdict(self).values()) or self.character not in ("Jason", "Lucia"):
            raise ValueError("unproven identity")
        return json.dumps([self.account, self.slot, self.lineage, self.character])


def parse(raw):
    lines = raw.decode("utf8").splitlines()
    header = re.fullmatch(r"v1 \d+ \d+ \d+ (\d+) ([123]) (\d+) \S+ \d+", lines[0] if lines else "")
    if (not header or len(lines) < 2 or not lines[1]
            or int(header[3]) >= (3, 2, 1)[int(header[2]) - 1]):
        raise ValueError("invalid legacy ledger")
    if len(lines) > 2 and (len(lines) < 4 or not re.fullmatch(r"serial \d+", lines[3])):
        raise ValueError("incomplete legacy claim")
    digest = hashlib.sha256(raw).hexdigest()
    items = {}
    for line in lines[4:]:
        if line.startswith("kept"):
            match = re.fullmatch(r"kept ([0-9A-Fa-f]+) (\d+) ([01])", line)
            if not match:
                raise ValueError("bad cooler row")
            items[f"legacy/{digest}/{len(items)}"] = [match[1], int(match[2]), int(match[3])]
    return dict(digest=digest, original=raw.decode(), pending=int(header[1]), items=items,
                idle=len(lines) == 2 or lines[2] == "idle", owner=None)


class Ledger:
    def __init__(self, path, cut=lambda point: None):
        self.db = sqlite3.connect(path)
        self.cut = cut
        self.db.execute("PRAGMA synchronous=FULL")
        self.db.execute("CREATE TABLE IF NOT EXISTS snapshot (id INTEGER PRIMARY KEY, body TEXT)")

    def read(self):
        row = self.db.execute("SELECT body FROM snapshot WHERE id=1").fetchone()
        return json.loads(row[0]) if row else dict(profiles={}, checkpoints={}, claims={}, events={}, legacy=None)

    def commit(self, label, change):
        with self.db:
            self.db.execute("BEGIN IMMEDIATE")
            state = self.read()
            result = change(state)
            self.db.execute("REPLACE INTO snapshot VALUES (1, ?)", (json.dumps(state),))
            self.cut("before " + label)
        self.cut("after " + label)
        return result

    def migrate(self, raw):
        source = parse(raw)

        def import_once(s):
            if s["legacy"] is None:
                s["legacy"] = source
            elif s["legacy"]["digest"] != source["digest"]:
                raise ValueError("legacy source changed")
        self.commit("migration", import_once)

    def bind(self, ctx, resolve=None):
        """Explicit enrollment. resolve is the operator-approved source digest."""
        def enroll(s):
            key = ctx.owner()
            s["checkpoints"].setdefault(ctx.save(), [ctx.checkpoint])
            profile = s["profiles"].setdefault(key, dict(pending=0, items={}, active=None))
            self.profile(s, ctx)
            if resolve is None:
                return
            old = s["legacy"]
            if not old or resolve != old["digest"] or not old["idle"]:
                raise ValueError("quarantined")
            if old["owner"] == key:
                return
            if old["owner"] or profile["pending"] or profile["items"] or profile["active"]:
                raise ValueError("cannot merge or clone")
            old["owner"] = key
            profile.update(pending=old["pending"], items=old["items"].copy())
        self.commit("binding", enroll)

    @staticmethod
    def profile(s, ctx):
        p = s["profiles"].get(ctx.owner())
        if not p or s["checkpoints"][ctx.save()][-1] != ctx.checkpoint:
            raise ValueError("unknown or rolled-back save")
        return p

    def land(self, ctx, sequence, item, earned):
        """Accepted synthetic keep and contract result in one commit."""
        def record(s):
            p = self.profile(s, ctx)
            event = json.dumps([ctx.session, sequence])
            if event in s["events"]:
                if s["events"][event]["context"] != asdict(ctx):
                    raise ValueError("event already bound elsewhere")
                return s["events"][event]["id"]
            identity = f"catch/{len(s['events']) + 1}"
            s["events"][event] = dict(context=asdict(ctx), id=identity)
            p["items"][identity] = item
            p["pending"] += earned
            return identity
        return self.commit("landing", record)

    def request(self, ctx, before):
        def reserve(s):
            p = self.profile(s, ctx)
            if any(x["active"] for x in s["profiles"].values()) or p["pending"] <= 0:
                raise ValueError("locked or empty")
            cid = f"claim/{len(s['claims']) + 1}"
            p["active"] = cid
            s["claims"][cid] = dict(state="pending", receipt=None,
                                    request=dict(id=cid, context=asdict(ctx),
                                                 before=before, amount=p["pending"]))
            return cid
        return self.commit("request", reserve)

    def submit(self, cid, wallet):
        def arm(s):
            c = s["claims"][cid]
            if c["state"] != "pending":
                raise ValueError("already attempted")
            q = c["request"]
            ctx = Context(**q["context"])
            p = self.profile(s, ctx)
            if (ctx != wallet.context or q["before"] != wallet.cash
                    or not 0 <= wallet.cash <= 20000 - q["amount"]):
                c["state"], p["active"] = "blocked", None
                return None
            c["state"] = "submitted"
            return q
        q = self.commit("intent", arm)
        if q:
            self.cut("before submission")
            result = wallet.credit(q)  # independently recheck binding at the point of use
            self.cut("after submission")
            return result

    def receive(self, receipt):
        def journal(s):
            q = receipt.get("request")
            if not isinstance(q, dict) or not isinstance(q.get("id"), str):
                return False
            c = s["claims"].get(q["id"])
            if not c or c["state"] != "submitted" or c["request"] != q or c["receipt"]:
                return False
            c["receipt"] = receipt
            return True
        return self.commit("receipt", journal)

    def recover(self):
        """On restart with exclusive access, or after receipt/timeout."""
        def settle(s):
            for p in s["profiles"].values():
                if not p["active"]:
                    continue
                c = s["claims"][p["active"]]
                if c["state"] == "ambiguous":
                    continue
                r, q = c["receipt"], c["request"]
                ctx = Context(**q["context"])
                history = s["checkpoints"][ctx.save()]
                if c["state"] == "pending" or r == dict(request=q, status="never_called"):
                    c["state"] = "blocked"
                elif (r and r.get("status") == "paid" and r.get("after") == q["before"] + q["amount"]
                      and isinstance(r.get("checkpoint"), str) and r["checkpoint"]
                      and r["checkpoint"] not in history):
                    history.append(r["checkpoint"])
                    c["state"] = "verified"
                    p["pending"] -= q["amount"]
                else:
                    c["state"] = "ambiguous"
                    continue
                p["active"] = None
        self.commit("settlement", settle)
