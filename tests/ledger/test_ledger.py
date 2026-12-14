"""Run from the root with python3 -m unittest discover -s tests/ledger -v."""
from dataclasses import asdict, replace
from hashlib import sha256
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

from ledger import Context, Ledger


A = Context("test", "slot1", "story", "Jason", "save1", "run1")
B = replace(A, slot="slot2")  # byte-for-byte copy, including lineage and checkpoint
L = replace(A, character="Lucia")
RAW = Path(__file__).with_name("legacy.txt").read_bytes()
DIGEST = sha256(RAW).hexdigest()
ITEMS = {f"legacy/{DIGEST}/{i}": ["8B19306E7F81E808", 66, 1-i] for i in range(2)}
FISH = ["C70D3751ADB2F360", 24, 1]
ID = "claim/1"


class Wallet:
    """Independent game state. Deliberately does no duplicate suppression."""
    def __init__(self):
        self.context = A
        self.balances = {ctx.owner(): 120 for ctx in (A, B, L)}
        self.calls = []

    @property
    def cash(self):
        return self.balances[self.context.owner()]

    def credit(self, q):
        if asdict(self.context) != q["context"] or self.cash != q["before"]:
            return dict(request=q, status="never_called")
        self.calls.append(q["id"])
        self.balances[self.context.owner()] += q["amount"]
        return dict(request=q, status="paid", after=self.cash, checkpoint=f"save{1 + len(self.calls)}")


class Crash(Exception):
    pass


class Tests(unittest.TestCase):
    def setUp(self):
        tmp = TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.path = Path(tmp.name) / "fixture.db"
        self.addCleanup(lambda: self.book.db.close())
        self.reset()

    def reset(self):
        if hasattr(self, "book"):
            self.book.db.close()
            self.path.unlink()
        self.wallet = Wallet()
        self.book = Ledger(self.path)

    def restart(self):
        self.book.db.close()
        self.book = Ledger(self.path)
        self.book.recover()

    def seed(self):
        self.book.migrate(RAW)
        self.book.bind(A, DIGEST)

    def check(self, state=None, cash=120, pending=345, items=ITEMS, calls=0):
        s = self.book.read()
        active = ID if state in ("pending", "submitted", "ambiguous") else None
        self.assertEqual(s["profiles"][A.owner()], dict(items=items, pending=pending, active=active))
        self.assertEqual({k: c["state"] for k, c in s["claims"].items()}, {ID: state} if state else {})
        self.assertEqual(self.wallet.balances, {A.owner(): cash, L.owner(): 120, B.owner(): 120})
        self.assertEqual(self.wallet.calls, [ID] * calls)
        self.assertEqual(s["legacy"]["original"].encode(), RAW)

    def test_quarantine_and_repeat_import(self):
        self.book.migrate(RAW)
        self.book.bind(B)
        self.book.bind(L)
        self.assertIsNone(self.book.read()["legacy"]["owner"])
        for ctx in (B, L):
            with self.assertRaises(ValueError):
                self.book.request(ctx, 120)
        self.seed()
        before = self.book.read()
        for _ in range(2):
            self.restart()
            self.seed()
            self.assertEqual(before, self.book.read())
            self.check()
        for ctx in (B, L):
            with self.assertRaises(ValueError):
                self.book.bind(ctx, DIGEST)
            self.assertEqual(before["profiles"][ctx.owner()], dict(items={}, pending=0, active=None))
        with self.assertRaises(ValueError):
            self.book.migrate(RAW.replace(b"345", b"346"))
        self.assertEqual(before, self.book.read())

    def test_legacy_versions(self):
        short = b"v1 221 1 2 75 2 0 - 24\nAtlantic Spanish Mackerel 1 lb 8 oz\n"
        self.book.migrate(short)
        self.book.bind(A, sha256(short).hexdigest())
        self.assertEqual(self.book.read()["legacy"]["original"].encode(), short)
        self.assertEqual(self.book.read()["profiles"][A.owner()], dict(items={}, pending=75, active=None))
        for status in (b"claim", b"review claim"):
            self.reset()
            raw = RAW.replace(b"idle", status + b" 888 7 345 120 123")
            self.book.migrate(raw)
            with self.assertRaises(ValueError):
                self.book.bind(A, sha256(raw).hexdigest())
            self.assertEqual(self.book.read()["legacy"]["original"].encode(), raw)
            self.assertFalse(self.book.read()["profiles"])
        for bad in (b"", b"v2 unknown", short + b"claim 1", RAW.replace(b"kept ", b"kept ?")):
            with self.assertRaises(ValueError):
                self.book.migrate(bad)

    def test_identical_landings_and_replay(self):
        self.seed()
        items = ITEMS.copy()
        for n in (1, 2):
            identity = f"catch/{n}"
            items[identity] = FISH
            for _ in range(2):
                self.assertEqual(self.book.land(A, n, FISH, 75), identity)
                self.restart()
                self.check(items=items, pending=345 + 75*n)
        self.book.bind(B)
        with self.assertRaises(ValueError):
            self.book.land(B, 1, FISH, 75)
        self.assertEqual(self.book.land(replace(A, session="run2"), 1, FISH, 0), "catch/3")

    def test_blocked_before_call(self):
        for ctx, cash in ((B, 120), (L, 120), (replace(A, session="run2"), 120),
                          (replace(A, checkpoint="older"), 120), (A, 20000), (A, 19656)):
            with self.subTest(ctx=ctx, cash=cash):
                self.reset()
                self.seed()
                self.wallet.context = ctx
                self.wallet.balances[A.owner()] = cash
                self.book.request(A, cash)
                self.check("pending", cash)
                self.assertIsNone(self.book.submit(ID, self.wallet))
                self.check("blocked", cash)
                self.assertEqual(self.book.request(A, cash), "claim/2")

    def test_switch_at_call(self):
        self.seed()
        self.book.request(A, 120)
        def switch(point):
            if point == "before submission":
                self.wallet.context = L
        self.book.cut = switch
        self.book.receive(self.book.submit(ID, self.wallet))
        self.restart()
        self.check("blocked")

    def test_exact_receipt_and_rollback(self):
        self.seed()
        self.book.request(A, 120)
        self.check("pending")
        r = self.book.submit(ID, self.wallet)
        self.check("submitted", 465, calls=1)
        for patch in (dict(id="claim/2"), dict(before=121), dict(amount=344),
                      dict(context=asdict(L)), dict(context=asdict(B)),
                      dict(context=asdict(replace(A, session="run2")))):
            self.assertFalse(self.book.receive(dict(r, request={**r["request"], **patch})))
            self.check("submitted", 465, calls=1)
        self.assertTrue(self.book.receive(r))
        self.assertFalse(self.book.receive(r))
        self.check("submitted", 465, calls=1)
        self.wallet.context = L
        self.restart()
        self.check("verified", 465, 0, calls=1)
        self.assertFalse(self.book.receive(r))
        self.book.migrate(RAW)
        self.restart()
        self.check("verified", 465, 0, calls=1)
        current = replace(A, checkpoint="save2", session="run2")
        self.book.bind(current, DIGEST)
        self.book.land(current, 1, FISH, 75)
        # Older checkpoint with identical cash, even after a character swap.
        for old in (A, L, replace(A, checkpoint=""), replace(A, slot="")):
            with self.assertRaises(ValueError):
                self.book.bind(old)
            with self.assertRaises(ValueError):
                self.book.request(old, 465)
        self.check("verified", 465, 75, {**ITEMS, "catch/1": FISH}, 1)

    def test_new_earnings_and_old_receipt(self):
        self.seed()
        self.book.request(A, 120)
        first = self.book.submit(ID, self.wallet)
        self.book.land(A, 1, FISH, 75)
        items = {**ITEMS, "catch/1": FISH}
        self.check("submitted", 465, 420, items, 1)
        self.book.receive(first)
        self.restart()
        self.check("verified", 465, 75, items, 1)
        current = replace(A, checkpoint="save2")
        self.wallet.context = current
        second = self.book.request(current, 465)
        self.assertEqual(second, "claim/2")
        receipt = self.book.submit(second, self.wallet)
        self.assertFalse(self.book.receive(first))
        self.assertEqual(self.book.read()["profiles"][A.owner()]["active"], second)
        self.book.receive(receipt)
        self.restart()
        self.assertEqual(self.wallet.calls, [ID, second])
        self.assertEqual(self.wallet.cash, 540)
        self.assertEqual(self.book.read()["profiles"][A.owner()], dict(items=items, pending=0, active=None))

    def test_uncertain_and_late(self):
        for patch in (None, dict(status="review"), dict(after=464), dict(checkpoint=None),
                      dict(checkpoint="save1"), dict(status="never_called")):
            self.reset()
            self.seed()
            self.book.request(A, 120)
            r = self.book.submit(ID, self.wallet)
            if patch:
                self.book.receive({**r, **patch})
            self.restart()
            self.assertFalse(self.book.receive(r))
            self.restart()
            self.check("ambiguous", 465, calls=1)
            with self.assertRaises(ValueError):
                self.book.request(A, 465)
            with self.assertRaises(ValueError):
                self.book.submit(ID, self.wallet)

    def test_crash_matrix(self):
        labels = ["migration", "binding", "landing", "request", "intent",
                  "submission", "receipt", "settlement"]
        for index, label in enumerate(labels):
            for after in (False, True):
                point = ("after " if after else "before ") + label
                with self.subTest(point=point):
                    self.reset()
                    def interrupt(step):
                        if step == point:
                            raise Crash
                    self.book.cut = interrupt
                    with self.assertRaises(Crash):
                        self.seed()
                        self.book.land(A, 1, FISH, 75)
                        self.book.request(A, 120)
                        self.book.receive(self.book.submit(ID, self.wallet))
                        self.book.recover()
                    completed = index + int(after)
                    self.restart()
                    if completed < 3:
                        self.assertEqual(bool(self.book.read()["legacy"]), completed >= 1)
                        self.assertEqual(bool(self.book.read()["profiles"]), completed >= 2)
                        self.seed()
                        self.check()
                        self.book.land(A, 1, FISH, 75)
                    verified = completed >= 7
                    credited = completed >= 6
                    expected = (None if completed < 4 else "blocked" if completed == 4 else
                                "verified" if verified else "ambiguous")
                    for _ in range(2):
                        self.restart()
                        self.check(expected, 540 if credited else 120, 0 if verified else 420,
                                   {**ITEMS, "catch/1": FISH}, int(credited))
                        if expected:
                            with self.assertRaises(ValueError):
                                self.book.submit(ID, self.wallet)
