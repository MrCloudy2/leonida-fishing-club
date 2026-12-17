"""E01b replay: classify each catch screen in a keep-trial.log without inferring a stow.

Usage: python3 replay.py keep-trial.log [--json]

The log is split strictly into segments, one per `E01B1` header (one game session each). Screens are
numbered per segment and never span segments. Lines before the first header form a segment without a
header. A segment is *intact* only with a valid header (session, observers N/N with the expected count),
no ring drops and no unparsed lines.

Verdicts per screen (from its screen-on to the next screen-on in the same segment):

- release: flag 32 on for the screen's ped. Releasing is the vanilla path, so this verdict is reported
  even in a damaged segment, with the integrity problems listed under checks.
- stow-signal: the only positive stow verdict. It fails closed: every condition below must hold, or the
  screen is unknown with the failed conditions listed under refused.
    1. the segment is intact;
    2. the screen opened in this segment, bound to a fresh landing of this segment (landing seen at most
       15 s before, not used by another screen, the same landing on every event of the screen);
    3. exactly one Throw Back prompt bound the screen ped, and no Throw Back for another ped;
    4. the game made a Keep action prompt for the screen ped, with its done callback, before the flag;
    5. the dinner-mission Keep flag (1<<11) turned on for the screen ped after that prompt;
    6. the screen closed (screen-off) at or after the flag, so the log is not truncated;
    7. no release for any ped and no Keep flag for another ped on the screen.
- unknown: anything else. Elapsed time, a missing release, a task clear, entity clean-up and a screen
  close never count as a stow.

Mission status is "evidence" when the game offered its Keep prompt and "unknown" otherwise. A missing
Keep prompt never proves free roam.

flag32_clear_ms, the first clear of flag 32 after the release, is a proxy for control return; the rod
prompts were seen on the same frame in the live sessions but control itself is not observed.
Repeated screen-off calls are vanilla (three per release on VODKA 0.7.5) and are only counted.
"""
import json
import re
import sys

LINE = re.compile(r'^(\d+) ([a-z-]+) landing=(\d+) screen=(\d+) ped=(\S+) a=([0-9a-f]+) b=([0-9a-f]+)$')
# source=watch: the E01d nativeWatch observer (same natives, same line format). Old logs have no source.
HEADER = re.compile(r'^E01B1 session=([0-9a-f]+) observers=(\d+)/(\d+) lock=(no-pass|full|none)( source=watch)?$')
DROPPED = re.compile(r'^(\d+) dropped (\d+)$')
THROW_BACK, KEEP_ACTION = 0x7FBDC842, 0x1837D675
RELEASE, MISSION_KEEP = 32, 1 << 11
EXPECTED_OBSERVERS = 10
LANDING_TO_SCREEN_MS = 15000


def new_segment(header=None, header_ok=False):
    return {'header': header, 'header_ok': header_ok, 'events': [], 'drops': 0, 'unparsed': 0}


def parse_segments(lines):
    segments = [new_segment()]
    for raw in lines:
        raw = raw.rstrip('\n')
        if not raw:
            continue
        if raw.startswith('E01B1'):
            m = HEADER.match(raw)
            header = dict(kv.split('=', 1) for kv in raw.split()[1:] if '=' in kv)
            ok = bool(m) and int(m.group(2)) == int(m.group(3)) == EXPECTED_OBSERVERS
            segments.append(new_segment(header, ok))
            continue
        seg = segments[-1]
        m = LINE.match(raw)
        if m:
            ms, kind, landing, screen, ped, a, b = m.groups()
            seg['events'].append({'ms': int(ms), 'kind': kind, 'landing': int(landing), 'screen': int(screen),
                                  'ped': ped, 'a': int(a, 16), 'b': int(b, 16)})
            continue
        d = DROPPED.match(raw)
        if d:
            seg['drops'] += int(d.group(2))
            continue
        seg['unparsed'] += 1
    if not segments[0]['events'] and not segments[0]['drops'] and not segments[0]['unparsed']:
        segments.pop(0)
    for seg in segments:
        seg['intact'] = bool(seg['header_ok'] and not seg['drops'] and not seg['unparsed'])
    return segments


def classify_segment(seg):
    events = seg['events']
    screens, order, landings = {}, [], {}
    positions = {id(e): i for i, e in enumerate(events)}
    for e in events:
        if e['kind'] == 'landing':
            landings.setdefault(e['a'], []).append(e)
        if e['screen'] == 0:
            continue
        s = screens.get(e['screen'])
        if s is None:
            s = screens[e['screen']] = {'events': []}
            order.append(e['screen'])
        s['events'].append(e)
    results, used = [], set()
    for n in order:
        ev = screens[n]['events']
        on = ev[0] if ev[0]['kind'] == 'screen-on' else None
        landing = ev[0]['landing']
        matches = landings.get(landing, [])
        fresh = bool(on and landing and len(matches) == 1 and landing not in used
                     and matches[0]['landing'] == landing
                     and positions[id(matches[0])] < positions[id(on)]
                     and 0 <= on['ms'] - matches[0]['ms'] <= LANDING_TO_SCREEN_MS)
        if fresh:
            used.add(landing)
        offs = [e for e in ev if e['kind'] == 'screen-off']
        flags = [e for e in ev if e['kind'] == 'flag']
        throw_backs = [e for e in ev if e['kind'] == 'prompt' and e['a'] == THROW_BACK]
        keep_prompts = [e for e in ev if e['kind'] == 'prompt' and e['a'] == KEEP_ACTION]
        callbacks = {e['b'] for e in ev if e['kind'] == 'prompt-callback'}
        releases = [e for e in flags if e['a'] == RELEASE and e['b'] == 1 and e['ped'] == 'screen-ped']
        other_releases = [e for e in flags if e['a'] == RELEASE and e['b'] == 1 and e['ped'] != 'screen-ped']
        keeps = [e for e in flags if e['a'] == MISSION_KEEP and e['b'] == 1 and e['ped'] == 'screen-ped']
        other_keeps = [e for e in flags if e['a'] == MISSION_KEEP and e['b'] == 1 and e['ped'] != 'screen-ped']
        b_down = [e for e in ev if e['kind'] == 'pad-down' and e['a'] == 0xB]
        a_down = [e for e in ev if e['kind'] == 'pad-down' and e['a'] == 0xA]

        # Events up to the closure (or the end) must all carry the screen's landing.
        # A second close cannot extend the decision window. Preserve order on tied ticks.
        span = ev[:ev.index(offs[0]) + 1] if offs else ev
        landing_consistent = all(e['landing'] == landing for e in span)

        refused = []
        if not seg['intact']:
            refused.append('segment-not-intact')
        if not on:
            refused.append('no-screen-on')
        if not fresh:
            refused.append('no-fresh-landing')
        if not landing_consistent:
            refused.append('landing-changed')
        bound = [e for e in throw_backs if e['ped'] == 'screen-ped']
        if len(bound) != 1 or len(throw_backs) != 1:
            refused.append('throw-back-not-unique')
        keep = next((p for p in keep_prompts if p['ped'] == 'screen-ped' and p['b'] in callbacks), None)
        if keep is None:
            refused.append('no-game-keep-prompt')
        if any(p['ped'] != 'screen-ped' for p in keep_prompts):
            refused.append('keep-prompt-other-ped')
        flag = next((k for k in keeps if keep is not None and k['ms'] >= keep['ms']), None)
        if flag is None:
            refused.append('no-keep-flag-after-prompt')
        if flag is None or not any(o['ms'] >= flag['ms'] for o in offs):
            refused.append('no-closure-after-flag')
        if sum(e['kind'] == 'screen-on' for e in ev) != 1:
            refused.append('ambiguous-screen')
        if keep and flag and offs and bound:
            chain = [bound[0], keep, flag, offs[0]]
            callbacks_in_order = [e for e in span if e['kind'] == 'prompt-callback'
                                  and e['b'] == keep['b'] and keep['b']
                                  and positions[id(keep)] < positions[id(e)] < positions[id(flag)]
                                  and keep['ms'] <= e['ms'] <= flag['ms']]
            if (len(keep_prompts) != 1 or len(keeps) != 1 or not callbacks_in_order
                    or any(positions[id(a)] >= positions[id(b)] for a, b in zip(chain, chain[1:]))
                    or any(a['ms'] > b['ms'] for a, b in zip(span, span[1:]))):
                refused.append('ambiguous-stow-sequence')
        if releases or other_releases:
            refused.append('release-seen')
        if other_keeps:
            refused.append('keep-flag-other-ped')

        if releases:
            verdict = 'release'
        elif not refused:
            verdict = 'stow-signal'
        else:
            verdict = 'unknown'
        reasons = []
        if verdict == 'unknown':
            if any(e['kind'] == 'task-clear' and e['ped'] == 'screen-ped' for e in ev):
                reasons.append('task-clear')
            if any(e['kind'] in ('entity-delete', 'entity-unneeded') for e in ev):
                reasons.append('entity-cleanup')
            if keeps and keep is None:
                reasons.append('keep-flag-without-game-keep')
            if offs:
                reasons.append('screen-closed')
            if not reasons:
                reasons.append('no-outcome')
        checks = []
        if not seg['intact']:
            checks.append('segment-not-intact')
        if len(releases) > 1:
            checks.append('duplicate-release')
        if other_releases:
            checks.append('release-for-other-ped')
        if len(throw_backs) > 1:
            checks.append('conflicting-throw-back' if any(t['ped'] != 'screen-ped' for t in throw_backs)
                          else 'repeated-throw-back')
        if offs:
            shown = [e for e in ev if e['kind'] == 'overlay-on']
            later = [e for e in shown if e['ms'] > offs[0]['ms']]
            if later or (shown and not any(e['kind'] == 'overlay-off' for e in ev)):
                checks.append('stale-overlay')
        if not fresh:
            checks.append('no-fresh-landing')
        if not landing_consistent:
            checks.append('landing-changed')
        r = {'screen': n, 'landing': landing if fresh else None, 'verdict': verdict, 'reasons': reasons,
             'refused': [] if verdict == 'stow-signal' else refused, 'checks': checks,
             'throw_back': bool(throw_backs), 'game_keep_offered': bool(keep_prompts),
             'mission': 'evidence' if keep_prompts else 'unknown',
             'a_presses': len(a_down), 'screen_off_calls': len(offs)}
        if on and offs:
            r['screen_ms'] = offs[0]['ms'] - on['ms']
        if releases and on:
            rel = releases[0]
            r['release_after_open_ms'] = rel['ms'] - on['ms']
            prior_b = [e for e in b_down if e['ms'] <= rel['ms']]
            if prior_b:
                r['b_to_release_ms'] = rel['ms'] - prior_b[-1]['ms']
            if offs:
                r['release_minus_close_ms'] = rel['ms'] - offs[0]['ms']
            cleared = [e for e in flags if e['a'] == RELEASE and e['b'] == 0 and e['ped'] == 'screen-ped'
                       and e['ms'] > rel['ms']]
            if cleared:
                r['flag32_clear_ms'] = cleared[0]['ms'] - rel['ms']  # proxy for control return
        results.append(r)
    unused = sorted(k for k in landings if k not in used)
    return results, unused


def replay(lines):
    out = []
    for i, seg in enumerate(parse_segments(lines)):
        screens, unused = classify_segment(seg)
        for s in screens:
            s['segment'] = i
        out.append({'segment': i, 'header': seg['header'], 'intact': seg['intact'], 'events': len(seg['events']),
                    'drops': seg['drops'], 'unparsed': seg['unparsed'], 'screens': screens,
                    'unused_landings': unused})
    return out


def main(argv):
    if len(argv) < 2:
        print(__doc__)
        return 2
    with open(argv[1], encoding='utf-8', errors='replace') as f:
        segments = replay(f)
    if '--json' in argv:
        print(json.dumps(segments, indent=1))
        return 0
    for seg in segments:
        h = seg['header'] or {}
        print(f"segment {seg['segment']} intact={seg['intact']} observers {h.get('observers')} lock {h.get('lock')} "
              f"events {seg['events']} drops {seg['drops']} unparsed {seg['unparsed']}")
        for r in seg['screens']:
            extra = ' '.join(f'{k}={r[k]}' for k in ('screen_ms', 'release_after_open_ms', 'b_to_release_ms',
                                                    'release_minus_close_ms', 'flag32_clear_ms') if k in r)
            print(f"  screen {r['screen']} landing {r['landing']} {r['verdict']} {','.join(r['reasons'])} "
                  f"checks={','.join(r['checks']) or 'ok'} mission={r['mission']} {extra}")
        print('  unused landings', seg['unused_landings'])
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
