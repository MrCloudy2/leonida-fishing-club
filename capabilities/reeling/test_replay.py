"""Synthetic samples only. No private captures or runtime required."""
from dataclasses import replace
import math
import unittest

from replay import Sample, interval, project, rows, signal


A = Sample(1000, 500, 7, 1, 9, 1, 0, 1, .5, .5, .75, 12, 0)
B = replace(A, ms=1050, timer=550, line=11)


class Replay(unittest.TestCase):
    def unchanged(self, a, b):
        reason, zero, four = project(a, b, True)
        self.assertNotEqual(reason, "inward")
        self.assertEqual(zero, four)

    def test_matched_inputs_both_modes(self):
        for mode in (0, 1):
            stick = 32000 if mode == 0 else 0
            a, b = replace(A, mode=mode, stick=stick), replace(B, mode=mode, stick=stick)
            self.assertEqual(project(a, b), ("unverified", .5, .5))
            self.assertEqual(project(a, b, True), ("inward", .5, .6))

    def test_missing_or_inconsistent(self):
        for changes in (dict(mode=-1), dict(active=-1), dict(rod=-1), dict(epoch=0),
                        dict(amount=math.nan), dict(speed=math.nan), dict(line=0),
                        dict(coefficient=math.inf), dict(speed=.2), dict(flags=3),
                        dict(rod=16), dict(stick=-1), dict(stick=50000)):
            self.unchanged(replace(A, **changes), replace(B, **changes))

    def test_gap_stale_and_pause(self):
        for changes in (dict(ms=1151), dict(ms=1000), dict(ms=999),
                        dict(timer=500), dict(timer=499), dict(timer=651)):
            self.unchanged(A, replace(B, **changes))
        self.assertEqual(interval(A, replace(B, timer=500)), "pause")

    def test_non_hooked_and_unknown(self):
        for phase in (-1, 0, 8, 10, 127):
            self.unchanged(replace(A, phase=phase), replace(B, phase=phase))
        self.assertEqual(signal(replace(A, phase=8)), "lure")

    def test_loss_interruption_and_switch(self):
        self.unchanged(None, B)
        self.unchanged(A, None)
        for changes in (dict(rod=2), dict(phase=-1), dict(epoch=8), dict(mode=0),
                        dict(coefficient=.8), dict(phase=8)):
            self.unchanged(A, replace(B, **changes))
        self.assertEqual(signal(replace(A, rod=2)), "break")

    def test_idle_outward_and_payout(self):
        for changes in (dict(flags=0, amount=0, active=0), dict(flags=2, amount=-.5),
                        dict(active=1, amount=0, speed=0)):
            self.unchanged(replace(A, **changes), replace(B, **changes))
        self.unchanged(A, replace(B, line=13))
        self.unchanged(A, replace(B, line=A.line))
        idle = replace(A, flags=0, amount=0, active=0)
        self.assertEqual(interval(idle, replace(idle, ms=1050, timer=550, line=13)), "idle-lengthening")

    def test_stale_speed_after_fight(self):
        # The task may retain speed after the getter clears its active flag.
        finished = replace(B, phase=11, speed=.9, amount=0, active=0, flags=0)
        self.unchanged(A, replace(B, phase=11))
        self.unchanged(finished, replace(finished, ms=1100, timer=600))

    def test_stick_mode_requires_corroboration(self):
        self.unchanged(replace(A, mode=0, stick=1400), replace(B, mode=0, stick=1400))
        self.unchanged(replace(A, mode=0, stick=33000), replace(B, mode=0, stick=1400))
        self.unchanged(replace(A, mode=99), replace(B, mode=99))

    def test_memory_comparison_cannot_enable_projection(self):
        for stick in (-1, 1400):
            a, b = replace(A, mode=0, stick=stick), replace(B, mode=0, stick=stick)
            self.assertEqual(interval(a, b, check_pad=False), "inward")
            self.unchanged(a, b)
            self.assertNotEqual(interval(a, replace(b, phase=11), check_pad=False), "inward")

    def test_log_boundaries(self):
        line = "[time] F04b row 1000,500,7,1,9,1,0,1,0.5,0.5,0.75,12,0\n"
        self.assertEqual(list(rows(["unrelated", "F04b start", line, "F04b row 1,2",
                                    line.replace("500", "bad"), "F04b fault"])),
                         [None, A, None, None, None])
