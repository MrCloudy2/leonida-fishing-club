"""E01d: replay verdicts for the fixtures written by test.cpp through the watcher path.

Usage: python3 -B test_observer.py <fixture folder>
The only positive is the synthetic mission-keep. Every mutation of it, and every negative control, must stay
unknown. Releases must stay releases. A live re-run (if present) must classify exactly as the original capture.
"""
import importlib.util
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location('e01b_replay', os.path.join(HERE, '..', 'trial', 'replay.py'))
replay = importlib.util.module_from_spec(spec)
spec.loader.exec_module(replay)

EXPECT = {
    'release': [('release', 1), ('release', 2)],
    'repeated-close': [('release', 1)],
    'mission-keep': [('stow-signal', 1)],
    'flag-without-prompt': [('unknown', 1)],
    'task-clear': [('unknown', 1)],
    'stale-landing': [('unknown', None)],
    'other-ped-keep': [('unknown', 1)],
    'callback-after-flag': [('unknown', 1)],
    'close-before-flag': [('unknown', 1)],
    'two-throw-backs': [('unknown', 1)],
    'two-keep-prompts': [('unknown', 1)],
    'lost-records': [('unknown', 1)],
    'second-close': [('unknown', 1)],
    'reload-mid-screen': [('unknown', 1)],
}


def verdicts(path):
    with open(path) as f:
        segs = replay.replay(f)
    return segs, [(s['verdict'], s['landing']) for seg in segs for s in seg['screens']]


def main(folder):
    bad = 0
    for name, want in EXPECT.items():
        segs, got = verdicts(os.path.join(folder, name + '.log'))
        if got != want:
            print(f'FAIL {name}: {got} != {want}')
            bad += 1
        assert all(seg['header'] and seg['header'].get('source') == 'watch' for seg in segs if seg['header'])
    _, lost = verdicts(os.path.join(folder, 'lost-records.log'))
    segs, _ = verdicts(os.path.join(folder, 'lost-records.log'))
    assert not segs[0]['intact'] and segs[0]['drops'] > 0
    segs, _ = verdicts(os.path.join(folder, 'reload-mid-screen.log'))
    assert len(segs) == 2 and segs[1]['unused_landings'] == [1]
    segs, _ = verdicts(os.path.join(folder, 'two-throw-backs.log'))
    assert 'conflicting-throw-back' in segs[0]['screens'][0]['checks']
    live = os.path.join(folder, 'live-rerun.log')
    if os.path.exists(live):
        _, got = verdicts(live)
        assert got == [('release', 1), ('release', 2)], got
        print('ok  live re-run classifies as the original: two releases')
    if bad:
        return 1
    print(f'ok  {len(EXPECT)} watcher fixtures classified; mission-keep is the only (synthetic) stow-signal')
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1]))
