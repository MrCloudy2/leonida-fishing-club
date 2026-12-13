import csv
from pathlib import Path
base=Path(__file__).resolve().parent
research=base.parent/'larp-debug'/'research'
with (research/'fish-models.csv').open() as f:
    models={r['DiscoverableName']:r['ViceHookKey'][2:] for r in csv.DictReader(f)}
with (research/'club.csv').open() as f:
    rows=[(models['discoverable_name_'+r['discovery_suffix']],r['species']) for r in csv.DictReader(f)]
assert len(set(k for k,_ in rows))==len(rows)==35
(base/'Club'/'species.txt').write_text(''.join(f'{k} {name}\n' for k,name in rows))
