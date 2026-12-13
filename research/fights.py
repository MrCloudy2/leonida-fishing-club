"""Summarise manually labelled fights. One first struggle per cast, including losses."""
import argparse
import csv
from collections import Counter, defaultdict
from statistics import median

FIELDS = 'cast,spot,lure,mode,response,struggle_ms,calm_ms,end_ms,outcome'.split(',')
OUTCOMES = {'landed','snap','obstruction','escape','cancel','unknown'}


def summarize(stream):
    rows = csv.DictReader(stream)
    if rows.fieldnames != FIELDS:
        raise ValueError('Expected header: ' + ','.join(FIELDS))
    seen = set()
    groups = defaultdict(list)
    for row in rows:
        try:
            if None in row or not all((row[k] or '').strip() for k in FIELDS if k!='calm_ms'):
                raise ValueError('missing or extra field')
            if row['cast'] in seen:
                raise ValueError('duplicate cast')
            seen.add(row['cast'])
            if row['outcome'] not in OUTCOMES or row['response'] not in ('pause','reel'):
                raise ValueError('invalid label')
            start, end = int(row['struggle_ms']), int(row['end_ms'])
            calm = int(row['calm_ms']) if row['calm_ms'] else None
            if not 0 <= start < end or (calm is not None and not start < calm <= end):
                raise ValueError('timestamps out of order')
            key = tuple(row[k] for k in ('spot','lure','mode','response'))
            groups[key].append((row['outcome'], None if calm is None else calm-start))
        except (ValueError,TypeError) as exc:
            raise ValueError(f'line {rows.line_num}: {exc}') from exc
    for key, group in sorted(groups.items()):
        counts = Counter(outcome for outcome,_ in group)
        delays = [delay for _,delay in group if delay is not None]
        yield dict(zip(FIELDS[1:5],key), casts=len(group), **{k:counts[k] for k in sorted(OUTCOMES)},
                   calmed=len(delays), median_calm_ms=median(delays) if delays else None)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('csv')
    args = parser.parse_args()
    with open(args.csv, newline='', encoding='utf-8-sig') as source:
        for summary in summarize(source):
            print('  '.join(f'{k}={v}' for k,v in summary.items()))
