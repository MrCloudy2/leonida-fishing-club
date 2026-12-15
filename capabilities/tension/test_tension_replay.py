"""Synthetic replay and demo tests for F05. Logs are generated here; no capture is read."""
import io
import json
from pathlib import Path
import re
import sys
import tempfile
import dataclasses
import math
import unittest
from contextlib import redirect_stdout

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))

import demo  # noqa: E402
import display as D  # noqa: E402
import replay as P  # noqa: E402
import synthetic as S  # noqa: E402


def parsed(rows):
    return list(P.R.parse(S.log_lines(rows)))


def one_pause(a, b):
    return lambda t: not a <= t < b


class Replay(unittest.TestCase):
    def test_identical_fight_at_every_rank(self):
        logs = [("1:synthetic", parsed(S.fight(duration=26000)))]
        out = P.analyze(logs)
        self.assertEqual(len(out["fights"]), 1)
        self.assertEqual(set(out["ranks"]), set(D.RANKS))
        hooked = {x["observed_ms"] for x in out["ranks"].values()}
        self.assertEqual(len(hooked), 1)              # same samples for every rank
        for r, x in out["ranks"].items():
            self.assertGreater(x["coverage"], 0.8, r)
            self.assertLessEqual(x["coverage"], 1.0)
        rise = [out["ranks"][r]["delay"]["rising"]["upper"]["median"] for r in (0, 4)]
        self.assertLess(rise[1], rise[0])
        json.dumps(out)                                 # derived statistics only, serializable
        self.assertNotIn("rows", json.dumps(out["ranks"]))

    def test_interruptions_are_hidden_and_recover(self):
        rows = parsed(S.fight(duration=26000, events=demo.INTERRUPTIONS))
        for r in D.RANKS:
            reasons = {v.reason for v in P.views(rows, r)}
            self.assertTrue({"no-data", "paused", "gap", "ambiguous", "reset", "warming", "ok"} <= reasons, r)
        self.assertEqual(len(P.fights(rows)), 2)         # the reload starts a new epoch

    def test_unsupported_probe_line_is_a_boundary(self):
        rows = parsed(S.fight(events=((5000, "unsupported"),)))
        self.assertIn(None, rows)
        vs = P.views(rows, 4)
        k = rows.index(None, 1)                          # row 0 is the probe start line
        self.assertEqual(vs[k].reason, "unsupported")
        self.assertEqual(vs[k + 1].reason, "warming")
        self.assertEqual(len(P.fights(rows)), 2)

    def test_button_tail_and_stick_release_measured_separately(self):
        hands = one_pause(2000, 4500)                    # release during the first struggle
        button = parsed(S.fight(duration=6000, mode=1, hands=hands))
        stick = parsed(S.fight(duration=6000, mode=0, hands=hands, seed=6))
        out = P.analyze([("1:button", button), ("2:stick", stick)], ranks=(0, 4))
        b, s = out["ranks"][4]["releases"]["button"], out["ranks"][4]["releases"]["stick"]
        self.assertEqual((b["releases"], s["releases"]), (1, 1))
        self.assertEqual(b["rose_after"], 1)            # tension kept rising with hands off
        self.assertGreater(b["first_decrease_upper"]["min"], 1000)
        self.assertLess(s["first_decrease_upper"]["max"], 300)
        self.assertEqual(s["rose_after"], 0)

    def test_taps_are_not_releases(self):
        rows = parsed(S.fight(duration=6000))           # tapping with one pause at 2.5-4.2 s
        s, e = P.fights(rows)[0]
        presses = sum(1 for k in range(s + 1, e) if rows[k].buttons & S.BUTTON_X and not rows[k - 1].buttons & S.BUTTON_X)
        self.assertGreater(presses, 10)
        self.assertEqual(len(P.releases(rows, P.views(rows, 0), P.segments(rows, s, e))), 1)

    def test_swings_ignore_a_blip_before_the_rise(self):
        class Row:
            def __init__(self, t, v):
                self.timer, self.tension = t, v
        vals = [0, 0.01, 0, 0, 0, 0, 0.02, 0.04, 0.06, 0.08, 0.06, 0.03, 0.0]
        rows = [Row(100 * k, v) for k, v in enumerate(vals)]
        got = P.swings(rows, 0, len(rows))
        self.assertEqual(got[0][:2], ("rising", 6))
        self.assertEqual(got[1][:2], ("easing", 10))

    def test_cli_writes_json(self):
        with tempfile.TemporaryDirectory() as d:
            log = Path(d, "synthetic.log")
            log.write_text("\n".join(S.log_lines(S.fight())) + "\n")
            out = Path(d, "summary.json")
            with redirect_stdout(io.StringIO()) as buf:
                P.main([str(log), "--json", str(out)])
            self.assertIn("rank tier", buf.getvalue())
            self.assertEqual(len(json.loads(out.read_text())["fights"]), 1)


def hooked(rows):
    s, e = P.fights(rows)[0]
    return s, e


def edit(rows, start, stop=None, **change):
    """Replace fields on rows[start:stop] (synthetic rows only)."""
    stop = len(rows) if stop is None else stop
    out = list(rows)
    for k in range(start, stop):
        if out[k] is None:
            continue
        values = {key: (f(out[k]) if callable(f) else f) for key, f in change.items()}
        out[k] = dataclasses.replace(out[k], **values)
    return out


class Review(unittest.TestCase):
    """Regression tests from the PR #15 review."""

    def setUp(self):
        self.rows = parsed(S.fight(duration=6000))
        self.s, self.e = hooked(self.rows)
        self.base = P.analyze([("1:x", self.rows)], ranks=(0, 4))

    def check_split(self, rows):
        out = P.analyze([("1:x", rows)], ranks=(0, 4))
        self.assertEqual(len(out["fights"]), 1)                 # one cast, not extra fights
        f = out["fights"][0]
        self.assertEqual(f["segments"], 2)
        self.assertLessEqual(f["observed_ms"], self.base["fights"][0]["observed_ms"])
        self.assertGreater(f["observed_ms"], self.base["fights"][0]["observed_ms"] - 200)
        for x in out["ranks"].values():
            self.assertLessEqual(x["coverage"], 1.0)
            self.assertGreater(x["coverage"], 0.5)
        return out

    def test_missing_run_counts_as_one_interruption(self):
        rows = edit(self.rows, self.s + 20, self.s + 23, tension=float("nan"))
        fight = P.analyze([("1:x", rows)])["fights"][0]
        self.assertEqual(fight["unobserved_breaks"], 1)
        self.assertEqual(fight["invalid_samples"], 3)

    def test_forward_gap_is_unobserved(self):
        a = self.s + 50
        rows = edit(self.rows, a, timer=lambda r: r.timer + 60000, ms=lambda r: r.ms + 60000)
        self.check_split(rows)

    def test_clock_reversal_is_unobserved(self):
        rows = edit(self.rows, self.s + 50, timer=lambda r: r.timer - 90000)
        self.check_split(rows)

    def test_swings_do_not_cross_a_gap(self):
        # Flat 0.10, a gap, then flat 0.20: no reference swing may join the two sides.
        rows = edit(self.rows, self.s, self.s + 40, tension=0.1)
        rows = edit(rows, self.s + 40, self.s + 80, tension=0.2, timer=lambda r: r.timer + 5000, ms=lambda r: r.ms + 5000)
        segs = P.segments(rows, self.s, self.s + 80)
        self.assertEqual(len(segs), 2)
        self.assertEqual([P.swings(rows, a, b) for a, b in segs], [[], []])

    def test_pause_splits_segments(self):
        rows = parsed(S.fight(duration=6000, events=((3000, "pause"),)))
        out = P.analyze([("1:x", rows)], ranks=(4,))
        self.assertEqual(len(out["fights"]), 1)
        self.assertGreaterEqual(out["fights"][0]["segments"], 2)
        self.assertLessEqual(out["ranks"][4]["coverage"], 1.0)

    def test_all_nan_is_excluded(self):
        rows = edit(self.rows, self.s, self.e, tension=math.nan)
        out = P.analyze([("1:x", rows)])
        self.assertEqual(out["fights"], [])
        self.assertEqual(out["excluded"][0]["reason"], "no-valid-tension")
        self.assertIsNone(out["ranks"][0]["coverage"])
        self.assertIn("excluded", P.report(out))

    def test_f04b_unsupported_mode_and_no_fights(self):
        f04b = edit(self.rows, 0, source="F04b", tension=math.nan)
        mode2 = edit(self.rows, 0, mode=2)
        lure = [r for r in self.rows if r is not None and r.phase != 9]
        out = P.analyze([("1:a", f04b), ("2:b", mode2), ("3:c", lure)])
        self.assertEqual(out["fights"], [])
        self.assertEqual(sorted(x["reason"] for x in out["excluded"]), ["no-tension-field", "unsupported-mode"])
        text = P.report(out)
        self.assertIn("none", text)
        with tempfile.TemporaryDirectory() as d:
            log = Path(d, "lure.log")
            log.write_text("\n".join(S.log_lines(S.fight(duration=0, lead=5, tail=0)[:5])) + "\n")
            with redirect_stdout(io.StringIO()):
                P.main([str(log), "--json", str(Path(d, "o.json"))])

    def test_swing_qualifying_on_last_tick(self):
        class Row:
            def __init__(self, t, v):
                self.timer, self.tension = t, v
        rows = [Row(0, 0.0), Row(55, 0.0), Row(110, P.SWING + 0.01)]
        self.assertEqual(P.swings(rows, 0, 3), [("rising", 2, 2)])
        rows = [Row(0, 0.2), Row(55, 0.2 - P.SWING - 0.01)]
        self.assertEqual(P.swings(rows, 0, 2), [("easing", 1, 1)])

    def _release(self, **events):
        hands = one_pause(2000, 4500)
        rows = parsed(S.fight(duration=6000, mode=1, hands=hands))
        s, e = hooked(rows)
        t0 = rows[s].timer
        i = next(k for k in range(s, e) if rows[k].timer - t0 >= 2000 and not rows[k].buttons & S.BUTTON_X)
        for when, change in events.items():
            k = next(k for k in range(s, e) if rows[k].timer - t0 >= int(when[1:]))
            rows = edit(rows, k, k + 1, **change)
        rel = P.releases(rows, P.views(rows, 4), P.segments(rows, s, e))
        return rows, rel

    def test_release_baseline(self):
        _, rel = self._release()
        self.assertEqual(len(rel), 1)
        self.assertIsNotNone(rel[0]["first_decrease"])

    def test_hidden_cue_is_censored_not_a_stop(self):
        # A pause-free hide: an ambiguous jump 300 ms after the release hides the cue.
        rows, rel = self._release(t2300=dict(tension=0.9))
        self.assertTrue(rel)
        for x in rel:
            self.assertIsNone(x["cue_stop"])
            self.assertIn(x["cue_censored"], ("cue-hidden:ambiguous", "segment-end"))

    def test_unknown_pad_ends_the_release(self):
        rows, rel = self._release(t3200=dict(buttons=-1))
        self.assertEqual(len(rel), 1)
        self.assertEqual(rel[0]["ended_by"], "unknown-pad")
        self.assertIsNone(rel[0]["first_decrease"])
        self.assertEqual(rel[0]["first_decrease_censored"], "unknown-pad")

    def test_missing_tension_ends_the_release(self):
        rows, rel = self._release(t3200=dict(tension=math.nan))
        self.assertEqual(len(rel), 1)
        self.assertEqual(rel[0]["ended_by"], "segment-end")
        self.assertIsNone(rel[0]["first_decrease"])


class Demo(unittest.TestCase):
    def test_text_and_page(self):
        with tempfile.TemporaryDirectory() as d:
            page = Path(d, "demo.html")
            with redirect_stdout(io.StringIO()) as buf:
                demo.main(["--interruptions", "--landings", "0,100", "--html", str(page)])
            text = buf.getvalue()
            self.assertIn("rank 0 (basic)", text)
            self.assertIn("rank 4 (experienced)", text)
            for reason in ("paused", "gap", "warming", "not-hooked", "no-data", "ambiguous", "reset"):
                self.assertIn(reason, text)
            html = page.read_text()
            self.assertTrue(html.startswith("<!DOCTYPE html>"))
            svg = html[html.index("<svg"):html.index("</svg>")]
            self.assertNotRegex(svg, re.compile(r"danger|break|snap|safe|limit|threshold|zone", re.I))
            self.assertNotIn("http", html.replace("http://www.w3.org", ""))   # no network fetches

    def test_rank_arguments(self):
        with self.assertRaises(SystemExit):
            with redirect_stdout(io.StringIO()):
                demo.main(["--ranks", "5"])


if __name__ == "__main__":
    unittest.main()
