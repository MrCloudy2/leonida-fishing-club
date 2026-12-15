from itertools import permutations
import json
from pathlib import Path
import random
import subprocess
import sys
import tempfile
import unittest

from loadtrace import HINTS, evidence, heuristic_pairs, run, s02_rows, s04_rows

HERE = Path(__file__).parent
CASES = json.loads((HERE / "loadtrace.json").read_text())
E = "E1"
SUBMIT = [1, "port", E, 1, "submit", {"req": 1, "slot": 7, "blob": "payload", "api": "async"}]
RESULT = [3, "port", E, 2, "result", {"req": 1, "hr": "ok", "blob": "payload",
                                       "count": 1, "digest": "d7"}]
ACTIVATE = [5, "title", E, 1, "activate", {"req": 1, "slot": 7, "digest": "d7",
                                            "branch": "success", "phase": "post_deserialize"}]


def end(t, port=2, title=1, epoch=E):
    return [t, "host", epoch, 0, "end", {"last": {"port": port, "title": title}}]


REASONS = {
    "second_activation": "event after activation", "late_cancel": "cancel raced completion",
    "post_delivery_failure": "title failure", "abandoned": "result discarded",
    "wrong_slot": "wrong slot", "wrong_payload": "wrong payload",
    "token_reuse": "request token reuse", "epoch_reuse": "epoch reuse",
    "stale_epoch": "stale or foreign epoch", "cross_epoch_token": "unknown request",
    "competing": "competing request", "stale_activation": "stale activation",
    "coverage_lost": "coverage lost", "reordered": "activation before delivery",
    "clock_tie": "ambiguous ordering", "clock_regression": "clock regression",
    "port_claims_activation": "unexpected port activate",
    "before_deserialize": "not after deserialization", "timeout": "timeout",
    "cancel_before_io": "canceled", "failed_result": "completed with error",
}


def confirmed(verdicts):
    return sum(v.outcome == "confirmed" for v in verdicts)


class TraceContract(unittest.TestCase):
    def test_fixtures(self):
        for name, case in CASES.items():
            with self.subTest(case=name):
                verdicts, summary = run(case["rows"])
                self.assertEqual(summary["supported"], case["supported"])
                if name in REASONS:
                    self.assertIn(REASONS[name], [v.reason for v in verdicts])
                if case["supported"] == 0 and summary["contested"] == 0:
                    self.assertEqual(confirmed(verdicts), 0)

    def test_hints_never_confirm_and_never_change_success(self):
        rng = random.Random(5)
        base = [[0, "host", E, 0, "epoch"], SUBMIT, RESULT, ACTIVATE]
        for _ in range(200):
            rows = [list(r) for r in base]
            for kind in rng.sample(sorted(HINTS), 5):
                rows.insert(rng.randrange(1, len(rows) + 1), [0, "host", E, 0, kind])
            rows.append(end(0))
            for t, row in enumerate(rows):
                row[0] = t
            self.assertEqual(run(rows)[1]["supported"], 1)
            self.assertEqual(run([r for r in rows if r[4] != "activate"])[1]["supported"], 0)

    def test_wrong_source_hint_closes_coverage(self):
        for src in ("port", "title"):
            rows = [[0, "host", E, 0, "epoch"], SUBMIT, RESULT,
                    [4, src, E, 3, "playing"], ACTIVATE, end(6)]
            self.assertEqual(run(rows)[1]["supported"], 0)

    def test_cancel_before_submit_cannot_be_forgotten(self):
        rows = [[0, "host", E, 0, "epoch"],
                [1, "port", E, 1, "cancel", {"req": 1, "effective": True}],
                [2, "port", E, 2, *SUBMIT[4:]], [3, "port", E, 3, *RESULT[4:]],
                ACTIVATE, end(6, port=3)]
        self.assertEqual(run(rows)[1]["supported"], 0)

    def test_only_causal_order_confirms(self):
        for order in permutations((SUBMIT, RESULT, ACTIVATE)):
            rows = [[0, "host", E, 0, "epoch"]]
            seq = {"port": 0, "title": 0}
            for t, row in enumerate(order, 1):
                seq[row[1]] += 1
                rows.append([t, row[1], E, seq[row[1]], *row[4:]])
            rows.append(end(9))
            expected = 1 if order == (SUBMIT, RESULT, ACTIVATE) else 0
            self.assertEqual(run(rows)[1]["supported"], expected)

    def test_exactly_one_success_per_token_under_duplication(self):
        rows = [[0, "host", E, 0, "epoch"], SUBMIT, RESULT, RESULT, ACTIVATE, ACTIVATE, ACTIVATE,
                end(6)]
        verdicts, summary = run(rows)
        self.assertEqual((confirmed(verdicts), summary["supported"], summary["duplicate"]), (1, 1, 3))

    def test_conflicting_duplicate_invalidates(self):
        other = [RESULT[0], *RESULT[1:5], dict(RESULT[5], digest="d8")]
        self.assertEqual(run([[0, "host", E, 0, "epoch"], SUBMIT, RESULT, other, ACTIVATE])[1]["supported"], 0)

    def test_malformed_records_rejected(self):
        start = [[0, "host", E, 0, "epoch"], SUBMIT, RESULT]
        for bad in ({"phase": None}, {"branch": None}, {"req": "1"}, {"digest": None},
                    {"slot": 16}):
            with self.subTest(bad=bad):
                self.assertEqual(run(start + [[*ACTIVATE[:5], dict(ACTIVATE[5], **bad)]])[1]["supported"], 0)
        for bad in ({"count": 0}, {"hr": "maybe"}, {"blob": "header"}, {"digest": ""}):
            with self.subTest(bad=bad):
                self.assertEqual(run(start[:2] + [[*RESULT[:5], dict(RESULT[5], **bad)], ACTIVATE])[1]["supported"], 0)
        self.assertEqual(run([SUBMIT, RESULT, ACTIVATE])[1]["supported"], 0)
        self.assertEqual(run([[0, "host", E, 0, "epoch"], [1, "port", E, None, *SUBMIT[4:]],
                              RESULT, ACTIVATE])[1]["supported"], 0)


class ReviewRegressions(unittest.TestCase):
    """PR #11 review: each of these confirmed at 98e34b7 and must not."""
    S = CASES["success"]["rows"]

    def supported(self, rows):
        return run(rows)[1]["supported"]

    def test_conflicting_title_record_contests_success(self):
        s = self.S
        self.assertEqual(self.supported(s[:7] + [s[6][:5] + [dict(s[6][5], branch="failure")]]), 0)
        conflict = s[3][:5] + [dict(s[3][5], hr="error")]
        self.assertEqual(self.supported(s[:7] + [conflict]), 0)
        self.assertEqual(self.supported(s[:7] + [s[3][:5] + [dict(s[3][5], hr=1)]]), 0)

    def test_malformed_authoritative_records_fail_closed(self):
        s = self.S
        bad = [[4, "port", E, None, "cancel", {"req": 1, "effective": True}],
               [4, "port", E, 4, "cancel", {"req": 1, "effective": "yes"}],
               [4, "port", E, 4, "cancel", {"req": True, "effective": True}],
               [4, "port", E, 4, "complete", {"req": 1, "hr": ["ok"]}],
               [4, "port", E, 4, "launch", {"req": 1}],
               [4, "host", "E9", 0, "timeout", {"req": 1}],
               [4, "title", E, 1, "activate", {"req": 1}]]
        for row in bad:
            with self.subTest(row=row):
                self.assertEqual(self.supported(s[:4] + [row] + s[5:]), 0)
        bool_slot = s[:6] + [s[6][:5] + [dict(s[6][5], slot=True)]]
        bool_slot[1] = bool_slot[1][:5] + [dict(bool_slot[1][5], slot=1)]
        self.assertEqual(self.supported(bool_slot), 0)
        count = s[:3] + [s[3][:5] + [dict(s[3][5], count=True)]] + s[4:]
        self.assertEqual(self.supported(count), 0)

    def test_no_confirmation_after_end_or_loss_without_fresh_epoch(self):
        s = self.S
        self.assertEqual(self.supported([s[0], [0, "host", E, 0, "end"]] + s[1:]), 0)
        self.assertEqual(self.supported([s[0], [0, "host", E, 0, "lost"]] + s[1:6]
                                        + [[6, "title", E, 40, *s[6][4:]]]), 0)
        self.assertEqual(self.supported([s[0], [0, "host", E, 0, "lost"]] + s[1:]), 0)
        fresh = [[r[0], r[1], "E2", *r[3:]] for r in s]
        self.assertEqual(self.supported([s[0], [0, "host", E, 0, "lost"]] + fresh), 1)
        self.assertEqual(self.supported([s[0], [0, "host", E, 0, "lost"], [0, "host", E, 0, "epoch"]] + s[1:]), 0)

    def test_late_contradiction_after_closure_contests(self):
        s = self.S
        late = [9, "title", E, 2, "activate", dict(s[6][5], branch="failure")]
        self.assertEqual(self.supported(s + [late]), 0)
        self.assertEqual(self.supported(s + [s[6], s[3]]), 1)

    def test_unaffected_confirmations_survive(self):
        rows = CASES["A_B_A"]["rows"]
        last = rows[-2]
        conflict = last[:5] + [dict(last[5], branch="failure")]
        verdicts, summary = run(rows + [conflict])
        self.assertEqual((summary["supported"], summary["contested"], summary["slots"]), (2, 1, [7, 9]))
        malformed = [10, "port", E, 7, "cancel", {"req": 4, "effective": None}]
        self.assertEqual(run(rows + [malformed])[1]["supported"], 3)
        self.assertEqual(run(rows + [rows[3], rows[6]])[1]["supported"], 3)


class UnobservedTail(unittest.TestCase):
    """A port record lost between delivery and activation is invisible
    unless a later record, a declared loss or the final counts reveal it."""
    BASE = [[0, "host", E, 0, "epoch"], SUBMIT, RESULT, ACTIVATE]

    def supported(self, rows):
        return run(rows)[1]["supported"]

    def test_clean_end_required(self):
        self.assertEqual(self.supported(self.BASE + [end(6)]), 1)
        self.assertEqual(self.supported(self.BASE), 0)
        self.assertEqual(self.supported(self.BASE + [[6, "host", E, 0, "end"]]), 0)
        self.assertEqual(self.supported(self.BASE + [end(6, port=3)]), 0)
        self.assertEqual(self.supported(self.BASE + [end(6, title=True)]), 0)
        self.assertEqual(self.supported(self.BASE + [end(6, epoch="E2")]), 0)
        self.assertEqual(self.supported(self.BASE + [[6, "host", E, 0, "lost"]]), 0)
        self.assertEqual(self.supported(self.BASE + [[6, "host", "E2", 0, "epoch"]]), 0)

    def test_revealed_port_gap_after_success(self):
        later = [6, "port", E, 4, "submit", {"req": 2, "slot": 8, "blob": "payload"}]
        self.assertEqual(self.supported(self.BASE + [later]), 0)

    def test_later_coverage_protects_earlier_success(self):
        rows = self.BASE + [[6, "port", E, 3, "submit", {"req": 2, "slot": 8, "blob": "header"}],
                            [7, "host", E, 0, "lost"]]
        self.assertEqual(self.supported(rows), 1)
        rows = self.BASE + [[6, "port", E, 3, "submit", {"req": 2, "slot": 8, "blob": "header"}],
                            [7, "port", E, 5, "abandon", {"req": 2}]]
        self.assertEqual(self.supported(rows), 1)


class Evidence(unittest.TestCase):
    S02 = ["0.00 ready -", "1.00 header 8", "2.50 payload 8", "3.00 destination 9"]
    S04 = [[100, "ready", None], [110, "header", 7], [200, "payload", 7],
           [210, "loading other other", None], [220, "thread_stop", None],
           [230, "thread_new", None], [240, "fade ? ?", None], [250, "gap", None],
           [260, "playing other other", None]]

    def test_adapters_emit_hints_only(self):
        for rows in (list(s02_rows(self.S02, "a")), list(s04_rows(map(json.dumps, self.S04), "b"))):
            self.assertTrue(all(r["kind"] in HINTS | {"epoch"} for r in rows))
            self.assertEqual(run(rows)[1]["supported"], 0)
        speculative = list(s04_rows(map(json.dumps, self.S04), "b"))
        self.assertEqual(heuristic_pairs(speculative), 1)
        with self.assertRaises(ValueError):
            list(s02_rows(["1.001 payload 8"], "a"))
        with self.assertRaises(ValueError):
            list(s04_rows([json.dumps([1, "synthetic_applied", 7])], "b"))

    def test_evidence_reports_aggregates_without_raw_fields(self):
        with tempfile.TemporaryDirectory() as d:
            root = Path(d)
            (root / "run1.events").write_text("\n".join(self.S02) + "\n")
            (root / "s04").mkdir()
            (root / "s04" / "events").write_text("\n".join(map(json.dumps, self.S04)) + "\n")
            reports = list(evidence(root))
        streams = {r["stream"]: r for r in reports}
        self.assertFalse(streams["s02-run2"]["available"])
        self.assertEqual(streams["s02-run1"]["story_reads"], 1)
        self.assertEqual(streams["s04-controlled"]["heuristic_pairs"], 1)
        for r in reports:
            self.assertEqual(r.get("supported", 0), 0)
            self.assertLessEqual(set(r), {"stream", "available", "story_reads", "port_results",
                                          "title_activations", "heuristic_pairs", "supported",
                                          "verdict"})

    def test_check_cli(self):
        with tempfile.TemporaryDirectory() as d:
            path = Path(d) / "trace.jsonl"
            rows = CASES["success"]["rows"]
            keys = ("t", "src", "epoch", "seq", "kind")
            path.write_text("".join(json.dumps(dict(zip(keys, r), **(r[5] if len(r) > 5 else {}))) + "\n"
                                    for r in rows))
            out = subprocess.run([sys.executable, str(HERE / "loadtrace.py"), "check", str(path)],
                                 check=True, capture_output=True, text=True).stdout
        self.assertEqual(json.loads(out)["supported"], 1)


if __name__ == "__main__":
    unittest.main()
