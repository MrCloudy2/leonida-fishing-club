import io
import unittest
from pathlib import Path
from fights import summarize

class Fights(unittest.TestCase):
    data = Path(__file__).with_name('example.csv').read_text()
    def test_interrupted_fights(self):
        pause, reel = summarize(io.StringIO(self.data))
        self.assertEqual((pause['obstruction'], pause['snap'], pause['calmed'], pause['median_calm_ms']), (1,0,1,1500))
        self.assertEqual((reel['snap'],reel['escape'],reel['casts']), (1,1,2))
    def test_invalid(self):
        for bad in ('demo-2','demo-1','demo-3'):
            with self.assertRaises(ValueError):
                list(summarize(io.StringIO(self.data+bad+',pier,s,hold,pause,1,2,3,snap\n')))
        for bad in ('3500,2500','1000,-2','1000,9999'):
            with self.assertRaises(ValueError):
                list(summarize(io.StringIO(self.data.replace('1000,2500',bad))))
    def test_no_recovery_observed(self):
        row, = summarize(io.StringIO(self.data.splitlines()[0]+'\nx,pier,s,hold,pause,100,,600,unknown'))
        self.assertIsNone(row['median_calm_ms'])
        self.assertEqual(row['unknown'],1)
