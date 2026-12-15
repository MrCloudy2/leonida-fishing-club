"""E01b replay: classify each catch screen in a keep-trial.log without inferring a stow.

Usage: python3 replay.py keep-trial.log [--json]

Each screen runs from its screen-on to the next screen-on. The verdicts are:

- release: the screen's ped asked for the release (flag 32 on). B is reported when a B press preceded it.
- stow-signal: the dinner-mission Keep flag (1<<11 on) for the screen's ped, on a screen where the game's
  own script offered the Keep action, and no release. This is the only positive stow verdict. The trial
  never creates a Keep prompt, so a Keep prompt in the log is the game's.
- unknown: anything else, including a task clear, entity clean-up, a screen close or a quiet timeout.
  Elapsed time and a missing release never count as a stow.

Checks flag a stale overlay, more than one release per screen, a release for another ped, a screen
without a fresh landing and drops in the ring. Repeated screen-off calls are vanilla (twice on the
release frame and once at control return on VODKA 0.7.5) and are only counted. Control return is the
first clear of flag 32 after the release.
"""
import json
import re
import sys

LINE = re.compile(r'^(\d+) ([a-z-]+) landing=(\d+) screen=(\d+) ped=(\S+) a=([0-9a-f]+) b=([0-9a-f]+)$')
THROW_BACK, KEEP_ACTION = 0x7FBDC842, 0x1837D675
RELEASE, MISSION_KEEP = 32, 1 << 11
LANDING_TO_SCREEN_MS = 15000


def parse(lines):
    header, events, drops, bad = None, [], 0, 0
    for raw in lines:
        raw = raw.rstrip('\n')
        if not raw:
            continue
        if raw.startswith('E01B1 '):
            header = dict(kv.split('=', 1) for kv in raw.split()[1:] if '=' in kv)
            continue
        m = LINE.match(raw)
        if m:
            ms, kind, landing, screen, ped, a, b = m.groups()
            events.append({'ms': int(ms), 'kind': kind, 'landing': int(landing), 'screen': int(screen),
                           'ped': ped, 'a': int(a, 16), 'b': int(b, 16)})
            continue
        parts = raw.split()
        if len(parts) == 3 and parts[1] == 'dropped' and parts[2].isdigit():
            drops += int(parts[2])
            continue
        bad += 1
    return header, events, drops, bad


def classify(events):
    screens, order = {}, []
    landings = {}
    for e in events:
        if e['kind'] == 'landing':
            landings[e['a']] = e['ms']
        if e['screen'] == 0:
            continue
        s = screens.get(e['screen'])
        if s is None:
            s = screens[e['screen']] = {'screen': e['screen'], 'events': [], 'landing': e['landing']}
            order.append(e['screen'])
        s['events'].append(e)
    results, used = [], set()
    for n in order:
        s = screens[n]
        ev = s['events']
        on = next((e for e in ev if e['kind'] == 'screen-on'), None)
        offs = [e for e in ev if e['kind'] == 'screen-off']
        off = offs[0] if offs else None
        throw_back = any(e['kind'] == 'prompt' and e['a'] == THROW_BACK for e in ev)
        keep_offered = any(e['kind'] == 'prompt' and e['a'] == KEEP_ACTION for e in ev)
        releases = [e for e in ev if e['kind'] == 'flag' and e['a'] == RELEASE and e['b'] == 1 and e['ped'] == 'screen-ped']
        other_releases = [e for e in ev if e['kind'] == 'flag' and e['a'] == RELEASE and e['b'] == 1 and e['ped'] != 'screen-ped']
        keeps = [e for e in ev if e['kind'] == 'flag' and e['a'] == MISSION_KEEP and e['b'] == 1 and e['ped'] == 'screen-ped']
        b_down = [e for e in ev if e['kind'] == 'pad-down' and e['a'] == 0xB]
        a_down = [e for e in ev if e['kind'] == 'pad-down' and e['a'] == 0xA]
        returns = [e for e in ev if e['kind'] == 'flag' and e['a'] in (8, 16, 32) and e['b'] == 0 and e['ped'] == 'screen-ped']
        landing = s['landing']
        landed_at = landings.get(landing)
        bound = bool(on and landed_at is not None and landing not in used and 0 <= on['ms'] - landed_at <= LANDING_TO_SCREEN_MS)
        if bound:
            used.add(landing)
        if releases:
            verdict = 'release'
        elif keeps and keep_offered:
            verdict = 'stow-signal'
        else:
            verdict = 'unknown'
        reasons = []
        if verdict == 'unknown':
            if any(e['kind'] == 'task-clear' and e['ped'] == 'screen-ped' for e in ev):
                reasons.append('task-clear')
            if any(e['kind'] in ('entity-delete', 'entity-unneeded') for e in ev):
                reasons.append('entity-cleanup')
            if keeps and not keep_offered:
                reasons.append('keep-flag-without-game-keep')
            if off:
                reasons.append('screen-closed')
            if not reasons:
                reasons.append('no-outcome')
        checks = []
        if len(releases) > 1:
            checks.append('duplicate-release')
        if other_releases:
            checks.append('release-for-other-ped')
        if off:
            later_overlay = [e for e in ev if e['kind'] == 'overlay-on' and e['ms'] > off['ms']]
            overlay_off = [e for e in ev if e['kind'] == 'overlay-off']
            shown = any(e['kind'] == 'overlay-on' for e in ev)
            if later_overlay or (shown and not overlay_off):
                checks.append('stale-overlay')
        if not bound:
            checks.append('no-fresh-landing')
        r = {'screen': n, 'landing': landing if bound else None, 'verdict': verdict, 'reasons': reasons,
             'checks': checks, 'throw_back': throw_back, 'game_keep_offered': keep_offered,
             'mission': keep_offered, 'a_presses': len(a_down), 'screen_off_calls': len(offs)}
        if on and off:
            r['screen_ms'] = off['ms'] - on['ms']
        if releases and on:
            r['release_after_open_ms'] = releases[0]['ms'] - on['ms']
            prior_b = [e for e in b_down if e['ms'] <= releases[0]['ms']]
            if prior_b:
                r['b_to_release_ms'] = releases[0]['ms'] - prior_b[-1]['ms']
            if off:
                r['release_minus_close_ms'] = releases[0]['ms'] - off['ms']
            cleared = [e for e in returns if e['a'] == RELEASE and e['ms'] > releases[0]['ms']]
            if cleared:
                r['control_return_ms'] = cleared[0]['ms'] - releases[0]['ms']
        results.append(r)
    unused = sorted(k for k in landings if k not in used)
    return results, unused


def main(argv):
    if len(argv) < 2:
        print(__doc__)
        return 2
    with open(argv[1], encoding='utf-8', errors='replace') as f:
        header, events, drops, bad = parse(f)
    results, unused = classify(events)
    out = {'header': header, 'events': len(events), 'drops': drops, 'unparsed': bad,
           'screens': results, 'unused_landings': unused}
    if '--json' in argv:
        print(json.dumps(out, indent=1))
    else:
        print('observers', (header or {}).get('observers'), 'lock', (header or {}).get('lock'),
              'events', len(events), 'drops', drops, 'unparsed', bad)
        for r in results:
            extra = ' '.join(f'{k}={r[k]}' for k in ('screen_ms', 'release_after_open_ms', 'b_to_release_ms',
                                                    'release_minus_close_ms', 'control_return_ms') if k in r)
            print(f"screen {r['screen']} landing {r['landing']} {r['verdict']} {','.join(r['reasons'])} "
                  f"checks={','.join(r['checks']) or 'ok'} mission={r['mission']} {extra}")
        print('unused landings', unused)
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
