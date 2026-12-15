"""S06 offline save-delivery diagnostic driver.

Builds the harness in a disposable directory against the port's real
save-read modules, read-only from a pinned revision. Runs every synthetic
scenario with the off-by-default probe enabled and feeds the records to the
merged S05 validator (../loadtrace.py). Without arguments it replays the
committed, sanitized observations in observed.json against the expectations
below. Nothing here touches a game, a real save or the port checkout.

  python3 delivery.py                       replay observed.json
  python3 delivery.py observe --larp DIR    rebuild, run, compare (and --write)
  python3 delivery.py selftest --larp DIR   the port's own unit tests, in the harness
"""
import argparse
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
import loadtrace  # noqa: E402  the merged S05 validator, unchanged

MODULES = ("xasync", "xgamesave")
MODULE_DIR = "crates/larp-hle/src/modules"
# Pinned revisions. `local` is read with `git show` from the existing local
# checkout, so its working tree and build outputs are never touched. The
# upstream files are fetched into a fresh disposable directory.
REVISIONS = {
    "local": "0fef5865b753f6cfd00c41c57cdf602e325025e4",
    "upstream": "d48a918f4b8dc3261956950c42c6b6a2de3fc9e1",
}
UPSTREAM = "gamingwithhomie/larp"
# The slots the probe calls. Both revisions must still name them here.
SLOTS = {"read_blobs": "0xa0", "read_async": "0xa8", "read_result": "0xb0",
         "create_container": "0x80", "close_container": "0x88",
         "initialize_async": "0x20", "initialize_result": "0x28",
         "create_update": "0xb8", "close_update": "0xc0", "write_blob": "0xc8",
         "submit_async": "0xe0", "submit_result": "0xe8"}

# supported: S05 supported confirmations. false: supported confirmations of a
# request other than the one whose bytes the simulated title applied.
# missed: an applied delivery that was not confirmed.
EXPECT = {
    "async_manual": (1, 0, 0),
    "async_immediate": (1, 0, 0),
    "async_threadpool_fetch_in_callback": (1, 0, 0),
    "sync_read": (1, 0, 0),
    "sync_retry_rereads": (1, 0, 0),
    "async_retry_snapshot": (1, 0, 0),
    "late_cancel": (0, 0, 1),
    "cancel_after_fetch": (1, 0, 0),
    "effective_cancel_substitute": (1, 0, 0),
    "unfetched_block_reuse": {"local": (0, 0, 0), "upstream": (1, 0, 0)},
    "competing_unreported": (0, 0, 1),
    "competing_discard_reported": (1, 0, 0),
    "header_concurrent": (1, 0, 0),
    "buffer_reuse_reported": (1, 0, 0),
    "buffer_reuse_late_report": (0, 0, 1),
    "buffer_reuse_identical_bytes": (0, 0, 1),
    "title_copies_payload": (0, 0, 1),
    "recycled_address_identical_bytes": (1, 1, 0),
    "recycled_after_header_copy": (0, 0, 0),
    "recycled_after_async_header_copy": (0, 0, 0),
    "disjoint_header_copy": (1, 0, 0),
    "failed_read": (0, 0, 0),
    "double_fetch_and_block_reuse": (1, 0, 0),
    "probe_disabled": (0, 0, 0),
    "restart_clean": (2, 0, 0),
    "restart_stale_token": (1, 0, 1),
}


def expected(name, revision):
    e = EXPECT[name]
    return e[revision] if isinstance(e, dict) else e


def sources(larp, revision, work):
    """Copies the two modules of `revision` into `work`, read-only."""
    out = work / f"src-{revision}"
    out.mkdir()
    rev = REVISIONS[revision]
    for m in MODULES:
        path = f"{MODULE_DIR}/{m}.rs"
        if revision == "local":
            text = subprocess.run(["git", "-C", str(larp), "show", f"{rev}:{path}"],
                                  check=True, capture_output=True, text=True).stdout
        else:
            text = subprocess.run(["gh", "api", "-H", "Accept: application/vnd.github.raw",
                                   f"repos/{UPSTREAM}/contents/{path}?ref={rev}"],
                                  check=True, capture_output=True, text=True).stdout
        (out / f"{m}.rs").write_text(text)
    return out


def check_slots(text):
    table = text[text.index("static VTABLE"):]
    for name, offset in SLOTS.items():
        if not re.search(rf"\b{name} as \*const \(\),\s*// {offset}\b", table):
            raise SystemExit(f"slot {name} is no longer at {offset}; update probe.rs")


def build(src, work, revision):
    crate = work / f"crate-{revision}"
    shutil.copytree(HERE / "harness", crate)
    for m in MODULES:
        shutil.copy(src / f"{m}.rs", crate / "src" / "modules" / f"{m}.rs")
    save = (src / "xgamesave.rs").read_text()
    check_slots(save)
    features = ["--features", "free-option"] if "disk_free(root).unwrap_or" in save else []
    env = dict(os.environ, CARGO_TARGET_DIR=str(work / f"target-{revision}"), TMPDIR=str(work))
    subprocess.run(["cargo", "build", "--offline", "--release", "--quiet", *features],
                   cwd=crate, env=env, check=True)
    return work / f"target-{revision}" / "release" / "lfc-s06-harness", crate, features, env


def run_one(binary, work, scenario, saves=None, extra=None):
    saves = saves or Path(tempfile.mkdtemp(dir=work)) / "saves"
    saves.mkdir(parents=True, exist_ok=True)
    fd, name = tempfile.mkstemp(dir=work, suffix=".jsonl")
    os.close(fd)  # the harness opens the path itself
    out = Path(name)
    env = dict(os.environ, LFC_S06_SAVES=str(saves), LFC_S06_DELIVERY="1", **(extra or {}))
    proc = subprocess.run([str(binary), scenario, str(out)], env=env, check=True,
                          capture_output=True, text=True, timeout=60)
    rows = [json.loads(line) for line in out.read_text().splitlines() if line.strip()]
    return rows, json.loads(proc.stdout.strip().splitlines()[-1]), saves


def restart(binary, work, stale):
    rows1, facts1, saves = run_one(binary, work, "restart")
    activation = next(r for r in rows1 if r["kind"] == "activate")
    extra = {"LFC_S06_SECOND": "1", "LFC_S06_CLOCK_BASE": str(rows1[-1]["t"])}
    if stale:
        old = dict(activation, t=0, seq=activation["seq"] + 1)
        extra["LFC_S06_STALE"] = json.dumps(old, separators=(",", ":"))
    rows2, facts2, _ = run_one(binary, work, "restart", saves, extra)
    facts = {"truth_by_epoch": [facts1["truth"], facts2["truth"]],
             "carrier": [facts1["carrier"], facts2["carrier"]],
             "token_restarts_at_one": rows2[1]["req"] == 1 if len(rows2) > 1 else None,
             "stale_token_injected": stale}
    return rows1 + rows2, facts


def sanitize(rows):
    """Epoch values become e1, e2... in order. Records otherwise carry only
    synthetic values: logical clock, ordinals, labels and digests of
    synthetic bytes. No addresses, paths or process data are emitted."""
    names = {}
    out = []
    for r in rows:
        r = dict(r)
        r["epoch"] = names.setdefault(r["epoch"], f"e{len(names) + 1}")
        out.append(r)
    return out


def evaluate(records, facts):
    rows = records
    trace = loadtrace.Trace()
    for row in rows:
        trace.step(row)
    summary = trace.summary()
    contested = trace.contested | (trace.window(trace.epoch, trace.accepted)
                                   if trace.epoch is not None else set())
    supported = [c for c in trace.confirmed if c[:2] not in contested]
    epochs = []
    for r in rows:
        if r["kind"] == "epoch":
            epochs.append(r["epoch"])
    truth = facts.get("truth_by_epoch", [facts.get("truth", 0)])
    want = {(epochs[i], t) for i, t in enumerate(truth) if t and i < len(epochs)}
    got = {(c[0], c[1]) for c in supported}
    return dict(supported=summary["supported"], contested=summary["contested"],
                false=len(got - want), missed=len(want - got))


def observe(larp, revision, work):
    src = sources(larp, revision, work)
    binary, *_ = build(src, work, revision)
    listed = subprocess.run([str(binary), "--list"], check=True, capture_output=True,
                            text=True).stdout.split()
    result = {}
    for name in listed:
        if name == "restart":
            continue
        rows, facts, _ = run_one(binary, work, name)
        result[name] = dict(facts=facts, records=sanitize(rows))
    for name, stale in (("restart_clean", False), ("restart_stale_token", True)):
        rows, facts = restart(binary, work, stale)
        result[name] = dict(facts=facts, records=sanitize(rows))
    return result


def replay(observed, revisions=None):
    """Replays the records through the S05 validator. Returns failures and
    report lines. Every required revision must be present with exactly the
    expected scenarios, so an empty or partial fixture never passes."""
    failures, lines = [], []
    revisions = sorted(REVISIONS) if revisions is None else list(revisions)
    if not isinstance(observed, dict):
        return [(None, None, None, "fixture is not an object")], ["fixture is not an object"]
    for revision in sorted(set(observed) - set(REVISIONS) - {"_provenance"}):
        failures.append((revision, None, None, "unknown revision"))
        lines.append(f"{revision:8} unknown revision")
    for revision in revisions:
        scenarios = observed.get(revision)
        if not isinstance(scenarios, dict) or not scenarios:
            failures.append((revision, None, None, "missing revision"))
            lines.append(f"{revision:8} missing revision")
            continue
        for name in sorted(set(EXPECT) - set(scenarios)):
            failures.append((revision, name, None, "missing scenario"))
            lines.append(f"{revision:8} {name:36} missing scenario")
        for name, case in scenarios.items():
            if name not in EXPECT:
                failures.append((revision, name, None, "unexpected scenario"))
                lines.append(f"{revision:8} {name:36} unexpected scenario")
                continue
            if not (isinstance(case, dict) and isinstance(case.get("records"), list)
                    and isinstance(case.get("facts"), dict)):
                failures.append((revision, name, None, "malformed case"))
                lines.append(f"{revision:8} {name:36} malformed case")
                continue
            records, facts = case["records"], case["facts"]
            try:
                if name == "probe_disabled":
                    if records:
                        raise ValueError("disabled probe emitted records")
                elif (not records or not all(isinstance(row, dict) and "kind" in row for row in records)
                      or records[0]["kind"] != "epoch" or records[-1]["kind"] != "end"):
                    raise ValueError("incomplete trace")
                if "truth" not in facts and "truth_by_epoch" not in facts:
                    raise ValueError("missing ground truth")
                got = evaluate(records, facts)
            except (TypeError, KeyError, ValueError, IndexError) as exc:
                failures.append((revision, name, None, "malformed case"))
                lines.append(f"{revision:8} {name:36} malformed case ({exc})")
                continue
            want = expected(name, revision)
            ok = (got["supported"], got["false"], got["missed"]) == want
            lines.append(f"{revision:8} {name:36} supported {got['supported']} false "
                         f"{got['false']} missed {got['missed']} {'ok' if ok else 'MISMATCH'}")
            if not ok:
                failures.append((revision, name, got, want))
    return failures, lines


def comparable(case):
    if not isinstance(case, dict):
        return None
    return dict(facts=case.get("facts"), records=case.get("records"))


def drift(fresh, old, revisions):
    """Scenarios whose fresh observation differs from the fixture, in either
    direction, plus a changed pinned revision."""
    out = []
    for rev in revisions:
        if old.get("_provenance", {}).get(rev) != REVISIONS[rev]:
            out.append((rev, "_provenance"))
        new_cases, old_cases = fresh.get(rev, {}), old.get(rev, {})
        if not isinstance(old_cases, dict):
            old_cases = {}
        for name in sorted(set(new_cases) | set(old_cases)):
            if comparable(new_cases.get(name)) != comparable(old_cases.get(name)):
                out.append((rev, name))
    return out


def main():
    parser = argparse.ArgumentParser(description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="action")
    obs = sub.add_parser("observe", help="rebuild against the port and run all scenarios")
    obs.add_argument("--larp", type=Path, required=True, help="local Larp checkout (read only)")
    obs.add_argument("--revision", choices=sorted(REVISIONS), action="append")
    obs.add_argument("--write", action="store_true", help="replace observed.json")
    obs.add_argument("--keep", action="store_true", help="keep the disposable directory")
    self_test = sub.add_parser("selftest", help="run the port's own unit tests in the harness")
    self_test.add_argument("--larp", type=Path, required=True)
    self_test.add_argument("--revision", choices=sorted(REVISIONS), action="append")
    args = parser.parse_args()
    fixture = HERE / "observed.json"

    if args.action in ("observe", "selftest"):
        work = Path(tempfile.mkdtemp(prefix="lfc-s06-"))
        try:
            revisions = args.revision or sorted(REVISIONS)
            if args.action == "selftest":
                for rev in revisions:
                    src = sources(args.larp, rev, work)
                    _, crate, features, env = build(src, work, rev)
                    out = subprocess.run(["cargo", "test", "--offline", "--release", *features,
                                          "--", "modules::"], cwd=crate, env=env,
                                         capture_output=True, text=True)
                    summary = [x for x in out.stdout.splitlines() if x.startswith("test result")]
                    print(rev, REVISIONS[rev][:9], *summary)
                    if out.returncode:
                        print(out.stdout[-4000:], out.stderr[-4000:])
                        sys.exit(1)
                return
            fresh = {"_provenance": {r: REVISIONS[r] for r in revisions}}
            for rev in revisions:
                fresh[rev] = observe(args.larp, rev, work)
            failures, lines = replay(fresh, revisions)
            print("\n".join(lines))
            old = json.loads(fixture.read_text()) if fixture.exists() else {}
            changed = drift(fresh, old, revisions)
            for rev in revisions:
                names = [n for r, n in changed if r == rev]
                print(rev, "matches observed.json" if not names else f"differs from observed.json: {names}")
            if args.write:
                merged = {**old, **fresh,
                          "_provenance": {**old.get("_provenance", {}), **fresh["_provenance"]}}
                fixture.write_text(json.dumps(merged, indent=1, sort_keys=True) + "\n")
                print("wrote observed.json")
            elif changed:
                print("fixture drift: rerun with --write after review")
            sys.exit(1 if failures or (changed and not args.write) else 0)
        finally:
            if not getattr(args, "keep", False):
                shutil.rmtree(work, ignore_errors=True)
            else:
                print("kept", work)
    if not fixture.exists():
        sys.exit("observed.json is missing")
    observed = json.loads(fixture.read_text())
    failures, lines = replay(observed)
    print("\n".join(lines))
    print("replayed observed.json:", "ok" if not failures else f"{len(failures)} failures")
    sys.exit(1 if failures else 0)


if __name__ == "__main__":
    main()
