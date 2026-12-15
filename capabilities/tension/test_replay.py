"""Synthetic replay and demo tests for F05. Logs are generated here; no capture is read."""
import io
import json
from pathlib import Path
import re
import sys
import tempfile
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
        hooked = {x["hooked_ms"] for x in out["ranks"].values()}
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
        k = rows.index(None)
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
        self.assertGreater(b["tension_stop_upper"]["min"], 1000)
        self.assertLess(s["tension_stop_upper"]["max"], 300)
        self.assertEqual(s["rose_after"], 0)

    def test_taps_are_not_releases(self):
        rows = parsed(S.fight(duration=6000))           # tapping with one pause at 2.5-4.2 s
        s, e = P.fights(rows)[0]
        presses = sum(1 for k in range(s + 1, e) if rows[k].buttons & S.BUTTON_X and not rows[k - 1].buttons & S.BUTTON_X)
        self.assertGreater(presses, 10)
        self.assertEqual(len(P.releases(rows, P.views(rows, 0), s, e)), 1)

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


class Demo(unittest.TestCase):
    def test_text_and_page(self):
        with tempfile.TemporaryDirectory() as d:
            page = Path(d, "demo.html")
            with redirect_stdout(io.StringIO()) as buf:
                demo.main(["--interruptions", "--landings", "0,100", "--html", str(page)])
            text = buf.getvalue()
            self.assertIn("rank 0 (basic)", text)
            self.assertIn("rank 4 (experienced)", text)
            for reason in ("paused", "gap", "warming", "not-hooked"):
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
