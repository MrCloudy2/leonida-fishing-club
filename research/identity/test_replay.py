from itertools import permutations
import json
from pathlib import Path
import tempfile
import unittest

from replay import evidence, synthetic, watcher


CASES = json.loads(Path(__file__).with_name("loads.json").read_text())
START = [[0, "ready"], [1, "begin", 8, 1, "a"], [2, "delivered", 8, 1, "a"]]
APPLY = [4, "synthetic_applied", 8, 1, "a"]


class LoadEvidence(unittest.TestCase):
    def negative(self, rows):
        results = list(synthetic(rows))
        for result in results:
            self.assertNotEqual(result.outcome, "confirmed")
            self.assertIsNone(result.source)
            self.assertTrue(result.reason)
        return results[-1]

    def test_negative_fixtures_at_every_step(self):
        for name in ("startup", "headers", "backup", "cancel", "failed", "loss",
                     "reordered", "read_only"):
            with self.subTest(case=name):
                final = self.negative(CASES[name])
                if name in ("startup", "read_only"):
                    self.assertEqual((final.outcome, final.candidate), ("candidate", 8))
                else:
                    self.assertEqual(final.outcome, "unknown")

    def test_delivery_and_application_both_required(self):
        for slot, op, checkpoint in ((9, 1, "a"), (8, 2, "a"), (8, 1, "b"),
                                     (None, 1, "a"), (8, 1, None), (8, None, "a")):
            with self.subTest(slot=slot, op=op, checkpoint=checkpoint):
                self.negative(START + [[3, "synthetic_applied", slot, op, checkpoint]])
        self.negative(START[:2] + [[2, "payload", 8], APPLY])
        self.negative(START + [[3, "applied", 8, 1, "a"]])
        self.negative(START + [[3, "payload", 9], APPLY])
        self.negative(START + [[3, "begin", 9, 2, "b"], APPLY])

    def test_only_one_causal_order_can_confirm(self):
        for order in permutations(("begin", "delivered", "synthetic_applied")):
            rows = [[0, "ready"]] + [[i, kind, 8, 1, "a"] for i, kind in enumerate(order, 1)]
            if order == ("begin", "delivered", "synthetic_applied"):
                self.assertEqual(list(synthetic(rows))[-1].source, 8)
            else:
                self.negative(rows)

    def test_save_as_and_autosave_never_become_source(self):
        states = list(synthetic(CASES["save_as"]))
        self.assertEqual([(r.source, r.destination) for r in states[-3:]],
                         [(8, None), (8, 9), (8, 15)])
        self.assertEqual(self.negative([[0, "ready"], [1, "autosave", 15]]).destination, 15)

    def test_separate_operations_even_for_identical_content(self):
        states = list(synthetic(CASES["A_B_A"]))
        self.assertEqual([r.source for r in states],
                         [None, None, None, None, 8, None, None, 9, None, None, 8])
        self.assertEqual([r.outcome for r in states[2:4]], ["candidate", "candidate"])

    def test_equal_cash_does_not_hide_return(self):
        states = list(synthetic(CASES["rollback"]))
        self.assertEqual([r.source for r in states if r.source is not None], [8, 8, 8])
        self.assertIn("known checkpoint return", states[-1].reason)
        self.assertIsNone(states[7].source)
        self.assertEqual(states, list(synthetic([row[:5] for row in CASES["rollback"]])))

    def test_interruptions_clear_pending_and_active(self):
        for kind in ("lost", "gap", "failed", "cancel", "restart", "timeout", "sweep"):
            with self.subTest(kind=kind):
                self.negative(START + [[3, kind], APPLY])
                states = list(synthetic(START + [APPLY, [5, kind], [6, "heartbeat"]]))
                self.assertEqual(states[-1].outcome, "unknown")
                self.assertIsNone(states[-1].source)
        self.negative(START + [[3, "lost"], [4, "ready"], [5, "begin", 8, 1, "a"],
                               [6, "delivered", 8, 1, "a"], [7, "synthetic_applied", 8, 1, "a"]])

    def test_clock_regression_and_tie(self):
        for tick in (1, 2):
            self.negative(START + [[tick, *APPLY[1:]]])

    def test_watcher_cannot_promote_reads(self):
        events = list(watcher(["0 ready -", "1 header 1", "2 payload 8", "2 payload 8",
                               "3.01 payload 9", "3.01 header 8", "3.01 payload 8"]))
        self.assertEqual([r.outcome for _, _, r in events],
                         ["unknown"]*2 + ["candidate"]*2 + ["unknown"]*4)
        self.assertTrue(all(r.source is None for _, _, r in events))
        with self.assertRaises(ValueError):
            list(watcher(["0 ready -", "1 synthetic_applied 8"]))

    def test_unaligned_logs_and_snapshot_history(self):
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp)
            line = "[11:00:00.001] ViceMenu: Lua Identity: S02 candidate private\n"
            for run in ("run1", "run2", "run2b", "run3"):
                (path / (run + ".events")).write_text("0 ready -\n1 payload 8\n")
                (path / (run + ".log")).write_text(line)
            (path / "compare.txt").write_text("0 8 C1\n1 8 C2\n2 8 C1\n")
            rows = list(evidence(path))
            self.assertEqual([r["confirmed"] for r in rows[:4]], [0]*4)
            self.assertEqual([r["wall_clock_only"]["candidate"] for r in rows[4:7]], [1]*3)
            self.assertEqual([r["content"] for r in rows[7:]], ["changed", "return"])
            self.assertNotIn("private", str(rows))
            (path / "run2.log").write_text("different")
            with self.assertRaises(ValueError):
                list(evidence(path))
