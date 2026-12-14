from dataclasses import replace
import math
import unittest

from skill import Catch, History, Profile, rank_for
from simulator import Context, Reel, ReelSlot


A = Profile("profile-A", "session-1", "latest", True)
B = Profile("profile-B", "session-1", "other", True)
SAFE = Context(A, enabled=True, build_verified=True, mode="free_roam", exclusive=True)


def catch(key, profile=A, outcome="landed"):
    return Catch(profile, key, outcome, "free_roam", True)


def history(n):
    events = History({A.owner: A.checkpoint, B.owner: B.checkpoint})
    events.bind(A)
    for i in range(n):
        events.record(catch(f"catch-{i}"))
    return events


class Progression(unittest.TestCase):
    def test_thresholds(self):
        for count, rank, bonus, left in [
            (0, 0, 0, 10), (9, 0, 0, 1), (10, 1, 5, 15), (24, 1, 5, 1),
            (25, 2, 10, 25), (49, 2, 10, 1), (50, 3, 15, 50), (99, 3, 15, 1),
            (100, 4, 20, None), (101, 4, 20, None), (10**12, 4, 20, None),
        ]:
            with self.subTest(count=count):
                s = rank_for(count)
                self.assertEqual((s.landings, s.rank, s.bonus_percent, s.to_next),
                                 (count, rank, bonus, left))
                self.assertAlmostEqual(s.multiplier, 1 + bonus / 100)
        self.assertEqual(rank_for(9).phone(), "Rank 0 | Reel +0% | 1 to next")
        self.assertEqual(rank_for(100).phone(), "Rank 4 | Reel +20% | MAX")

    def test_invalid_totals(self):
        for count in (-1, 0.1, True, None, "100"):
            with self.assertRaises(ValueError):
                rank_for(count)

    def test_same_fish_and_distinct_ids(self):
        h = history(0)
        for key, action in [("bass-1", "kept"), ("bass-2", "released")]:
            self.assertTrue(h.record(catch(key, outcome=action)))
            for repeat in ("landed", "kept", "released"):
                self.assertFalse(h.record(catch(key, outcome=repeat)))
        self.assertEqual(h.summary(), rank_for(2))

    def test_exclusions(self):
        h = history(9)
        e = catch("new")
        for bad in (replace(e, mode="mission"), replace(e, mode="unknown"),
                    replace(e, recognized=False), replace(e, recognized=None),
                    replace(e, profile=B), replace(e, profile=replace(A, session="old")),
                    *(catch(key) for key in ("", " ", " padded", None)),
                    *(catch("new", outcome=kind) for kind in
                      ("bite", "missed", "lost", "escape", "line_break", "unknown"))):
            self.assertFalse(h.record(bad))
        self.assertEqual(h.summary(), rank_for(9))
        self.assertTrue(h.record(e))  # earlier non-landings never consumed the ID

    def test_economy_and_legacy_totals_are_not_landings(self):
        h = history(25)
        for action in ("legacy_total", "sold", "licence_spent", "licence_expired", "reward"):
            self.assertFalse(h.record(catch("1000", outcome=action)))
        self.assertEqual(h.summary(), rank_for(25))

    def test_switch_rollback_and_replay(self):
        h = history(10)
        self.assertTrue(h.bind(B))
        self.assertEqual(h.summary(), rank_for(0))
        self.assertFalse(h.record(catch("catch-0", B)))  # globally stable ID
        self.assertTrue(h.record(catch("other-fish", B)))
        for bad in (None, replace(A, verified=False), replace(A, session=""),
                    replace(A, owner="unbound"), replace(A, checkpoint="older")):
            self.assertFalse(h.bind(bad))
            self.assertIsNone(h.summary())
            self.assertFalse(h.record(catch("orphan")))
        resumed = replace(A, session="session-2")
        self.assertTrue(h.bind(resumed))
        self.assertFalse(h.record(catch("catch-0", resumed)))
        self.assertFalse(h.record(catch("stale", A)))
        self.assertEqual(h.summary(), rank_for(10))
        h.bind(B)
        self.assertEqual(h.summary(), rank_for(1))


class Simulation(unittest.TestCase):
    def setUp(self):
        self.events = history(100)
        self.slot = ReelSlot(1.375)
        self.reel = Reel(self.events, self.slot)

    def start(self):
        self.assertTrue(self.reel.begin(SAFE))
        self.assertAlmostEqual(self.reel.sample(SAFE, 0.6, hooked=True), 1.65)

    def test_snapshot_next_cast_and_rank_zero(self):
        for threshold in (10, 25, 50, 100):
            h = history(threshold - 1)
            r = Reel(h, self.slot)
            original = self.slot.reading
            self.assertTrue(r.begin(SAFE))
            self.assertTrue(h.record(catch("threshold")))
            self.assertFalse(r.begin(SAFE))
            before = r.sample(SAFE, 1, hooked=True)
            self.assertAlmostEqual(before, original.value * rank_for(threshold - 1).multiplier)
            if threshold == 10:
                self.assertIs(self.slot.reading, original)
            r.stop()
            self.assertTrue(r.begin(SAFE))
            self.assertAlmostEqual(r.sample(SAFE, 1, hooked=True),
                                   original.value * rank_for(threshold).multiplier)
            r.stop()

    def test_active_only_and_no_compounding(self):
        self.start()
        written = self.slot.reading
        for _ in range(120):
            self.assertAlmostEqual(self.reel.sample(SAFE, .2, hooked=True), 1.65)
            self.assertIs(self.slot.reading, written)
        for amount, hooked in ((0, True), (-.4, True), (.5, False)):
            self.assertEqual(self.reel.sample(SAFE, amount, hooked=hooked), 1.375)
            self.assertIsNone(self.slot.reading.owner)
            self.assertAlmostEqual(self.reel.sample(SAFE, .1, hooked=True), 1.65)

    def test_disable_exit_interruption_and_reload(self):
        for _ in range(25):
            self.start()
            self.reel.stop()
            restored = self.slot.reading
            self.reel.stop()
            self.assertEqual(self.reel.sample(SAFE, .5, hooked=True), 1.375)
            self.assertIs(self.slot.reading, restored)
        self.start()
        self.reel.stop()  # orderly reload
        fresh = Reel(self.events, self.slot)
        self.assertEqual(fresh.sample(SAFE, 1, hooked=True), 1.375)
        self.slot.write(2.0)
        self.assertTrue(fresh.begin(SAFE))
        self.assertEqual(fresh.sample(SAFE, 1, hooked=True), 2.4)
        fresh.stop()
        self.assertEqual(self.slot.reading.value, 2.0)

    def test_conflict_even_same_value_or_changed_back(self):
        for takeover in (1.65, 3.0, 1.375):
            self.slot.write(1.375)
            self.start()
            self.slot.write(7, "other")
            foreign = self.slot.write(takeover, "other")
            self.assertEqual(self.reel.sample(SAFE, 1, hooked=True), takeover)
            self.reel.stop()
            self.assertFalse(self.reel.begin(SAFE))
            self.assertIs(self.slot.reading, foreign)

    def test_reload_without_cleanup_and_unowned_drift(self):
        self.start()
        fresh = Reel(self.events, self.slot)
        self.assertFalse(fresh.begin(SAFE))
        fresh.stop()
        self.assertAlmostEqual(self.slot.reading.value, 1.65)
        replacement = self.slot.write(1.65)  # external write without an owner tag
        self.reel.stop()
        self.assertIs(self.slot.reading, replacement)

    def test_fail_closed_before_and_during_cast(self):
        for invalid in (None, Context(A), replace(SAFE, enabled=False),
                        replace(SAFE, build_verified=False),
                        replace(SAFE, mode="mission"), replace(SAFE, mode="unknown"),
                        replace(SAFE, exclusive=False), replace(SAFE, profile=B),
                        replace(SAFE, profile=replace(A, verified=False))):
            self.assertFalse(self.reel.begin(invalid))
            self.start()
            self.assertEqual(self.reel.sample(invalid, 1, hooked=True), 1.375)
            self.assertEqual(self.reel.sample(SAFE, 1, hooked=True), 1.375)

    def test_switch_away_and_back_invalidates_cast(self):
        self.start()
        self.events.bind(B)
        self.events.bind(A)
        self.assertEqual(self.reel.sample(SAFE, 1, hooked=True), 1.375)
        self.start()
        self.events.bind(replace(A, checkpoint="rolled-back"))
        self.assertEqual(self.reel.sample(SAFE, 1, hooked=True), 1.375)
        self.assertFalse(self.reel.begin(SAFE))

    def test_old_scope_cannot_stop_a_new_cast(self):
        with self.reel.cast(SAFE):
            self.reel.stop()
            self.start()
        self.assertAlmostEqual(self.slot.reading.value, 1.65)
        self.reel.stop()
        self.assertEqual(self.slot.reading.value, 1.375)

    def test_interrupted_cast(self):
        with self.assertRaises(InterruptedError):
            with self.reel.cast(SAFE) as started:
                self.assertTrue(started)
                self.reel.sample(SAFE, .5, hooked=True)
                raise InterruptedError
        self.assertEqual(self.slot.reading.value, 1.375)
        self.assertIsNone(self.slot.reading.owner)
        self.assertIsNone(self.reel.snapshot)

    def test_only_reel_channel_changes(self):
        # The fixture exposes just the reel slot to the adapter.
        fight = {"pull": .75, "struggle": True, "tension": .8, "snag": True,
                 "escape": True, "line_break": True, "reel": self.slot}
        original = fight.copy()
        with self.reel.cast(SAFE):
            for raw in (0, .125, .5, 1, 0, -.5):
                coefficient = self.reel.sample(SAFE, raw, hooked=True)
                self.assertEqual(fight["reel"].reading.value, coefficient)
                self.assertAlmostEqual(raw * coefficient, raw * 1.375 * (1.2 if raw > 0 else 1))
                self.assertEqual(fight, original)

    def test_two_adapters_do_not_stack(self):
        second = Reel(self.events, self.slot)
        self.assertTrue(second.begin(SAFE))
        self.start()
        self.assertAlmostEqual(second.sample(SAFE, 1, hooked=True), 1.65)
        self.assertIsNone(second.snapshot)
        second.stop()
        self.assertAlmostEqual(self.slot.reading.value, 1.65)
        self.reel.stop()
        self.assertEqual(self.slot.reading.value, 1.375)

    def test_bad_baseline_or_input(self):
        for value in (0, -1, math.nan, math.inf, None, True, 1.79e308, 10**400):
            self.slot.write(value)
            self.assertFalse(self.reel.begin(SAFE))
        self.slot.write(1.375)
        for value in (math.inf, math.nan, None, True):
            self.start()
            self.assertEqual(self.reel.sample(SAFE, value, hooked=True), 1.375)
            self.assertIsNone(self.reel.snapshot)
