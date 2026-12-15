"""Replay verdicts on the fixture logs written by test.cpp. No game data."""
import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import replay  # noqa: E402

FIXTURES = os.environ.get('KEEP_TRIAL_FIXTURES', '.build/keep-trial/fixtures')


def load(name):
    with open(os.path.join(FIXTURES, name + '.log'), encoding='utf-8') as f:
        header, events, drops, bad = replay.parse(f)
    screens, unused = replay.classify(events)
    return header, screens, unused, drops, bad


class Replay(unittest.TestCase):
    def test_release_and_recast(self):
        header, screens, unused, drops, bad = load('release')
        self.assertEqual(header['lock'], 'no-pass')
        self.assertEqual([s['verdict'] for s in screens], ['release', 'release'])
        self.assertEqual([s['landing'] for s in screens], [1, 2])
        for s in screens:
            self.assertEqual(s['checks'], [])
            self.assertIn('b_to_release_ms', s)
            self.assertGreaterEqual(s['control_return_ms'], 4000)
            self.assertLess(s['control_return_ms'], 4200)  # first clear, not later flag 8 toggles
            self.assertEqual(s['screen_off_calls'], 3)
            self.assertEqual(s['release_minus_close_ms'], 0)
        self.assertEqual((unused, drops, bad), ([], 0, 0))

    def test_a_then_b_is_release(self):
        _, screens, _, _, _ = load('a-then-b')
        self.assertEqual(screens[0]['verdict'], 'release')
        self.assertEqual(screens[0]['a_presses'], 1)

    def test_no_lock_has_no_overlay(self):
        _, screens, _, _, _ = load('release-nolock')
        self.assertEqual(screens[0]['checks'], [])

    def test_negative_controls_are_never_stow(self):
        expect = {'task-clear': 'task-clear', 'despawn': 'entity-cleanup', 'screen-close': 'screen-closed',
                  'elapsed': 'no-outcome', 'keep-flag-only': 'keep-flag-without-game-keep'}
        for name, reason in expect.items():
            with self.subTest(name=name):
                _, screens, _, _, _ = load(name)
                self.assertEqual(len(screens), 1)
                self.assertEqual(screens[0]['verdict'], 'unknown')
                self.assertIn(reason, screens[0]['reasons'])

    def test_other_ped(self):
        _, screens, _, _, _ = load('other-ped')
        self.assertEqual(screens[0]['verdict'], 'unknown')
        self.assertIn('release-for-other-ped', screens[0]['checks'])
        self.assertTrue(screens[0]['mission'])

    def test_duplicate_close_and_no_landing(self):
        _, screens, _, _, _ = load('duplicate-close')
        self.assertEqual(screens[0]['screen_off_calls'], 2)
        self.assertNotIn('duplicate-screen-off', screens[0]['checks'])
        self.assertIn('no-fresh-landing', screens[0]['checks'])
        self.assertIsNone(screens[0]['landing'])

    def test_synthetic_positive_control(self):
        _, screens, _, _, _ = load('synthetic-stow')
        self.assertEqual(screens[0]['verdict'], 'stow-signal')
        self.assertTrue(screens[0]['game_keep_offered'])

    def test_overflow_reports_drops(self):
        _, screens, _, drops, bad = load('overflow')
        self.assertGreater(drops, 0)
        self.assertEqual(bad, 0)
        self.assertIn('duplicate-release', screens[0]['checks'])

    def test_stale_overlay_detected(self):
        lines = ['E01B1 session=1 observers=10/10 lock=no-pass',
                 '100 landing landing=1 screen=0 ped=- a=1 b=1',
                 '5000 screen-on landing=1 screen=1 ped=- a=0 b=0',
                 '5010 overlay-on landing=1 screen=1 ped=- a=0 b=0',
                 '6000 screen-off landing=1 screen=1 ped=- a=0 b=0']
        header, events, drops, bad = replay.parse(lines)
        screens, _ = replay.classify(events)
        self.assertIn('stale-overlay', screens[0]['checks'])

    def test_unparsed_lines_counted(self):
        _, events, _, bad = replay.parse(['garbage', '1 screen-on landing=0 screen=1 ped=- a=0 b=0'])
        self.assertEqual((len(events), bad), (1, 1))


if __name__ == '__main__':
    unittest.main()
