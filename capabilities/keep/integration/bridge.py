"""E01c: replay E01b keep-trial logs with the merged replay.py and print one line per screen.

Usage: python3 bridge.py <origin> <log or folder>...    origin is "synthetic" or "live"

Every log under a fixture folder is synthetic. The origin is printed on every line, so a synthetic
stow-signal can never be mistaken for a live one downstream (evidence.lua refuses both until a live
positive control exists). The last lines name the live signal that is still missing.
"""
import importlib.util
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location('e01b_replay', os.path.join(HERE, '..', 'trial', 'replay.py'))
replay = importlib.util.module_from_spec(spec)
spec.loader.exec_module(replay)

MISSING = [
    'E01C missing stow: no live screen has a stow-signal; both VODKA captures (E01b) were releases',
    'E01C missing need: game Keep prompt 0x1837D675 with its done callback for the screen ped, then ped flag 1<<11 on, '
    'flag 32 off, then screen-off, in an intact segment (dinner mission positive control)',
    'E01C missing free-roam: no signal at all yet for a mod-held release followed by a stow; until one is verified '
    'every native keep quarantines',
]


def logs(paths):
    for p in paths:
        if os.path.isdir(p):
            for name in sorted(os.listdir(p)):
                if name.endswith('.log'):
                    yield os.path.join(p, name)
        else:
            yield p


def main(argv):
    if len(argv) < 3 or argv[1] not in ('synthetic', 'live'):
        print(__doc__)
        return 2
    origin = argv[1]
    for path in logs(argv[2:]):
        fixture = os.path.basename(path)[:-4] if path.endswith('.log') else os.path.basename(path)
        with open(path, encoding='utf-8', errors='replace') as f:
            segments = replay.replay(f)
        for seg in segments:
            for r in seg['screens']:
                print(f"E01C screen fixture={fixture} origin={origin} segment={seg['segment']} screen={r['screen']} "
                      f"landing={r['landing'] if r['landing'] is not None else '-'} verdict={r['verdict']} "
                      f"intact={int(seg['intact'])} mission={r['mission']} "
                      f"reasons={','.join(r['reasons'] + r['refused']) or '-'}")
    for line in MISSING:
        print(line)
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
