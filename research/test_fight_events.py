"""Frame-sampled synthetic events, independent of the private F04b log."""
from copy import deepcopy
from io import StringIO
import json
from pathlib import Path
import unittest

from fight_events import export, f04b, normalize
from fights import summarize


def examples():
    return [json.loads(line) for line in Path(__file__).with_name("fight-example.jsonl").read_text().splitlines()]


def scenario(ending="landed", *actions):
    cast = examples()[0]
    cast["cast"] = ending
    cast["events"] = cast["events"][:4] + list(actions) + [[4123, "end", ending]]
    return cast


def sampled(cast, fps):
    copy = deepcopy(cast)
    for event in copy["events"]:
        frame = (event[0] * fps + 999) // 1000
        event[0] = round(frame * 1000 / fps)
    return copy


def recording(*records):
    for record in records:
        if isinstance(record, str):
            yield "F04b " + record
        else:
            ms, timer, epoch, mode, phase, rod = record
            yield f"F04b row {ms},{timer},{epoch},{mode},{phase},1,{rod},1,0.5,0.5,0.75,10,20000"


def timing_cases():
    return (examples() + [scenario(end) for end in ("snap", "escape", "interrupted", "loss")]
            + [scenario("landed", [3307, "reel", "off"], [3621, "calm", ""]),
               scenario("landed", [1200, "reel", "off"], [1521, "reel", "on"])])


class FightEvents(unittest.TestCase):
    def test_frame_rates(self):
        for cast in timing_cases():
            expected, audit = normalize(cast)
            for fps in (20, 30, 60):
                with self.subTest(fps=fps, case=cast["cast"]):
                    row, record = normalize(sampled(cast, fps))
                    self.assertEqual(audit["exclusions"], record["exclusions"])
                    for a, b in zip(audit["events"], record["events"], strict=True):
                        self.assertEqual(a[1:], b[1:])
                        self.assertLessEqual(abs(a[0] - b[0]), 1000 / fps)
                    for a, b in zip(audit["bursts"], record["bursts"], strict=True):
                        self.assertEqual(a["response"], b["response"])
                        self.assertEqual(a["steering_known"], b["steering_known"])
                        if a["calm_ms"] is not None:
                            delay = a["calm_ms"] - a["struggle_ms"]
                            observed = b["calm_ms"] - b["struggle_ms"]
                            self.assertLessEqual(abs(observed - delay), 1000 / fps)
                    if expected:
                        for k, v in expected.items():
                            if k.endswith("_ms") and v is not None:
                                self.assertLessEqual(abs(v - row[k]), 1000 / fps)
                            else:
                                self.assertEqual(v, row[k])
                    else:
                        self.assertIsNone(row)

    def test_csv_and_audit(self):
        output, audit = StringIO(), StringIO()
        stats = export(examples(), output, audit)
        self.assertEqual((stats["eligible"], stats["excluded"], stats["reasons"]["no-bite"]), (2, 1, 1))
        output.seek(0)
        pause, reel = summarize(output)
        self.assertEqual((pause["landed"], pause["median_calm_ms"]), (1, 1218))
        self.assertEqual((reel["obstruction"], reel["calmed"]), (1, 0))
        first, second, _ = map(json.loads, audit.getvalue().splitlines())
        self.assertEqual([b["response"] for b in first["bursts"]], ["pause", "reel"])
        self.assertIn([1907, "boat", ""], second["events"])
        self.assertIn([1399, "steer", "right"], second["events"])
        self.assertEqual(first["source"], "synthetic")

    def test_endings(self):
        for end in ("snap", "escape", "cancel", "loss", "landed"):
            row, _ = normalize(scenario(end))
            self.assertEqual(row["outcome"], "unknown" if end == "loss" else end)
            self.assertIsNone(row["calm_ms"])
        row, _ = normalize(scenario("snap", [1300, "boat", ""]))
        self.assertEqual(row["outcome"], "snap")
        self.assertIsNone(normalize(scenario("interrupted"))[0])

    def test_no_inference(self):
        for missing in ("bite", "reel", "steer", "struggle", "end"):
            cast = scenario("landed", [1542, "direction", "idle"], [1837, "rod-bit3", True])
            cast["events"] = [ev for ev in cast["events"] if ev[1] != missing]
            row, record = normalize(cast)
            self.assertIsNone(row)
            self.assertIn("missing-" + ("steering" if missing == "steer" else missing), record["exclusions"])

    def test_reject_uncertain_or_inconsistent(self):
        for event in (["bad", "reel", "off"], [1020], [1100, "gap", [200, 30]], [1150, "steer", "unknown"],
                      [1200, "reel", "unknown"], [1013, "calm", ""], [1804, "struggle", ""],
                      [1500, "reel", "off"], [1571, "bite", ""], [1600, "unknown", ""],
                      [901, "reel", "off"], [4200, "boat", ""]):
            self.assertIsNone(normalize(scenario("landed", event))[0])
        self.assertIsNone(normalize(scenario("landed", [1100, "reel", "off"], [1200, "reel", "on"]))[0])
        self.assertIsNone(normalize(dict(scenario(), source="unverified"))[0])
        self.assertIsNone(normalize(dict(scenario(), spot=""))[0])
        with self.assertRaises(ValueError):
            export([scenario(), scenario()], StringIO(), StringIO())

    def test_manual_window(self):
        for delay, expected in ((0, "pause"), (250, "pause"), (251, None), (2000, "reel")):
            cast = scenario("landed", [1013 + delay, "reel", "off"])
            cast["source"] = "manual"
            row, _ = normalize(cast)
            self.assertEqual(row and row["response"], expected)
        cast = scenario("landed", [1013, "reel", "off"], [1100, "calm", ""], [1100, "reel", "on"])
        self.assertEqual(normalize(cast)[0]["response"], "pause")

    def test_recorded_directions_do_not_label_actions(self):
        casts = list(f04b(recording((0, 0, 1, 1, 8, 0), (1600, 34, 1, 1, 4, 0),
                                    (1700, 134, 1, 1, 8, 0), (1750, 184, 1, 1, 9, 8),
                                    (1800, 234, 1, 1, 9, 0), (1850, 284, 1, 1, 9, 8),
                                    (1900, 334, 1, 1, 11, 0))))
        first, second = casts
        self.assertIn([1600, "gap", [1600, 34]], first["events"])
        self.assertIn("no-observed-hook", normalize(first)[1]["exclusions"])
        self.assertIn([50, "direction", "inward"], second["events"])
        self.assertEqual([v for t, k, v in second["events"] if k == "rod-bit3"], [True, False, True])
        row, record = normalize(second)
        self.assertIsNone(row)
        self.assertFalse(record["bursts"])
        self.assertIn("missing-end", record["exclusions"])

    def test_recording_boundaries(self):
        a = (100, 100, 1, 0, 9, 0)
        for change in ("fault", "row corrupted", "start", (110, 110, 2, 0, 9, 0),
                       (110, 110, 1, 1, 9, 0), (50, 50, 1, 0, 9, 0)):
            segments = list(f04b(recording(a, change, (150, 150, 1, 0, 9, 2))))
            self.assertGreaterEqual(len(segments), 2)
            self.assertEqual(segments[0]["events"][-1][2], "interruption")
            self.assertIn(("direction", "break-bit"), [(k, v) for _, k, v in segments[-1]["events"]])
            self.assertEqual(segments[-1]["events"][-1][2], "eof")
            for segment in segments:
                self.assertIn("interrupted", normalize(segment)[1]["exclusions"])
