"""Replay verdicts on the fixture logs written by test.cpp, and fail-closed mutations of the synthetic
stow. No game data."""
import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import replay  # noqa: E402

FIXTURES = os.environ.get('KEEP_TRIAL_FIXTURES', '.build/keep-trial/fixtures')


def lines(name):
    with open(os.path.join(FIXTURES, name + '.log'), encoding='utf-8') as f:
        return f.read().splitlines()


def screens(text_lines):
    return [s for seg in replay.replay(text_lines) for s in seg['screens']]


def load(name):
    return replay.replay(lines(name))


def index(ls, kind, a=None):
    for i, line in enumerate(ls):
        parts = line.split()
        if len(parts) > 1 and parts[1] == kind and (a is None or f' a={a} ' in line + ' '):
            return i
    raise AssertionError(f'{kind} {a} not in fixture')


KEEP_FLAG = '800'
KEEP_PROMPT = '1837d675'


class Releases(unittest.TestCase):
    def test_release_and_recast(self):
        (seg,) = load('release')
        self.assertTrue(seg['intact'])
        self.assertEqual(seg['header']['lock'], 'no-pass')
        self.assertEqual([s['verdict'] for s in seg['screens']], ['release', 'release'])
        self.assertEqual([s['landing'] for s in seg['screens']], [1, 2])
        for s in seg['screens']:
            self.assertEqual(s['checks'], [])
            self.assertIn('b_to_release_ms', s)
            self.assertGreaterEqual(s['flag32_clear_ms'], 4000)
            self.assertLess(s['flag32_clear_ms'], 4200)  # first clear, not later flag 8 toggles
            self.assertEqual(s['release_minus_close_ms'], 0)
            self.assertEqual(s['screen_off_calls'], 3)
            self.assertEqual(s['mission'], 'unknown')  # no Keep prompt is not proof of free roam
        self.assertEqual((seg['unused_landings'], seg['drops'], seg['unparsed']), ([], 0, 0))

    def test_a_then_b_is_release(self):
        (s,) = screens(lines('a-then-b'))
        self.assertEqual((s['verdict'], s['a_presses']), ('release', 1))

    def test_no_lock_has_no_overlay(self):
        (s,) = screens(lines('release-nolock'))
        self.assertEqual(s['checks'], [])

    def test_release_in_damaged_segment_is_reported_with_check(self):
        ls = lines('release')
        ls.insert(3, '6000 dropped 2')
        seg, = replay.replay(ls)
        self.assertFalse(seg['intact'])
        self.assertEqual(seg['screens'][0]['verdict'], 'release')
        self.assertIn('segment-not-intact', seg['screens'][0]['checks'])

    def test_conflicting_throw_back(self):
        (s,) = screens(lines('conflicting-throw-back'))
        self.assertEqual(s['verdict'], 'release')
        self.assertIn('conflicting-throw-back', s['checks'])


class NegativeControls(unittest.TestCase):
    def test_never_stow(self):
        expect = {'task-clear': 'task-clear', 'despawn': 'entity-cleanup', 'screen-close': 'screen-closed',
                  'elapsed': 'no-outcome', 'keep-flag-only': 'keep-flag-without-game-keep'}
        for name, reason in expect.items():
            with self.subTest(name=name):
                (s,) = screens(lines(name))
                self.assertEqual(s['verdict'], 'unknown')
                self.assertIn(reason, s['reasons'])
                self.assertEqual(s['mission'], 'unknown')

    def test_other_ped(self):
        (s,) = screens(lines('other-ped'))
        self.assertEqual(s['verdict'], 'unknown')
        self.assertIn('release-for-other-ped', s['checks'])
        self.assertIn('release-seen', s['refused'])
        self.assertEqual(s['mission'], 'evidence')

    def test_duplicate_close_and_no_landing(self):
        (s,) = screens(lines('duplicate-close'))
        self.assertEqual(s['screen_off_calls'], 2)
        self.assertIn('no-fresh-landing', s['checks'])
        self.assertIsNone(s['landing'])

    def test_overflow_fails_closed(self):
        (seg,) = load('overflow')
        self.assertGreater(seg['drops'], 0)
        self.assertFalse(seg['intact'])
        self.assertIn('duplicate-release', seg['screens'][0]['checks'])

    def test_stale_overlay_detected(self):
        ls = ['E01B1 session=1 observers=10/10 lock=no-pass',
              '100 landing landing=1 screen=0 ped=- a=1 b=1',
              '5000 screen-on landing=1 screen=1 ped=- a=0 b=0',
              '5010 overlay-on landing=1 screen=1 ped=- a=0 b=0',
              '6000 screen-off landing=1 screen=1 ped=- a=0 b=0']
        (s,) = screens(ls)
        self.assertIn('stale-overlay', s['checks'])

    def test_unparsed_lines_counted(self):
        (seg,) = replay.replay(['E01B1 session=1 observers=10/10 lock=none', 'garbage',
                                '1 screen-on landing=0 screen=1 ped=- a=0 b=0'])
        self.assertEqual((seg['events'], seg['unparsed'], seg['intact']), (1, 1, False))


class StowFailsClosed(unittest.TestCase):
    """The synthetic stow is the only positive fixture. Each single mutation must refuse it."""

    def base(self):
        return lines('synthetic-stow')

    def verdicts(self, ls):
        return [s['verdict'] for s in screens(ls)]

    def test_control_is_positive(self):
        (s,) = screens(self.base())
        self.assertEqual(s['verdict'], 'stow-signal')
        self.assertEqual(s['mission'], 'evidence')
        self.assertEqual(s['refused'], [])

    def assertRefused(self, ls, reason=None):
        result = screens(ls)
        self.assertNotIn('stow-signal', [s['verdict'] for s in result])
        if reason:
            self.assertTrue(any(reason in s['refused'] for s in result), [s['refused'] for s in result])

    # The five reported mutations.
    def test_landing_removed(self):
        ls = self.base(); del ls[index(ls, 'landing')]
        self.assertRefused(ls, 'no-fresh-landing')

    def test_keep_prompt_other_ped(self):
        ls = self.base(); i = index(ls, 'prompt', KEEP_PROMPT)
        ls[i] = ls[i].replace('ped=screen-ped', 'ped=other-ped')
        self.assertRefused(ls, 'no-game-keep-prompt')

    def test_truncated_before_screen_off(self):
        ls = self.base(); ls = ls[:index(ls, 'screen-off')]
        self.assertRefused(ls, 'no-closure-after-flag')

    def test_second_session_header_before_flag(self):
        ls = self.base(); ls.insert(index(ls, 'flag', KEEP_FLAG), 'E01B1 session=8 observers=10/10 lock=none')
        self.assertRefused(ls)
        self.assertEqual(len(replay.replay(ls)), 2)

    def test_drop_before_flag(self):
        ls = self.base(); ls.insert(index(ls, 'flag', KEEP_FLAG), '6000 dropped 1')
        self.assertRefused(ls, 'segment-not-intact')

    def test_callback_after_close(self):
        ls = self.base()
        ls.append(ls.pop(index(ls, 'prompt-callback')))
        self.assertRefused(ls, 'ambiguous-stow-sequence')

    def test_duplicate_landing_record(self):
        ls = self.base()
        i = index(ls, 'landing')
        ls.insert(i, ls[i])
        self.assertRefused(ls, 'no-fresh-landing')

    def test_second_close_cannot_extend_window(self):
        ls = self.base()
        ls.insert(index(ls, 'flag', KEEP_FLAG), ls[index(ls, 'screen-off')])
        self.assertRefused(ls, 'ambiguous-stow-sequence')

    def test_screen_reopened_with_same_id(self):
        ls = self.base()
        i = index(ls, 'screen-on')
        ls.insert(i, ls[i])
        self.assertRefused(ls, 'ambiguous-screen')

    # Further single mutations.
    def test_header_missing(self):
        self.assertRefused(self.base()[1:], 'segment-not-intact')

    def test_partial_observers(self):
        ls = self.base(); ls[0] = ls[0].replace('observers=10/10', 'observers=9/10')
        self.assertRefused(ls, 'segment-not-intact')

    def test_malformed_header(self):
        ls = self.base(); ls[0] = 'E01B1 session=zz observers=10/10 lock=no-pass'
        self.assertRefused(ls, 'segment-not-intact')

    def test_unparsed_line(self):
        ls = self.base(); ls.insert(index(ls, 'flag', KEEP_FLAG), 'not a line')
        self.assertRefused(ls, 'segment-not-intact')

    def test_screen_on_removed(self):
        ls = self.base(); del ls[index(ls, 'screen-on')]
        self.assertRefused(ls, 'no-screen-on')

    def test_callback_removed(self):
        ls = self.base(); del ls[index(ls, 'prompt-callback')]
        self.assertRefused(ls, 'no-game-keep-prompt')

    def test_keep_prompt_removed(self):
        ls = self.base(); del ls[index(ls, 'prompt', KEEP_PROMPT)]
        self.assertRefused(ls, 'no-game-keep-prompt')
        self.assertEqual(screens(ls)[0]['mission'], 'unknown')

    def test_flag_before_prompt(self):
        ls = self.base(); flag = ls.pop(index(ls, 'flag', KEEP_FLAG))
        ms = int(ls[index(ls, 'prompt', KEEP_PROMPT)].split()[0]) - 1
        ls.insert(index(ls, 'prompt', KEEP_PROMPT), f'{ms} ' + flag.split(' ', 1)[1])
        self.assertRefused(ls, 'no-keep-flag-after-prompt')

    def test_flag_other_ped(self):
        ls = self.base(); i = index(ls, 'flag', KEEP_FLAG)
        ls[i] = ls[i].replace('ped=screen-ped', 'ped=other-ped')
        self.assertRefused(ls, 'no-keep-flag-after-prompt')

    def test_release_added(self):
        ls = self.base(); i = index(ls, 'flag', KEEP_FLAG)
        ls.insert(i + 1, ls[i].replace(f'a={KEEP_FLAG}', 'a=20'))
        self.assertEqual(self.verdicts(ls), ['release'])

    def test_release_other_ped_added(self):
        ls = self.base(); i = index(ls, 'flag', KEEP_FLAG)
        ls.insert(i + 1, ls[i].replace(f'a={KEEP_FLAG}', 'a=20').replace('screen-ped', 'other-ped'))
        self.assertRefused(ls, 'release-seen')

    def test_conflicting_throw_back(self):
        ls = self.base(); i = index(ls, 'prompt', '7fbdc842')
        ls.insert(i + 1, ls[i].replace('ped=screen-ped', 'ped=other-ped'))
        self.assertRefused(ls, 'throw-back-not-unique')

    def test_stale_landing(self):
        ls = self.base(); i = index(ls, 'landing')
        parts = ls[i].split(' ', 1)
        ls[i] = f'{int(parts[0]) - 20000} {parts[1]}'
        self.assertRefused(ls, 'no-fresh-landing')

    def test_landing_changes_during_screen(self):
        ls = self.base(); i = index(ls, 'flag', KEEP_FLAG)
        ls[i] = ls[i].replace('landing=1 ', 'landing=2 ')
        self.assertRefused(ls, 'landing-changed')

    def test_landing_reused_by_earlier_screen(self):
        ls = self.base(); on = index(ls, 'screen-on')
        ms = int(ls[on].split()[0]) - 10
        ls[on:on] = [f'{ms - 5} screen-on landing=1 screen=1 ped=- a=0 b=0',
                     f'{ms} screen-off landing=1 screen=1 ped=- a=0 b=0']
        for j in range(on + 2, len(ls)):
            ls[j] = ls[j].replace(' screen=1 ', ' screen=2 ')
        self.assertRefused(ls, 'no-fresh-landing')


if __name__ == '__main__':
    unittest.main()
