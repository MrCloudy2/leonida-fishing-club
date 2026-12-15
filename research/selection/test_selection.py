import contextlib
import io
import json
import sys
import tempfile
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import score  # noqa: E402
import synthetic  # noqa: E402
import timeline  # noqa: E402


def run(mode, seed=1, extra=None, cap=40):
    """Generate, normalise and score one synthetic dataset."""
    tmp = Path(tempfile.mkdtemp())
    d = synthetic.write(tmp / "in", mode, seed)
    if extra:
        extra(d)
    events, landings, report = timeline.build(
        trace=[d / "trace-1.txt", d / "trace-2.txt"], club=[d / "club.txt", d / "club-copy.txt"],
        phase=[d / "phase.txt"], labels=d / "labels.csv", cap=cap)
    rows = score.score(events, landings)
    return events, landings, report, rows, score.summarise(rows)


def hits(summary, name):
    a, b = summary["trace_only"][name].split("/")
    return int(a), int(b)


class Controls(unittest.TestCase):
    def test_planted_signal_is_found(self):
        *_, rows, s = run("signal")
        self.assertEqual(hits(s, "recent"), (12, 12))
        leads = [r["recent_lead_ms"] for r in rows if r["origin"] == "trace"]
        self.assertTrue(all(lead > 1000 for lead in leads))

    def test_null_control_stays_near_chance(self):
        for seed in range(1, 6):
            *_, s = run("null", seed)
            h, n = hits(s, "recent")
            self.assertEqual(n, 12)
            self.assertLessEqual(h, 6, f"seed {seed}")

    def test_cap_hides_the_hooked_fish(self):
        _, landings, _, _, s = run("cap", cap=3)
        trace = [r for r in landings if r["origin"] == "trace"]
        self.assertTrue(all(r["key"] is None and r["capped_before"] for r in trace))
        # Truth still comes from the independent labels, never from the cap gap.
        self.assertTrue(all(r["truth_source"] == "independent-label" for r in trace))
        self.assertLessEqual(hits(s, "recent")[0], 4)

    def test_weight_appears_only_at_landing(self):
        *_, s = run("signal")
        self.assertEqual(s["weight_first_seen_before_landing_ms"], {"n": 12, "max": 0})

    def test_no_event_at_or_after_cutoff_is_used(self):
        events, landings, _, rows, _ = run("null")
        # Add a perfect but late clue: the true species, logged exactly at the reveal.
        late = []
        for r in landings:
            if r["origin"] == "trace":
                late.append({"t": r["t"] - 999, "session": r["session"], "window": r["window"],
                             "kind": "model", "entity": "late:" + r["id"], "key": r["truth"], "fish": True})
        again = score.score(events + late, landings, margin_ms=1000)
        self.assertEqual([r["recent"] for r in rows], [r["recent"] for r in again])
        with self.assertRaises(AssertionError):
            orig = timeline.sightings
            timeline.sightings = lambda ev, landing, cutoff: [{"key": "X", "t": cutoff}]
            try:
                score.score(events, landings)
            finally:
                timeline.sightings = orig


class Leakage(unittest.TestCase):
    def test_later_match_label_is_not_truth(self):
        def leaky(d):
            text = (d / "labels.csv").read_text().splitlines()
            # Replace the first independent label by a trace-derived one naming another species.
            t = text[1].split(",")
            text[1] = ",".join([t[0], "Atlantic Spadefish" if t[1] != "Atlantic Spadefish" else "Common Snook",
                                t[2], "inferred from later entity match", "unknown"])
            (d / "labels.csv").write_text("\n".join(text) + "\n")
        _, landings, report, _, _ = run("signal", extra=leaky)
        first = min((r for r in landings if r["origin"] == "trace"), key=lambda r: (r["session"], r["t"]))
        self.assertEqual(first["truth_source"], "trace-entity")
        self.assertEqual(first["truth"], first["key"])
        self.assertIn("label_excluded", first)
        self.assertGreaterEqual(report["labels"]["excluded_leakage"], 2)

    def test_retrospective_lead_is_reported_separately(self):
        *_, rows, s = run("signal")
        self.assertIn("retrospective", s["oracle_identity_lead_ms"]["note"])
        self.assertTrue(all("oracle_identity_lead_ms" not in r or r["origin"] == "trace" for r in rows))


class Sources(unittest.TestCase):
    def test_identical_and_contained_files_are_dropped(self):
        with tempfile.TemporaryDirectory() as t:
            t = Path(t)
            (t / "full.txt").write_text("a\nb\nc\n")
            (t / "copy.txt").write_text("a\nb\nc\n")
            (t / "prefix.txt").write_text("a\nb\n")
            (t / "other.txt").write_text("a\nz\n")
            kept, dropped = timeline.dedupe([t / "prefix.txt", t / "full.txt", t / "copy.txt", t / "other.txt"])
            self.assertEqual(kept, [t / "full.txt", t / "other.txt"])
            self.assertEqual(dropped[t / "prefix.txt"][0], "contained")
            self.assertEqual(dropped[t / "copy.txt"][0], "identical")

    def test_overlapping_club_logs_count_each_landing_once(self):
        def partial(d):
            lines = (d / "club.txt").read_text().splitlines()
            (d / "club-copy.txt").write_text("\n".join(lines[:4] + ["extra line"]) + "\n")
        _, landings, report, _, _ = run("signal", extra=partial)
        club = [r for r in landings if r["origin"] == "club"]
        self.assertEqual(len(club), 6)
        self.assertEqual(report["sources"]["club"]["duplicate_landings"], 2)
        self.assertEqual({r["session"] for r in club}, {"club-111", "club-222"})

    def test_negative_margin_rejected(self):
        with self.assertRaises(ValueError):
            score.score([], [], -1)

    def test_entity_reuse_across_sessions(self):
        events = [dict(kind="bone", session=s, window=1, t=1, line=1, entity="a:1")
                  for s in ("first", "second")]
        self.assertEqual(len(timeline.trace_landings(events, {})), 2)

    def test_clock_only_label_cannot_choose_between_sessions(self):
        rows = [dict(origin="trace", id=s, session=s, t=1) for s in ("a", "b")]
        labels = [dict(t=1, species="fish", independent=True, source="screenshot",
                       kind="unknown", weight_independent=False)]
        timeline.attach_labels(rows, labels, {"key": "fish"})
        self.assertIsNone(labels[0]["matched"])

    def test_conflicting_club_sequence_is_rejected(self):
        with tempfile.TemporaryDirectory() as t:
            p = Path(t) / "club.txt"
            p.write_text("Lua Club: Club ready\t111\nFishing Club: #1 model C70D3751ADB2F360 1.1 lb\n"
                         "Fishing Club: #1 model C70D3751ADB2F360 1.2 lb\n")
            with self.assertRaises(ValueError):
                timeline.club_landings([p])

    def test_trace_sessions_are_unique_across_files(self):
        _, landings, *_ = run("signal")
        self.assertEqual(len({r["session"] for r in landings if r["origin"] == "trace"}), 2)

    def test_unterminated_window_starts_a_new_session(self):
        with tempfile.TemporaryDirectory() as t:
            p = Path(t) / "t.txt"
            p.write_text("[10:00:00.000] trace on: GET_ENTITY_MODEL\n"
                         "[10:05:00.000] trace on: GET_ENTITY_MODEL\n"
                         "[10:05:01.000] thread 7  GET_ENTITY_MODEL(entity a:1) -> 0xC70D3751ADB2F360\n")
            ev = timeline.parse_trace(p, {"C70D3751ADB2F360": "x"})
            self.assertEqual(ev[-1]["session"], "trace-0-1")
            self.assertTrue(any(e["kind"] == "window_unterminated" for e in ev))


class Casts(unittest.TestCase):
    def test_failed_hooked_and_open_casts(self):
        _, _, report, _, _ = run("signal")
        self.assertEqual(report["casts"], {"landed": 2, "hooked-lost": 2, "failed": 1, "open": 1, "total": 6})

    def test_unsampled_cast_start(self):
        out = timeline.casts([(1, 9), (2, 11), (3, -1)])
        self.assertEqual(out, [{"start": 1, "outcome": "landed", "cast_seen": False}])


class Outputs(unittest.TestCase):
    def test_distributions_report_counts(self):
        _, landings, *_ = run("signal")
        dist = score.distributions(landings)
        total = sum(d["n"] for d in dist.values())
        self.assertEqual(total, 18)
        for d in dist.values():
            self.assertLessEqual(d["weighed"], d["n"])

    def test_cli_round_trip_and_fresh_destination(self):
        with tempfile.TemporaryDirectory() as t:
            t = Path(t)
            d = synthetic.write(t / "in", "signal", 3)
            args = [str(t / "out"), "--trace", str(d / "trace-1.txt"), str(d / "trace-2.txt"),
                    "--club", str(d / "club.txt"), "--phase", str(d / "phase.txt"), "--labels", str(d / "labels.csv")]
            with contextlib.redirect_stdout(io.StringIO()):
                self.assertEqual(timeline.main(args), 0)
                self.assertEqual(score.main([str(t / "out")]), 0)
            summary = json.loads((t / "out" / "summary-1000.json").read_text())
            self.assertEqual(summary["summary"]["trace_only"]["recent"], "12/12")
            with self.assertRaises(SystemExit), contextlib.redirect_stderr(io.StringIO()):
                timeline.main(args)

    def test_label_kind_is_validated(self):
        with tempfile.TemporaryDirectory() as t:
            p = Path(t) / "l.csv"
            p.write_text("local_time,species,oz,source,kind\n10:00:00,Cobia,10,screenshot,legendary\n")
            with self.assertRaises(ValueError):
                timeline.read_labels(p)


if __name__ == "__main__":
    unittest.main()
