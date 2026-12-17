"""Read-only preflight of the ASI's guards on an Xbox PE or translated image."""
import re
import struct
import sys
from pathlib import Path

source = Path(__file__).with_name("plugin.cpp").read_text()
offsets = dict(re.findall(r"(\w+)=(0x[0-9a-f]+)", source))
checks = re.findall(r'check\((\w+),"((?:\\x[0-9a-f]{2})+)"\)', source)
assert len(checks) == 5
if not sys.argv[1:]:
    raise SystemExit("usage: check.py IMAGE [CACHE_IMAGE ...]")
for filename in sys.argv[1:]:
    with open(filename, "rb") as image:
        header = image.read(8192)
        pe, = struct.unpack_from("<I", header, 60)
        count, stamp = struct.unpack_from("<HI", header, pe + 6)
        start = pe + 24 + struct.unpack_from("<H", header, pe + 20)[0]
        sections = [struct.unpack_from("<III", header, start + i * 40 + 12) for i in range(count)]
        for key, signature in checks:
            rva = int(offsets.get(key, key), 16)
            expected = bytes.fromhex(signature.replace("\\x", ""))
            image.seek(next(p + rva - a for a, size, p in sections if a <= rva < a + size))
            if image.read(len(expected)) != expected:
                raise SystemExit("page guard mismatch at " + key)
        print(stamp, "matched", len(checks), "native page guards")
