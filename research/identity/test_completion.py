import unittest

from completion import hints, summary
from replay import synthetic


class Completion(unittest.TestCase):
    def test_owner_cancel_before_io(self):
        report = summary([[0, "header", 7], [5, "gap", None], [8, "playing other other", None]])
        self.assertEqual(report["payloads"], [])
        self.assertEqual(report["application"], "unknown")

    def test_real_hints_never_confirm(self):
        rows = [[0, "payload", 7], [1, "payload", 7], [2, "loading other busy", None],
                [3, "thread_stop", None], [4, "thread_new", None], [5, "fade ? ?", None],
                [6, "playing other other", None]]
        report = summary(rows)
        self.assertEqual(report["payloads"], [7, 7])
        self.assertEqual((report["delivery"], report["application"]), ("unknown", "unknown"))
        with self.assertRaises(ValueError):
            summary(rows + [[7, "synthetic_applied", 7]])

    def test_label_reuse_and_sanitization(self):
        line = "plugin scripts run in game script thread 12345 (calls)"
        self.assertEqual(list(hints([line, "game script thread 12345 stopped: electing another",
                                     line, "ViceMenu: Lua Completion: S04 start\r\n",
                                     "ViceMenu: Lua Completion: S04 playing other busy"])),
                         ["thread_new", "thread_stop", "thread_repeat", "start", "playing other busy"])

    def test_synthetic_confirmation_edges(self):
        start = [[0, "ready"], [1, "begin", 7, 1, "x"], [2, "delivered", 7, 1, "x"]]
        applied = [5, "synthetic_applied", 7, 1, "x"]
        for suffix, expected in [
            ([], 0), ([[3, "cancel"], applied], 0), ([[3, "failed"], applied], 0),
            ([[3, "gap"], applied], 0), ([[3, "begin", 7, 2, "x"], applied], 0),
            ([[3, "delivered", 7, 1, "x"], applied, [6, *applied[1:]]], 1),
        ]:
            with self.subTest(suffix=suffix):
                states = list(synthetic(start + suffix))
                self.assertEqual(sum(r.outcome == "confirmed" for r in states), expected)
