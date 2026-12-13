import unittest
from prompts import report


class PromptTests(unittest.TestCase):
    def test_group_by_time_not_file_order(self):
        rows = list(report("""5000 landed 1 0 0
2000 pressed 17 0 0
4990 just 23 0 0
9450 just 23 0 1
15000 landed 2 0 0
24000 just 32 0 1
24010 just""".splitlines(True)))
        self.assertEqual(len(rows), 4)
        self.assertIn('first_true=4450', rows[1])
        self.assertIn('first_true=9000', rows[3])
