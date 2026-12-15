"""F05b · Python-side checks for the comparison harness. Synthetic data only."""
from pathlib import Path
import struct
import sys
import tempfile
import unittest
import zlib

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))

import compare as C  # noqa: E402
import differential as X  # noqa: E402


def pixels(path):
    data, pos, idat = path.read_bytes(), 8, b""
    while pos < len(data):
        n, kind = struct.unpack(">I4s", data[pos:pos + 8])
        if kind == b"IDAT":
            idat += data[pos + 8:pos + 8 + n]
        pos += 12 + n
    return zlib.decompress(idat)


@unittest.skipUnless(X.TOOL.exists(), "build the native tool with test.sh first")
class Harness(unittest.TestCase):
    def test_private_outputs_stay_ignored(self):
        with tempfile.TemporaryDirectory() as d:
            with self.assertRaises(SystemExit):
                C.main(["--log", "/nonexistent.log", "--out", d])

    def test_synthetic_compare_agrees_and_recompress_keeps_pixels(self):
        out = C.ROOT / ".build" / "tension-native" / "test-compare"
        self.assertEqual(C.main(["--out", str(out), "--res", "1280x720", "--quiet"]), 0)
        sheet = out / "sheet-1280x720.png"
        self.assertTrue(sheet.exists())
        before = pixels(sheet)
        C.recompress(sheet)
        self.assertEqual(pixels(sheet), before)

    def test_rows_to_ops_marks_boundaries_unsupported(self):
        ops = X.rows_to_ops([None])
        self.assertEqual(ops[0][1].supported, False)
        self.assertEqual(X.native(ops, 0)[0].split()[1], "unsupported")


if __name__ == "__main__":
    unittest.main()
