"""Private offline atlas from the owner's converted Xbox 1.0.2.1 files."""
import argparse
import json
import math
from pathlib import Path
import struct
from xml.etree import ElementTree

ROOT = Path(__file__).resolve().parents[2]


def identify(label, names):
    # English discovery blurbs use both singular and plural species names.
    words = label.lower().split()
    clean = ' ' + ' '.join(w.strip('.,!') for w in words) + ' '
    hits = [n for n in names if any(' '+n.lower()+suffix+' ' in clean for suffix in ('', 's'))]
    if len(hits) != 1:
        raise ValueError('missing or ambiguous fish name')
    return hits[0]


def locate(area, discovery, labels, names):
    key = struct.pack('<I', int(area.findtext('_0xACEC22BE'), 16))
    offset = discovery.find(key)
    if offset < 0 or discovery.find(key, offset+1) >= 0 or offset+92 > len(discovery):
        raise ValueError('missing, ambiguous or truncated discovery record')
    def fish(delta):
        code, = struct.unpack_from('<I', discovery, offset+delta)
        return identify(labels.get(f'0x{code:08X}', ''), names)
    name = fish(56)
    extra, = struct.unpack_from("<I", discovery, offset+88)
    if f"0x{extra:08X}" in labels and name != fish(88):
        raise ValueError('discovery labels disagree')
    shape = area.find('_0xAB0B13D9')
    def vector(tag):
        values = list(map(float, shape.findtext(tag).split(',')))
        if len(values) != 4 or not all(map(math.isfinite, values)):
            raise ValueError('invalid vector')
        return values
    low, high = vector('_0xB72C5E85'), vector('_0x1A68C028')
    radius = float(shape.findtext('_0xBB6AF9A2'))
    if low[:2] != high[:2] or low[2] >= high[2] or not 0 < radius < math.inf:
        raise ValueError('unexpected hotspot geometry')
    return name, offset, dict(x=low[0], y=low[1], radius=radius)


def atlas(shapes, discovery, labels):
    names = dict(row.split(' ', 1) for row in (ROOT/'Club/species.txt').read_text().splitlines())
    guide = {key: (spot, lure) for key, _, _, spot, lure in
             (row.split('|') for row in (ROOT/'Club/guide.txt').read_text().splitlines())}
    result, offsets = {}, []
    for area in shapes.find('_0x2FEEA5D2'):
        name, pos, point = locate(area, discovery, labels, names.values())
        if name in result:
            raise ValueError('duplicate species')
        result[name] = point
        offsets.append(pos)
    if len(result) != 35 or set(result) != set(names.values()):
        raise ValueError('incomplete atlas')
    if sorted(offsets) != [min(offsets)+256*i for i in range(35)]:
        raise ValueError('unexpected discovery layout')
    return [dict(name=name, key=k, guide=guide[k][0], lure=guide[k][1], **result[name])
            for k, name in names.items()]


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    for arg in ('shapes', 'discovery', 'labels'):
        parser.add_argument(arg, type=Path)
    args = parser.parse_args()
    rows = atlas(ElementTree.parse(args.shapes).getroot(), args.discovery.read_bytes(),
                 json.loads(args.labels.read_text(encoding='utf-8')))
    print(json.dumps(rows, indent=2, allow_nan=False))
