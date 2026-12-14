"""Synthetic regression tests for the F02 trial analysis. No game data."""
import math
import unittest

import fight_trials as ft


def row(ms, phase=9, rod=8, tension=0.0, f94=0.2, x=False, mode=1, epoch=3, buttons=None, timer=None):
    b = (ft.BUTTON_X if x else 0) if buttons is None else buttons
    t = ms if timer is None else timer
    return (f"[00:00:00.000] F02 row {ms},{t},{epoch},{mode},{phase},0,{rod},1,0.5,0.3,20,"
            f"{tension},{f94},0,{b},0,0,0,0,0,0")


def fight(schedule, step=50, pull=0.2, mode=1, start=1000):
    """schedule: list of (duration_ms, struggle, reel). Tension builds 0.01/50 ms only while
    reeling in a struggle and decays 0.04/50 ms otherwise. Pull is 0.9^k per burst, half in calm."""
    lines, t, tension, k = [row(start - step, phase=8, rod=0, mode=mode)], start, 0.0, -1
    for duration, struggle, reel in schedule:
        if struggle:
            k += 1
        value = pull * 0.9 ** max(k, 0) * (1 if struggle else 0.5)
        for i in range(duration // step):
            tension = min(1, tension + 0.01) if struggle and reel else max(0, tension - 0.04)
            press = reel and (i % 3 == 0 if mode == 1 else True)
            lines.append(row(t, rod=8 if struggle else 0, tension=round(tension, 2), f94=value, x=press, mode=mode))
            t += step
    return lines, t


class FightTrials(unittest.TestCase):
    def analyze(self, lines):
        return ft.analyze(lines)

    def test_pull_ratio_calm_ratio_and_cadence(self):
        lines, t = fight([(5000, True, True), (7000, False, True), (5000, True, False),
                          (7000, False, True), (2000, True, True)])
        lines.append(row(t, phase=11))
        results, summary = self.analyze(lines)
        self.assertEqual(len(results), 1)
        self.assertEqual(summary["pull_ratios"], [0.9, 0.9])
        self.assertEqual(summary["calm_ratios"], [0.5, 0.5])
        self.assertEqual(summary["by_burst"][0]["length_ms"], [5000])
        self.assertEqual(summary["by_burst"][1]["onset_ms"], [12000])
        self.assertEqual(summary["by_burst"][2]["length_ms"], [])  # truncated by the landing
        self.assertEqual(results[0]["outcome"], "landed-presentation")

    def test_tension_needs_reeling_and_falls_on_release(self):
        lines, t = fight([(3000, True, True), (1000, True, False), (1000, True, True), (7000, False, False)])
        lines.append(row(t, phase=11))
        results, summary = self.analyze(lines)
        rel = [r for r in results[0]["releases"] if r["excluded"] is None]
        self.assertEqual([r["struggle"] for r in rel], [True, True])  # mid-struggle pause, final release
        self.assertLessEqual(rel[0]["half_ms"], 1000)
        self.assertIsNotNone(rel[0]["zero_ms"])
        self.assertLessEqual(summary["idle_struggle_max_rise"], 0)

    def test_taps_are_not_releases(self):
        lines, t = fight([(5000, True, True), (7000, False, True)])
        lines.append(row(t, phase=11))
        results, _ = self.analyze(lines)
        self.assertEqual([r for r in results[0]["releases"] if r["excluded"] is None], [])

    def test_stick_mode_uses_magnitude(self):
        lines, t = fight([(3000, True, True), (1000, True, False), (8000, False, False)], mode=0)
        stick = [l.replace(",0,0,0,0,0,0", ",0,0,0,0,0,30000") if f",{ft.BUTTON_X}," in l else l for l in lines]
        stick = [l.replace(f",{ft.BUTTON_X},0,0", ",0,0,0") for l in stick]
        stick.append(row(t, phase=11, mode=0))
        results, _ = self.analyze(stick)
        self.assertEqual(len([r for r in results[0]["releases"] if r["excluded"] is None]), 1)

    def test_break_classification(self):
        def broken(tensions):
            lines = [row(0, phase=8, rod=0)]
            for i, v in enumerate(tensions):
                lines.append(row(50 * (i + 1), tension=v))
            lines.append(row(50 * (len(tensions) + 1), tension=tensions[-1], rod=8 | ft.BROKEN_BIT))
            lines.append(row(50 * (len(tensions) + 2), phase=4, rod=-1, tension=math.nan))
            return self.analyze(lines)[0][0]

        threshold = broken([i / 20 for i in range(21)])
        self.assertEqual(threshold["break_cue"]["kind"], "brief-peak")
        self.assertEqual(threshold["outcome"], "break-candidate")
        held = broken([0.8] * 40)
        self.assertEqual(held["break_cue"]["kind"], "other-elevated")
        low = broken([0.1] * 20)
        self.assertEqual(low["break_cue"]["kind"], "peak-below-shake")

    def test_incomplete_history(self):
        for lines in ([row(0), row(500, phase=4, rod=ft.BROKEN_BIT)],
                      [row(0), row(50, tension=math.nan), row(100, rod=ft.BROKEN_BIT)]):
            result = self.analyze(lines)[0][0]
            self.assertEqual(result["break_cue"]["kind"], "unknown-incomplete-history")
        lines = [row(i, x=i == 0, buttons=-1 if i == 700 else None, tension=0.2 if i < 800 else 0)
                 for i in range(0, 1100, 50)]
        event = self.analyze(lines)[0][0]["releases"][0]
        self.assertEqual(event["excluded"], "missing")
        self.assertIsNone(event["zero_ms"])

    def test_generic_loss_is_never_a_snap(self):
        lines, t = fight([(3000, True, True)])
        lines.append(row(t, phase=4, rod=-1))
        results, summary = self.analyze(lines)
        self.assertEqual(results[0]["outcome"], "loss-unknown")
        self.assertEqual(summary["breaks"], [])

    def test_boundaries_and_gaps(self):
        lines, t = fight([(2000, True, True)])
        lines.append("[00:00:00.000] F02 start ms,timer,...")  # probe restart
        lines += fight([(2000, True, True)], start=t + 1000)[0]
        lines.append("[00:00:00.000] F02 row 1,2,3")  # malformed
        results, _ = self.analyze(lines)
        self.assertEqual([r["exit"] for r in results], ["interrupted", "interrupted"])
        gap, t = fight([(1000, True, True)])
        gap.append(row(t + 400, tension=0.1))
        results, summary = self.analyze(gap)
        self.assertEqual(results[0]["gaps"], 1)
        self.assertEqual(summary["without_gaps"], 0)

    def test_f04b_rows_are_accepted_without_tension(self):
        line = "[00:00:00.000] F04b row {},{},2,1,9,1,{},1,0.5,0.3,0.75,20,1500"
        lines = [line.format(1000 + 50 * i, 1000 + 50 * i, 8 if i < 40 else 0) for i in range(100)]
        results, summary = self.analyze(lines)
        self.assertEqual(results[0]["bursts"][0]["length_ms"], 2000)
        self.assertIsNone(summary["tension_max"])
        self.assertFalse(results[0]["pad"])


if __name__ == "__main__":
    unittest.main()
