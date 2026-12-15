import contextlib
import io
import shutil
import sys
import tempfile
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import validate as catalogue  # noqa: E402

FIXTURES = HERE / "fixtures"


def overlay(case, tmp):
    """Copy the passing fixture, then replace only the files the failing case supplies."""
    shutil.copytree(FIXTURES / "pass", tmp, dirs_exist_ok=True)
    for f in case.rglob("*"):
        if f.is_file() and f.name != "expect.txt":
            dest = tmp / f.relative_to(case)
            dest.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(f, dest)


class Hash(unittest.TestCase):
    def test_vicehook_vectors(self):
        # Vectors from ViceHook 0.9.0 docs/SPAWNING.md as used by the original catalogue tool.
        self.assertEqual(catalogue.mm3_key("player_story000_00"), "6B13B6B43F959856")
        self.assertEqual(catalogue.mm3_key("prop_am_gurney_01a"), "69A90EE1885248A2")

    def test_case_and_tail_lengths(self):
        self.assertEqual(catalogue.mm3_key("CRF_TUNA_YELLOWFIN_M_00"), "E3B9AC6FEE19E020")
        for n in range(0, 40):
            self.assertRegex(catalogue.mm3_key("x" * n), r"^[0-9A-F]{16}$")


class Fixtures(unittest.TestCase):
    def test_pass_fixture(self):
        rep, species, guide, evidence = catalogue.check(FIXTURES / "pass", FIXTURES / "pass")
        self.assertEqual(rep.errors, [])
        self.assertEqual(len(species), 3)
        self.assertEqual(len(evidence), 4)

    def test_failing_fixtures(self):
        cases = sorted(p for p in (FIXTURES / "fail").iterdir() if p.is_dir())
        self.assertGreaterEqual(len(cases), 30)
        for case in cases:
            with self.subTest(case=case.name), tempfile.TemporaryDirectory() as t:
                tmp = Path(t)
                overlay(case, tmp)
                rep, *_ = catalogue.check(tmp, tmp)
                expect = (case / "expect.txt").read_text().strip()
                self.assertTrue(rep.errors, case.name)
                self.assertTrue(any(expect in e for e in rep.errors), f"{case.name}: {rep.errors}")

    def errors_after(self, change):
        with tempfile.TemporaryDirectory() as t:
            tmp = Path(t)
            shutil.copytree(FIXTURES / "pass", tmp, dirs_exist_ok=True)
            change(tmp)
            rep, *_ = catalogue.check(tmp, tmp)
            return rep.errors

    def test_crlf_generated(self):
        # Generated here so Git normalisation and diff --check never touch a fixture.
        def crlf(tmp):
            for name in ("species.txt", "guide.txt"):
                p = tmp / "Club" / name
                p.write_bytes(p.read_bytes().replace(b"\n", b"\r\n"))
        errors = self.errors_after(crlf)
        self.assertTrue(any("species.txt:1: carriage return" in e for e in errors), errors)
        self.assertTrue(any("guide.txt:1: carriage return" in e for e in errors), errors)

    def test_missing_required_files(self):
        for rel in ("Club/species.txt", "Club/guide.txt", "Club/main.lua", "models.csv",
                    "evidence.csv", "lures.csv", "habitat.csv"):
            with self.subTest(rel=rel):
                errors = self.errors_after(lambda tmp: (tmp / rel).unlink())
                self.assertTrue(any("required file missing" in e for e in errors), errors)

    def test_bad_header_and_encoding(self):
        errors = self.errors_after(lambda tmp: (tmp / "models.csv").write_text("key,model\n"))
        self.assertTrue(any("header must be" in e for e in errors), errors)
        errors = self.errors_after(lambda tmp: (tmp / "Club" / "species.txt").write_bytes(b"\xff\n"))
        self.assertTrue(any("not UTF-8" in e for e in errors), errors)

    def test_lure_options(self):
        self.assertEqual(catalogue.lure_options("Small or large saltwater*"),
                         {"Small saltwater", "Large saltwater"})
        for bad in ("Small or small saltwater*", "Small or large saltwater**",
                    "Small or large saltwater", "Small or large brackish*", "Huge saltwater"):
            self.assertIsNone(catalogue.lure_options(bad), bad)

    def test_cli_exit_status(self):
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            self.assertEqual(catalogue.main(["--root", str(FIXTURES / "pass")]), 0)
        with tempfile.TemporaryDirectory() as t:
            tmp = Path(t)
            overlay(FIXTURES / "fail" / "duplicate-key", tmp)
            with contextlib.redirect_stdout(out):
                self.assertEqual(catalogue.main(["--root", str(tmp)]), 1)
        self.assertIn("error species.txt:4: duplicate key", out.getvalue())


class Production(unittest.TestCase):
    """The committed Club tables and evidence must stay consistent."""

    def test_repository_tables(self):
        rep, species, guide, evidence = catalogue.check(catalogue.REPO, HERE)
        self.assertEqual(rep.errors, [])
        self.assertEqual(len(species), 35)
        self.assertEqual(set(species), set(guide))

    def test_candidates_stay_out(self):
        _, species, _, evidence = catalogue.check(catalogue.REPO, HERE)
        candidates = {k for k, e in evidence.items() if e["status"] == "candidate"}
        self.assertIn("60484B4C8192A3B9", candidates)  # Atlantic bluefin tuna
        self.assertFalse(candidates & set(species))

    def test_observations_are_not_inflated(self):
        _, species, _, evidence = catalogue.check(catalogue.REPO, HERE)
        landed = {evidence[k]["species"] for k in species if evidence[k]["landing"] == "observed"}
        self.assertEqual(landed, {
            "Atlantic Spanish Mackerel", "Stoplight Parrotfish", "Atlantic Spadefish",
            "Common Snook", "Northern Red Snapper", "Yellowtail Snapper"})
        self.assertTrue(all(evidence[k]["lure"] != "observed" for k in species))


if __name__ == "__main__":
    unittest.main()
