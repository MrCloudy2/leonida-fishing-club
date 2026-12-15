"""S06 tests. Replays the committed port observations through the merged
S05 validator. Set LFC_S06_LARP to a local Larp checkout to also rebuild the
harness against the real port modules and compare with observed.json."""
import copy
import hashlib
import json
import os
from pathlib import Path
import re
import sys
import tempfile
import unittest

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import delivery  # noqa: E402
import loadtrace  # noqa: E402  (delivery puts the parent directory on the path)

OBSERVED = json.loads((HERE / "observed.json").read_text())
REVISIONS = [r for r in OBSERVED if not r.startswith("_")]
FAULTS = ("malformed", "unexpected", "invalid", "missing", "sequence gap", "reordered",
          "clock", "undeclared", "conflicting", "unknown request")
KEYS = {"t", "src", "epoch", "seq", "kind", "req", "slot", "blob", "mode", "hr", "why",
        "count", "digest", "buf", "effective", "branch", "phase", "sim", "last"}


def payload(slot, generation):
    """Mirror of scenarios.rs `payload`."""
    return (f"LFC-S06 synthetic story payload slot={slot} gen={generation};" * 16).encode()


def without(rows, index):
    """Drops one record and renumbers its source so no gap is visible:
    a silently lost record, the worst case for a validator."""
    rows = copy.deepcopy(rows)
    gone = rows.pop(index)
    if "seq" in gone:
        for r in rows:
            if r.get("src") == gone["src"] and r.get("epoch") == gone["epoch"] and r["seq"] > gone["seq"]:
                r["seq"] -= 1
            if r.get("kind") == "end" and r["epoch"] == gone["epoch"]:
                r["last"] = dict(r["last"])
        for r in rows:
            if r.get("kind") == "end" and r["epoch"] == gone["epoch"]:
                r["last"][gone["src"]] -= 1
    return rows


class Replay(unittest.TestCase):
    def test_every_scenario_matches_its_expectation(self):
        failures, lines = delivery.replay(OBSERVED)
        self.assertEqual(failures, [], "\n".join(lines))
        self.assertEqual(set(REVISIONS), {"local", "upstream"})
        self.assertEqual(OBSERVED["_provenance"], delivery.REVISIONS)

    def test_records_follow_the_s05_contract(self):
        for rev in REVISIONS:
            for name, case in OBSERVED[rev].items():
                trace = loadtrace.Trace()
                for row in case["records"]:
                    v = trace.step(row)
                    self.assertFalse(v.reason.startswith(FAULTS), (rev, name, row, v))

    def test_records_are_sanitized(self):
        for rev in REVISIONS:
            for name, case in OBSERVED[rev].items():
                for r in case["records"]:
                    self.assertLessEqual(set(r), KEYS, (rev, name, r))
                    self.assertRegex(r["epoch"], r"^e\d+$")
                    for k, v in r.items():
                        if type(v) is int:
                            self.assertLess(v, 1 << 20, (k, r))
                        if isinstance(v, str) and k != "digest":
                            self.assertRegex(v, r"^[a-z_0-9]+$", (k, r))
                    if "digest" in r:
                        self.assertRegex(r["digest"], r"^[0-9a-f]{64}$")


class PortObservations(unittest.TestCase):
    """What the unmodified port modules did. Facts, not simulations."""

    def facts(self, rev, name):
        return OBSERVED[rev][name]["facts"]

    def test_harness_sha256_matches_hashlib(self):
        known = {hashlib.sha256(payload(s, g)).hexdigest() for s in (3,) for g in (1, 2)}
        seen = 0
        for rev in REVISIONS:
            for case in OBSERVED[rev].values():
                for r in case["records"]:
                    if r["kind"] == "result" and r.get("blob") == "payload":
                        self.assertIn(r["digest"], known)
                        seen += 1
        self.assertGreater(seen, 40)

    def test_async_read_is_complete_before_submit_returns(self):
        for rev in REVISIONS:
            f = self.facts(rev, "async_manual")
            self.assertEqual(f["status_at_submit_return"], "S_OK")
            self.assertFalse(f["routine_before_dispatch"])
            self.assertTrue(f["routine_after_dispatch"])
            self.assertTrue(self.facts(rev, "async_immediate")["routine_ran_inside_submit"])

    def test_cancel_after_submit_is_always_late(self):
        for rev in REVISIONS:
            f = self.facts(rev, "late_cancel")
            self.assertFalse(f["cancel_effective"])
            self.assertEqual(f["result_after_cancel_hr"], "S_OK")
            self.assertFalse(self.facts(rev, "cancel_after_fetch")["cancel_recorded"])
            s = self.facts(rev, "effective_cancel_substitute")
            self.assertTrue(s["pending_before_cancel"] and s["cancel_effective"])
            self.assertEqual(s["status_after_worker"], "E_ABORT")
            self.assertEqual(s["fetch_after_cancel_hr"], "E_ABORT")
            self.assertEqual(s["reuse_after_cancel_hr"], "S_OK")

    def test_retries(self):
        for rev in REVISIONS:
            sync = self.facts(rev, "sync_retry_rereads")
            self.assertEqual(sync["first_hr"], "BUFFER_TOO_SMALL")
            self.assertTrue(sync["small_buffer_untouched"])
            self.assertTrue(sync["retry_returns_bytes_at_retry"])
            snap = self.facts(rev, "async_retry_snapshot")
            self.assertEqual(snap["small_hr"], "BUFFER_TOO_SMALL")
            self.assertTrue(snap["delivers_submit_time_bytes"])

    def test_unfetched_block_reuse_differs_by_revision(self):
        local = self.facts("local", "unfetched_block_reuse")
        self.assertEqual(local["reuse_unzeroed_hr"], "E_INVALIDARG")
        self.assertEqual(local["reuse_zeroed_hr"], "E_INVALIDARG")
        self.assertEqual((local["fetch_hr"], local["fetch_count"]), ("S_OK", 0))
        self.assertEqual(local["reuse_after_fetch_hr"], "E_INVALIDARG")
        up = self.facts("upstream", "unfetched_block_reuse")
        self.assertEqual(up["reuse_unzeroed_hr"], "E_INVALIDARG")
        self.assertEqual(up["reuse_zeroed_hr"], "S_OK")
        self.assertEqual(up["fetched_generation"], 2)
        kinds = [(r["kind"], r.get("why")) for r in OBSERVED["upstream"]["unfetched_block_reuse"]["records"]]
        self.assertIn(("abandon", "retired"), kinds)

    def test_cleanup_after_fetch(self):
        for rev in REVISIONS:
            f = self.facts(rev, "double_fetch_and_block_reuse")
            self.assertEqual(f["second_fetch_hr"], "E_ILLEGAL_METHOD_CALL")
            self.assertTrue(f["second_fetch_unattributed"])
            self.assertEqual(f["reuse_after_fetch_hr"], "S_OK")
            failed = self.facts(rev, "failed_read")
            self.assertEqual((failed["submit_hr"], failed["status"]), ("S_OK", "BLOB_NOT_FOUND"))
            self.assertTrue(failed["routine_ran"])

    def test_probe_is_off_by_default_and_transparent(self):
        for rev in REVISIONS:
            off = OBSERVED[rev]["probe_disabled"]
            on = OBSERVED[rev]["async_manual"]
            self.assertEqual(off["records"], [])
            strip = lambda f: {k: v for k, v in f.items() if k not in ("carrier", "truth")}
            self.assertEqual(strip(off["facts"]), strip(on["facts"]))

    def test_restart_starts_a_new_epoch_and_token_sequence(self):
        for rev in REVISIONS:
            case = OBSERVED[rev]["restart_clean"]
            self.assertTrue(case["facts"]["token_restarts_at_one"])
            epochs = [r["epoch"] for r in case["records"] if r["kind"] == "epoch"]
            self.assertEqual(epochs, ["e1", "e2"])
            ts = [r["t"] for r in case["records"]]
            self.assertEqual(ts, sorted(ts))


class Ambiguity(unittest.TestCase):
    """Where the buffer carrier holds and where it stops holding."""

    def carrier(self, name):
        return {rev: OBSERVED[rev][name]["facts"]["carrier"] for rev in REVISIONS}

    def test_carrier_outcomes(self):
        want = {"async_manual": "bound", "sync_read": "bound", "buffer_reuse_reported": "bound",
                "buffer_reuse_late_report": "changed", "buffer_reuse_identical_bytes": "bound",
                "title_copies_payload": "unbound", "recycled_address_identical_bytes": "bound"}
        for name, c in want.items():
            self.assertEqual(set(self.carrier(name).values()), {c}, name)
        for rev in REVISIONS:
            f = OBSERVED[rev]["buffer_reuse_identical_bytes"]["facts"]
            self.assertEqual((f["carrier_req"], f["truth"]), (2, 1))  # misattributed

    def test_recycled_identical_bytes_is_a_false_confirmation(self):
        for rev in REVISIONS:
            got = delivery.evaluate(**OBSERVED[rev]["recycled_address_identical_bytes"])
            self.assertEqual((got["supported"], got["false"]), (1, 1))

    def test_a_silently_lost_record_never_adds_support(self):
        for rev in REVISIONS:
            for name, case in OBSERVED[rev].items():
                base = delivery.evaluate(**case)
                for i, row in enumerate(case["records"]):
                    if row["kind"] == "epoch":
                        continue
                    got = delivery.evaluate(without(case["records"], i), case["facts"])
                    if row["kind"] == "abandon" and row.get("why") == "sync_retry":
                        continue  # see the next test
                    if row["kind"] in ("cancel",):
                        continue  # a lost late cancel is exactly the S05 tail risk
                    self.assertLessEqual(got["supported"], base["supported"], (rev, name, row))
                    if (row["kind"] == "result" and row.get("hr") == "ok" and base["supported"]
                            and row["req"] == case["facts"].get("truth")):
                        self.assertLess(got["supported"], base["supported"], (rev, name, row))

    def test_sync_retry_needs_an_explicit_close(self):
        for rev in REVISIONS:
            rows = OBSERVED[rev]["sync_retry_rereads"]["records"]
            i = next(i for i, r in enumerate(rows) if r["kind"] == "abandon")
            got = delivery.evaluate(without(rows, i), {"truth": 2})
            self.assertEqual(got["supported"], 0)  # the open small-buffer request competes

    def test_lost_late_cancel_is_invisible(self):
        """A dropped late-cancel record turns a rejected trace into a
        confirmation. Only gap-free sequence numbers can expose it."""
        for rev in REVISIONS:
            rows = OBSERVED[rev]["late_cancel"]["records"]
            i = next(i for i, r in enumerate(rows) if r["kind"] == "cancel")
            self.assertEqual(delivery.evaluate(without(rows, i), {"truth": 1})["supported"], 1)
            gap = copy.deepcopy(rows)
            del gap[i]  # without renumbering: a visible gap
            self.assertEqual(delivery.evaluate(gap, {"truth": 1})["supported"], 0)

    def test_stale_token_contests_the_earlier_process(self):
        for rev in REVISIONS:
            got = delivery.evaluate(**OBSERVED[rev]["restart_stale_token"])
            self.assertEqual((got["supported"], got["contested"]), (1, 1))


@unittest.skipUnless(os.environ.get("LFC_S06_LARP"), "set LFC_S06_LARP to rebuild against the port")
class Rebuild(unittest.TestCase):
    def test_fresh_observation_matches_fixture(self):
        work = Path(tempfile.mkdtemp(prefix="lfc-s06-test-"))
        try:
            fresh = delivery.observe(Path(os.environ["LFC_S06_LARP"]), "local", work)
        finally:
            import shutil
            shutil.rmtree(work, ignore_errors=True)
        for name, case in fresh.items():
            self.assertEqual(delivery.comparable(case), delivery.comparable(OBSERVED["local"][name]), name)


if __name__ == "__main__":
    unittest.main()
