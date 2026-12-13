"""Find prompt and control candidates around landings. No game input or writes."""
from collections import defaultdict
from pathlib import Path
import sys


def report(lines):
    by_key = defaultdict(list)
    marks = []
    for line in lines:
        if not line.endswith("\n"):
            continue  # concurrent append
        stamp, name, first, second, result = line.split()
        ms, a, b = int(stamp), int(first), int(second)
        if name == 'landed':
            marks.append((ms, a))
        else:
            by_key[(name, a, b)].append((ms, int(result)))
    for i, (start, seq) in enumerate(marks):
        end = start + 60000
        if i+1 < len(marks):
            end = min(end, marks[i+1][0])
        yield f'Catch {seq} at {start} ms'
        for (kind, a, b), events in sorted(by_key.items()):
            near = [(ms-start, value) for ms, value in events if start-4000 <= ms < end]
            if not near:
                continue
            hits = [t for t, value in near if value and t >= 0]
            before = any(t < -500 for t, _ in near)
            if before and not hits and kind not in ('delete','enabled','visible','bind'):
                continue
            yield (f'{kind:10} {a:08X} {b:08X}  {near[0][0]:+6}..{near[-1][0]:+6} ms'
                   f'  samples={len(near)}  first_true={hits[0] if hits else "-"}')


if __name__ == '__main__':
    with Path(sys.argv[1]).open() as stream:
        for row in report(stream):
            print(row)
