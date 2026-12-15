"""Synthetic regression tests for the F04c input-response replay. No private captures."""
import math
import unittest

import response as R

STEP = 50


def f02(t, *, phase=9, mode=1, epoch=3, active=0, flags=0, value=0.0, line=20.0, rod=8,
        buttons=0, rx=0, ry=0, ms=None):
    ms = t + 10_000 if ms is None else ms
    return (f"[00:00:00.000] F02 row {ms},{t},{epoch},{mode},{phase},{flags},{rod},{active},{value},"
            f"{abs(value)},{line},0,0.2,0,{buttons},0,0,0,0,{rx},{ry}")


def f04b(t, *, phase=9, mode=0, epoch=5, active=0, flags=0, value=0.0, line=20.0, rod=8, stick=0):
    return (f"[00:00:00.000] F04b row {t + 10_000},{t},{epoch},{mode},{phase},{flags},{rod},{active},"
            f"{value},{abs(value)},0.75,{line},{stick}")


def button_fight(start=1000, *, epoch=3, presses=((500, 150),), length=6000, tail=1400, hook_value=0.0,
                 ghost=None, rod=8, pre=4, pad=True, lure_press=False):
    """Button-mode fight. presses: (offset_ms, duration_ms) relative to the hook.

    The processed input follows the observed shape: on within one tick of a press, 0.1 per tick
    while held, a 0.3 floor, then zero `tail` ms after the last press. `ghost` is an offset where
    the processed input turns on without any press (a non-player writer).
    """
    lines, line = [], 25.0
    for k in range(pre):  # lure retrieval before the hook, no input
        press = lure_press and k == pre - 1
        lines.append(f02(start - (pre - k) * STEP, phase=8, epoch=epoch, rod=0, line=line,
                         buttons=(R.BUTTON_X if press else 0) if pad else -1))
    value, last = hook_value, (-STEP if hook_value else None)
    for t in range(0, length, STEP):
        pressed = any(o <= t < o + d for o, d in presses)
        if pressed:
            last = t
        on = last is not None and t - last < tail and (pressed or value > 0 or t == last)
        if ghost is not None and ghost <= t < ghost + 500:
            on, value = True, max(value, 0.3)
        if on:
            value = min(1.0, max(value + 0.1, 0.3) if pressed and t > (last or 0) - STEP else max(value, 0.3))
            if not pressed and last is not None and t - last > STEP:
                value = max(0.3, value - 0.03)
        else:
            value = 0.0
        prev_pressed = any(o <= t - STEP < o + d for o, d in presses)
        if pressed and not prev_pressed:
            value = 0.0  # the getter turns on one tick after the edge
        line += -0.05 if value > 0 else 0.0
        lines.append(f02(start + t, epoch=epoch, active=int(value > 0), flags=1 if value > 0 else 0,
                         value=round(value, 4), line=round(line, 4), rod=rod,
                         buttons=(R.BUTTON_X if pressed else 0) if pad else -1))
    lines.append(f02(start + length, phase=11, epoch=epoch, rod=rod, line=line))
    return lines


def stick_fight(start=1000, *, epoch=4, script=(), rod=0):
    """Stick vectors. script: (ticks, kind) with kind rotate, reverse, hold or off."""
    lines, angle, line, was_deflected = [], 0.0, 25.0, False
    lines.append(f02(start - STEP, phase=8, mode=0, epoch=epoch, rod=0))
    t = start
    for ticks, kind in script:
        for _ in range(ticks):
            if kind in ("rotate", "reverse"):
                angle += -30 if kind == "rotate" else 30
            deflect = kind != "off"
            rx = int(30000 * math.cos(math.radians(angle))) if deflect else 0
            ry = int(30000 * math.sin(math.radians(angle))) if deflect else 0
            moving = kind in ("rotate", "reverse") and was_deflected
            was_deflected = deflect
            value = (0.8 if kind == "rotate" else -0.5) if moving else 0.0
            line += -0.09 if value > 0 else 0.03 if value < 0 else 0.0
            lines.append(f02(t, mode=0, epoch=epoch, active=int(value != 0),
                             flags=1 if value > 0 else 2 if value < 0 else 0, value=value,
                             line=round(line, 4), rod=rod, rx=rx, ry=ry))
            t += STEP
    lines.append(f02(t, phase=11, mode=0, epoch=epoch, rod=rod))
    return lines


def report(*logs):
    fights, table, _ = [], [], None
    for k, lines in enumerate(logs):
        fs, tb, _ = R.analyze(R.parse(lines), f"log{k}")
        for row in tb:
            row["fight"] += len(fights)
        fights += fs
        table += tb
    return fights, R.summarize(fights, table)


class Parsing(unittest.TestCase):
    def test_both_probes_and_boundaries(self):
        rows = list(R.parse([f02(100), "noise", "[x] F02 fault: stopped", f04b(150, stick=20000),
                             "[x] F02 row 1,2,3", f02(200, buttons=-1)]))
        self.assertEqual(rows[0].source, "F02")
        self.assertIsNone(rows[1])
        self.assertEqual((rows[2].source, rows[2].stick, rows[2].rx, rows[2].buttons), ("F04b", 20000.0, None, -1))
        self.assertIsNone(rows[3])
        self.assertTrue(math.isnan(rows[4].stick))
        self.assertIsNone(R.physical(rows[4]))

    def test_gap_and_pause_split_runs(self):
        rows = list(R.parse([f02(0), f02(50), f02(250), f02(300, ms=10_300 + 400), f02(350, epoch=4)]))
        self.assertEqual([len(r) for r in R.segments(rows)], [2, 1, 1, 1])

    def test_lag_bounds_cover_both_ticks(self):
        rows = list(R.parse([f02(0), f02(40), f02(100), f02(130)]))
        self.assertEqual(R._bounds(rows, 1, 1), (0, 40))
        self.assertEqual(R._bounds(rows, 1, 3), (60, 130))


class Button(unittest.TestCase):
    def three(self, **kw):
        return [button_fight(start=1000 + 20_000 * k, epoch=3 + 2 * k, **kw) for k in range(3)]

    def test_latched_tail_measured_and_matched_neutral_clean(self):
        presses = ((500, 150), (3500, 100))
        fights, summary = report(*self.three(presses=presses))
        s = summary["button"]
        self.assertEqual(s["player_only_path"], "supported-observational")
        self.assertEqual(s["checks"]["steady_neutral_false_positive"].split("/")[0], "0")
        lo, hi = s["getter_zero_lo"], s["getter_zero_hi"]
        self.assertGreaterEqual(lo["min"], 1300)
        self.assertLessEqual(hi["max"], 1500)
        self.assertGreater(s["matched_neutral"]["struggle/tail/inward"], 0)
        self.assertEqual(s["checks"]["onsets_coupled"], "6/6")
        # Line shortens while the processed tail is positive, after the physical release.
        self.assertLess(s["line_rate"]["struggle/tail/inward"]["mean"], 0)

    def test_cut_fights_cannot_supply_support(self):
        logs = self.three(presses=((500, 150),))
        _, summary = report(*(log[:-1] for log in logs))
        self.assertEqual(summary["button"]["player_only_path"], "insufficient")

    def test_onset_stops_at_missing_pad(self):
        rows = list(R.parse([f02(0), f02(50, buttons=R.BUTTON_X), f02(100, buttons=-1),
                             f02(150, active=1, flags=1, value=0.1)]))
        self.assertEqual(R._onset(rows, 1, len(rows))["kind"], "unknown")

    def test_censored_releases_cannot_supply_support(self):
        logs = self.three(presses=((500, 150), (850, 150)), length=1200)
        _, summary = report(*logs)
        self.assertEqual(summary["button"]["player_only_path"], "insufficient")

    def test_processed_input_without_press_contradicts(self):
        _, summary = report(*self.three(presses=((500, 150),), ghost=4000))
        checks = summary["button"]["checks"]
        self.assertEqual(summary["button"]["player_only_path"], "contradicted")
        self.assertGreater(checks["processed_onsets_without_physical_input"], 0)
        self.assertNotEqual(checks["steady_neutral_false_positive"].split("/")[0], "0")

    def test_tail_beyond_steady_window_is_a_false_positive(self):
        _, summary = report(*self.three(presses=((500, 150),), tail=2600))
        self.assertEqual(summary["button"]["player_only_path"], "contradicted")
        self.assertNotEqual(summary["button"]["checks"]["steady_neutral_false_positive"].split("/")[0], "0")

    def test_two_fights_are_insufficient(self):
        _, summary = report(*self.three(presses=((500, 150), (3500, 100)))[:2])
        self.assertEqual(summary["button"]["player_only_path"], "insufficient")

    def test_pre_hook_input_carries_into_the_fight(self):
        fights, _ = report(button_fight(presses=((1000, 100),), hook_value=0.5, lure_press=True))
        self.assertEqual(fights[0]["carry"], dict(getter_at_hook="inward", window_at_hook="tail"))

    def test_unknown_pad_excludes_without_guessing(self):
        fights, summary = report(button_fight(pad=False))
        self.assertEqual(fights[0]["excluded"], "no-physical-input")
        self.assertEqual(summary["button"]["player_only_path"], "no-data")

    def test_gap_ends_a_release_measurement(self):
        lines = button_fight(presses=((500, 150),))
        cut = [x for i, x in enumerate(lines) if not 20 <= i < 24]  # drop 200 ms inside the tail
        fights, _ = report(cut)
        for rel in (r for f in fights for r in f["releases"]):
            if rel["getter_zero"]:
                self.assertLess(rel["getter_zero"][1], 1000)


class Stick(unittest.TestCase):
    SCRIPT = ((12, "rotate"), (10, "off"), (10, "hold"), (8, "reverse"), (50, "off"), (12, "rotate"), (10, "off"))

    def test_rotation_not_deflection_is_the_control(self):
        fights, summary = report(*[stick_fight(start=1000 + 20_000 * k, epoch=4 + 2 * k, script=self.SCRIPT)
                                   for k in range(3)])
        s = summary["stick-vector"]
        self.assertEqual(s["player_only_path"], "supported-observational")
        self.assertEqual(s["checks"]["physical_input_without_response"].split("/")[0], "0")
        self.assertGreater(s["rotation"]["held/zero"], 0)
        self.assertGreater(s["rotation"]["cw/inward"], 0)
        self.assertGreater(s["rotation"]["ccw/outward"], 0)
        self.assertLessEqual(s["getter_zero_hi"]["max"], 2 * STEP)

    def test_magnitude_only_is_never_decisive(self):
        lines = [f04b(1000 - STEP, phase=8)]
        for k in range(40):
            on = 5 <= k < 20
            lines.append(f04b(1000 + k * STEP, stick=30000 if on else 500, active=int(on and k % 2 == 0),
                              flags=1 if on and k % 2 == 0 else 0, value=0.5 if on and k % 2 == 0 else 0.0))
        lines.append(f04b(3000, phase=11))
        _, summary = report(lines, lines, lines)
        self.assertEqual(summary["stick-magnitude"]["player_only_path"], "insufficient-magnitude-only")
        self.assertNotIn("stick-vector", summary)

    def test_held_stick_is_not_neutral(self):
        rows = list(R.parse(stick_fight(script=((3, "rotate"), (3, "hold"), (2, "off")))))
        states = [R.control(a, b) for a, b in zip([None] + rows[:-1], rows)]
        # Lure row, entering deflection (rotation unmeasured), two turns, three held, two off.
        self.assertEqual(states[1:], ["partial", "active", "active", "held", "held", "held", "neutral", "neutral",
                                      "neutral"])
        self.assertNotIn("held", [w for w in map(R.window, R.annotate(rows)) if w in ("steady", "tail")])


if __name__ == "__main__":
    unittest.main()
