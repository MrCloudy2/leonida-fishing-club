"""Build the private, standalone trip simulator from the local planning exports."""
import base64
import json
from pathlib import Path

here = Path(__file__).resolve().parent
root = here.parents[1]
private = root / 'captures/c02'
rows = json.loads((private/'atlas.json').read_text())
guide = {r[0]:r for line in (root/'Club/guide.txt').read_text().splitlines() if (r:=line.split('|'))}
for fish in rows:
    entry = guide[fish['key']]
    fish.update(tier=int(entry[1]), value=int(entry[2])*5)
sites = json.loads((private/'shop-candidates-v1.json').read_text())['sites']
def encode(items):
    return json.dumps(items).replace('<', r'\u003c')
page = (here/'trip.html').read_text().replace('FISHDATA', encode(rows)).replace('SITEDATA', encode(sites))
image = base64.b64encode((private/'mini.webp').read_bytes()).decode()
(private/'First-trip.html').write_text(page.replace('IMAGEHERE', image))
