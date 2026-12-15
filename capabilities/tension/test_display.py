"""Synthetic tests for the F05 tension cue. No game data."""
import dataclasses
import math
from pathlib import Path
import re
import sys
import unittest

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
sys.path.insert(0, str(HERE.parent / "reeling"))

import display as D  # noqa: E402
import skill  # noqa: E402

FORBIDDEN = re.compile(r"danger|break|snap|safe|limit|threshold|warn|%|(?<![\d.])0\.50?(?![\ds])", re.I)


def feed(cue, values, start=1000, step=55, epoch=1, mode=1, phase=9, wall0=None):
    """Feed tension values one tick apart. Returns the views."""
    wall0 = start + 10**6 if wall0 is None else wall0
    out = []
    for k, v in enumerate(values):
        out.append(cue.feed(D.Sample(start + k * step, wall0 + k * step, epoch, mode, phase, v)))
    return out


def ramp(n, a, rate_per_s, step=55):
    return [round(max(0.0, min(1.0, a + rate_per_s * k * step / 1000)), 2) for k in range(n)]


class Basics(unittest.TestCase):
    def test_flat_signal_is_steady_at_every_rank(self):
        # Regression: a zero slow-window rate once satisfied the rising rule.
        for r in D.RANKS:
            v = feed(D.TensionCue(r), [0.0] * 60)[-1]
            self.assertTrue(v.shown, r)
            self.assertEqual(v.direction, "steady", r)
            v = feed(D.TensionCue(r), [0.3] * 60)[-1]
            self.assertEqual(v.direction, "steady", r)

    def test_rise_and_ease(self):
        for r in D.RANKS:
            up = ramp(80, 0.0, 0.1)
            vs = feed(D.TensionCue(r), up + ramp(30, up[-1], -0.15)[1:])
            self.assertEqual(vs[39].direction, "rising", r)
            self.assertEqual(vs[-1].direction, "easing", r)

    def test_detail_grows_with_rank(self):
        values = ramp(40, 0.0, 0.3)
        low, practised, top = (feed(D.TensionCue(r), values)[-1] for r in (0, 2, 4))
        self.assertEqual((low.strength, low.level, low.peak), (0, None, None))
        self.assertIsNone(practised.level)
        self.assertGreaterEqual(practised.strength, 1)
        self.assertEqual(top.strength, 3)
        self.assertAlmostEqual(top.level, values[-1])
        self.assertAlmostEqual(top.peak, values[-1])

    def test_faster_ranks_respond_sooner_on_identical_samples(self):
        values = [0.0] * 30 + ramp(60, 0.0, 0.1)
        first = {}
        for r in D.RANKS:
            vs = feed(D.TensionCue(r), values)
            first[r] = next(k for k in range(30, len(vs)) if vs[k].shown and vs[k].direction == "rising")
        self.assertEqual([first[r] for r in sorted(first)], sorted(first.values(), reverse=True))
        self.assertLess(first[4], first[0])

    def test_slow_drift_seen_by_slow_window_tiers(self):
        values = [0.0] * 30 + ramp(80, 0.0, 0.035)
        vs = feed(D.TensionCue(4), values)
        self.assertEqual(vs[-1].direction, "rising")

    def test_hold_limits_flicker(self):
        # A sawtooth with 4-tick teeth: no direction may last less than the hold.
        values = [0.2 + (0.04 if (k // 4) % 2 else 0) for k in range(200)]
        for r in D.RANKS:
            cue = D.TensionCue(r)
            vs = feed(cue, values)
            changes = [k for k in range(1, len(vs)) if vs[k].shown and vs[k - 1].shown
                       and vs[k].direction != vs[k - 1].direction]
            for a, b in zip(changes, changes[1:]):
                self.assertGreaterEqual((b - a) * 55, D.PROFILES[r].hold_ms, r)

    def test_chevrons_hold_too(self):
        # Rate alternates between slow and fast every 3 ticks while always rising.
        values, v = [], 0.0
        for k in range(120):
            v += 0.02 if (k // 3) % 2 else 0.005
            values.append(round(v, 3))
        vs = feed(D.TensionCue(4), values)
        last = None
        for k in range(1, len(vs)):
            if vs[k].shown and vs[k - 1].shown and vs[k].strength != vs[k - 1].strength:
                if last is not None:
                    self.assertGreaterEqual((k - last) * 55, D.PROFILES[4].hold_ms)
                last = k

    def test_strength_never_contradicts_direction(self):
        # A gentle decline inside the hysteresis band keeps the old direction, at one chevron.
        values = ramp(30, 0.0, 0.3) + [round(0.5 - 0.0022 * k, 4) for k in range(1, 30)]
        # From tick 37 the whole 300 ms trend window lies in the decline.
        held = [v for v in feed(D.TensionCue(4), values)[37:] if v.direction == "rising"]
        self.assertTrue(held)
        self.assertTrue(all(v.strength == 1 for v in held))

    def test_peak_expires(self):
        cue = D.TensionCue(4)
        down = [round(0.4 - 0.03 * k, 2) for k in range(11)]
        vs = feed(cue, down + [0.1] * int(D.PEAK_MS / 55 + 5))
        self.assertAlmostEqual(vs[15].peak, 0.4)
        self.assertEqual(vs[15].peak_age_ms, 15 * 55)
        self.assertAlmostEqual(vs[-1].peak, 0.1)


class Hiding(unittest.TestCase):
    def assertRecovers(self, vs, k, reason):
        self.assertFalse(vs[k].shown)
        self.assertEqual(vs[k].reason, reason)
        self.assertEqual(vs[k + 1].reason, "warming")
        self.assertTrue(vs[-1].shown)

    def test_missing_value(self):
        vals = [0.1] * 20 + [math.nan] + [0.1] * 30
        self.assertRecovers(feed(D.TensionCue(0), vals), 20, "no-data")

    def test_out_of_range_and_jump_are_ambiguous(self):
        for bad in (1.2, -0.01, 0.35):
            vals = [0.1] * 20 + [bad] + [0.1] * 30
            self.assertRecovers(feed(D.TensionCue(2), vals), 20, "ambiguous")

    def test_gap_in_game_or_wall_time(self):
        cue = D.TensionCue(4)
        feed(cue, [0.1] * 20)
        v = cue.feed(D.Sample(1000 + 20 * 55 + 400, 10**6 + 1000 + 20 * 55 + 400, 1, 1, 9, 0.1))
        self.assertEqual(v.reason, "gap")
        cue = D.TensionCue(4)
        feed(cue, [0.1] * 20)
        v = cue.feed(D.Sample(1000 + 20 * 55, 10**6 + 1000 + 19 * 55 + 400, 1, 1, 9, 0.1))
        self.assertEqual(v.reason, "gap")

    def test_pause_freezes_game_timer(self):
        cue = D.TensionCue(4)
        feed(cue, [0.2] * 20)
        last = 1000 + 19 * 55
        for k in range(5):
            v = cue.feed(D.Sample(last, 10**6 + last + 60 * (k + 1), 1, 1, 9, 0.2))
            self.assertEqual(v.reason, "paused")
        v = cue.feed(D.Sample(last + 55, 10**6 + last + 360, 1, 1, 9, 0.2))
        self.assertEqual(v.reason, "warming")

    def test_reload_mode_change_and_clock_reversal_reset(self):
        for change in (dict(epoch=2), dict(mode=0), dict(timer=10)):
            cue = D.TensionCue(4)
            feed(cue, [0.4] + [0.1] * 20)
            s = dict(timer=1000 + 21 * 55, wall=10**6 + 1000 + 21 * 55, epoch=1, mode=1, phase=9, tension=0.1)
            s.update(change)
            v = cue.feed(D.Sample(**s))
            self.assertEqual(v.reason, "reset", change)

    def test_unsupported_mode_or_build(self):
        self.assertEqual(feed(D.TensionCue(), [0.1] * 5, mode=2)[-1].reason, "unsupported")
        cue = D.TensionCue()
        v = cue.feed(D.Sample(1, 2, 1, 1, 9, 0.1, supported=False))
        self.assertEqual(v.reason, "unsupported")

    def test_cast_exit_clears_history_and_peak(self):
        cue = D.TensionCue(4)
        feed(cue, [0.4] * 30)
        self.assertEqual(feed(cue, [0.0], start=1000 + 30 * 55, phase=11)[0].reason, "not-hooked")
        vs = feed(cue, [0.05] * 30, start=1000 + 31 * 55)
        self.assertEqual(vs[0].reason, "warming")
        self.assertAlmostEqual(vs[-1].peak, 0.05)

    def test_stale_between_samples(self):
        cue = D.TensionCue(0)
        self.assertEqual(cue.at(0).reason, "not-hooked")
        feed(cue, [0.1] * 30)
        last_wall = 10**6 + 1000 + 29 * 55
        self.assertTrue(cue.at(last_wall + 100).shown)
        self.assertEqual(cue.at(last_wall + 151).reason, "stale")


class Ranks(unittest.TestCase):
    def test_invalid_ranks(self):
        for bad in (-1, 5, True, 1.0, "4", None):
            with self.assertRaises(ValueError):
                D.TensionCue(bad)

    def test_rank_applies_at_next_cast(self):
        cue = D.TensionCue(0)
        feed(cue, [0.1] * 20)
        cue.set_rank(4)
        self.assertEqual(feed(cue, [0.1] * 5, start=1000 + 20 * 55)[-1].rank, 0)
        feed(cue, [0.0], start=1000 + 25 * 55, phase=11)
        self.assertEqual(feed(cue, [0.1] * 20, start=1000 + 26 * 55)[-1].rank, 4)

    def test_landing_boundaries_map_to_profiles(self):
        tiers = {0: "basic", 9: "basic", 10: "basic", 24: "basic", 25: "practised", 49: "practised",
                 50: "experienced", 99: "experienced", 100: "experienced", 10**6: "experienced"}
        for landings, tier in tiers.items():
            rank = skill.rank_for(landings).rank
            self.assertEqual(D.PROFILES[rank].tier, tier, landings)
        self.assertIsNot(D.PROFILES[skill.rank_for(99).rank], D.PROFILES[skill.rank_for(100).rank])
        self.assertTrue(D.PROFILES[skill.rank_for(100).rank].peak)


class Presentation(unittest.TestCase):
    def test_no_input_fields(self):
        names = {f.name for f in dataclasses.fields(D.Sample)}
        self.assertFalse(names & {"buttons", "button", "stick", "rx", "ry", "input", "pressed"})

    def test_text_is_monochrome_and_has_no_threshold_language(self):
        values = ramp(40, 0.0, 0.3) + [math.nan] + ramp(40, 0.6, -0.25) + [0.0] * 20
        for r in D.RANKS:
            for v in feed(D.TensionCue(r), values):
                t = v.text()
                self.assertNotRegex(t, FORBIDDEN)
                self.assertNotIn("\x1b", t)
                if v.shown:
                    self.assertRegex(t, r"[▲▼■]+ +(RISING|EASING|STEADY)")

    def test_bar_has_no_marks_or_frame(self):
        b = D.bar(0.44, 0.5)
        self.assertEqual(set(b) - {"▮", " ", "╎"}, set())
        self.assertEqual(len(D.bar(1.0)), 20)
        self.assertNotIn("╎", D.bar(0.3, 0.3))


if __name__ == "__main__":
    unittest.main()
