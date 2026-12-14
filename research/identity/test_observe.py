from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
import signal

from observe import compare, snapshot, watch


class Identity(unittest.TestCase):
    def setUp(self):
        temp = TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)

    def make(self, step, slot, content):
        path = self.root / str(step) / f"SARC{slot:04}~example" / "v1"
        path.mkdir(parents=True)
        (path / "0").write_bytes(content)
        return path

    def test_return_and_copy(self):
        first = b"ASAV" + bytes(400)
        for i, body in enumerate([first, first, first+b"later", first]):
            self.make(i, 0, body)
        self.make(1, 1, first)
        rows = list(compare(self.root / str(i) for i in range(4)))
        self.assertEqual(rows, [(0, 0, "C1", 0, 0, "first", "P1", 1),
                                (1, 0, "C1", 0, 0, "same", "P1", 1),
                                (1, 1, "C1", 0, 0, "first", "P1", 1),
                                (2, 0, "C2", 0, 0, "changed", "P1", 1),
                                (2, 1, "unknown"),
                                (3, 0, "C1", 0, 0, "return", "P1", 1),
                                (3, 1, "unknown")])

    def test_missing_and_incomplete(self):
        self.assertEqual(snapshot(self.root), {})
        self.make(1, 0, b"ASAV")
        p = self.make(1, 1, b"ASAV"+bytes(400))
        (p.parent / "v2").mkdir()
        self.assertEqual(snapshot(self.root), {0: None, 1: None})
        self.make(2, 1, b"")
        with self.assertRaises(ValueError):
            snapshot(self.root)

    def test_real_directory_events(self):
        p = self.make(0, 0, b"example")
        (p / "1").write_bytes(b"menu")
        def timeout(*_):
            self.fail("missing directory event")
        self.addCleanup(signal.signal, signal.SIGALRM, signal.signal(signal.SIGALRM, timeout))
        signal.alarm(5)
        self.addCleanup(signal.alarm, 0)
        stream = watch(self.root)
        self.addCleanup(stream.close)
        self.assertEqual(next(stream), ("ready", "-"))
        (p / "1").read_bytes()
        (p / "0").read_bytes()
        temp = p.parent / "v2.new"
        temp.mkdir()
        (temp / "0").write_bytes(b"later")
        temp.rename(p.parent / "v2")
        self.assertEqual(next(stream), ("header", 0))
        self.assertEqual(next(stream), ("payload", 0))
        self.assertEqual(next(stream), ("destination", 0))
        (p.parent / "v2" / "0").read_bytes()
        self.assertEqual(next(stream), ("payload", 0))
