import struct
import unittest
from xml.etree import ElementTree as ET

from .atlas import locate


class HotspotTest(unittest.TestCase):
    def setUp(self):
        self.shape = ET.fromstring("""<Item><_0xACEC22BE>0x12345678</_0xACEC22BE>
            <_0xAB0B13D9><_0xB72C5E85>1,2,-3,1</_0xB72C5E85>
            <_0x1A68C028>1,2,4,1</_0x1A68C028><_0xBB6AF9A2>23</_0xBB6AF9A2></_0xAB0B13D9></Item>""")
        self.raw = bytearray(256)
        for offset, value in [(0, 0x12345678), (56, 1), (88, 2)]:
            struct.pack_into('<I', self.raw, offset, value)
        self.labels = {'0x00000001': 'Try bluegills, offshore.'}

    def read(self):
        return locate(self.shape, self.raw, self.labels, ['Bluegill', 'Permit'])

    def test_primary(self):
        self.assertEqual(self.read(), ('Bluegill', 0, dict(x=1, y=2, radius=23)))

    def test_conflict(self):
        self.labels['0x00000002'] = 'Permit'
        with self.assertRaises(ValueError):
            self.read()

    def test_duplicate(self):
        self.raw *= 2
        with self.assertRaises(ValueError):
            self.read()

    def test_unknown(self):
        self.labels.clear()
        with self.assertRaises(ValueError):
            self.read()

    def test_geometry(self):
        self.shape.find('.//_0xBB6AF9A2').text = 'nan'
        with self.assertRaises(ValueError):
            self.read()
