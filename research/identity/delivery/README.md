# S06 · Offline save delivery diagnostic

**The real Larp save-read path was exercised offline at two pinned
revisions. A request token reliably reaches the copied buffer. It
cannot be carried beyond the title's next use of that memory.** An
off-by-default probe at the port's title-facing read boundary produced
valid S05 records for 26 synthetic scenarios per revision. The merged S05
validator confirmed every positive control and rejected every competing,
cancelled, failed or stale case. It also accepted one **false confirmation**:
identical bytes rebuilt by the title at a recycled buffer address. Port data
cannot exclude that case. Title activation is simulated here and never
inferred from delivery. VODKA was not exercised. Keep persistence and
payments blocked.

## Reproduce

From the repository root with Python 3.10+ and Lua 5.4:

```sh
./test.sh --phone
python3 -m unittest discover -s research/identity -v
python3 -m unittest discover -s research/identity/delivery -v
python3 research/identity/delivery/delivery.py          # replay observed.json
```

The replay needs no Rust, port or network. It reruns the 408 committed
records through `loadtrace.py` and checks supported, false and missed
confirmations for all 52 runs. It fails on a missing
or unexpected revision or scenario, so an empty or partial fixture never
passes.

To repeat the port observation (Rust 1.98.1, offline cargo, a local Larp
checkout at 0fef5865, and `gh` for the upstream revision):

```sh
python3 research/identity/delivery/delivery.py observe --larp /path/to/larp
python3 research/identity/delivery/delivery.py selftest --larp /path/to/larp
LFC_S06_LARP=/path/to/larp python3 -m unittest discover -s research/identity/delivery
```

`observe` creates a new temporary directory. It reads the local
`xasync.rs` and `xgamesave.rs` with `git show <rev>:<path>` and does not touch
the Larp working tree or its build outputs. The upstream files come from the
GitHub contents API at a pinned SHA. It copies [harness/](harness) beside
them, builds with `cargo --offline`, runs each scenario in a separate process
on a new synthetic save root and deletes the directory afterwards. It reports whether the
fresh records match [observed.json](observed.json). Any drift in either
direction, or a changed pinned revision, fails the command unless `--write`
is given, which replaces the fixture.
Three consecutive rebuilds produced byte-identical sanitized records. Three
hundred thread-pool runs produced one record sequence. `selftest` runs
the port's own unit tests in the same harness: 14 passed at 0fef5865 and 36 at d48a918.

## Survey and provenance · 15 December 2026

The survey was refreshed online and read-only. No code, data or packages were imported, and
neither the port nor any upstream was edited.

| Source | Revision and licence | Mechanism and decision |
| --- | --- | --- |
| Larp, local checkout | [0fef5865](https://github.com/gamingwithhomie/larp/tree/0fef5865b753f6cfd00c41c57cdf602e325025e4), GPL-3.0 | The release/linux-v1.3.0 base plus one local rendering fix. The read path is exercised unmodified: `xgamesave.rs` `read_blobs` L878, `read_async` L906, `read_result` L919. In `xasync.rs`, `XAsyncBegin` L835 refuses a busy block at L857, `XAsyncCancel` is at L1009 and `XAsyncGetResult` L1020 returns early at L1032 when the size word is 0. |
| Larp upstream | [d48a918](https://github.com/gamingwithhomie/larp/tree/d48a918f4b8dc3261956950c42c6b6a2de3fc9e1), GPL-3.0 | Six commits after S05's 0eae07b. [a447411](https://github.com/gamingwithhomie/larp/commit/a447411c5) rejects a blob whose length changes during the read (`read_blob_from` L891). The submit still reads the files itself. `XAsyncBegin` L928 retires a completed, unfetched call on a zeroed block (L955–L981). Exercised unmodified. |
| ViceHook, save editor, ViceJobs, Kerosene | baeb45c, fe2e831, 04a22cd, ba9169a. MIT (ViceJobs NOASSERTION) | Heads unchanged since S05. No load or request identity. Excluded. |
| scarlett-layer [game_save.cpp](https://github.com/jadeowaowa/scarlett-layer/blob/ef515086375b/src/shims/xgameruntime/game_save.cpp) | Apache-2.0 | Reads in a scheduled work callback, so a cancel can still take effect after submit. Logs at the work boundary. No token. Idea only. |
| ProjectReCity [xgameruntime_gamesave.cpp](https://github.com/pixl27/ProjectReCity/blob/6119ec956fd7/runtime/shims/xgameruntime_gamesave.cpp#L482) | GPL-3.0 | Keeps the blob count of the *last* read collected on each thread. This is a per-thread "latest" association, ambiguous for competing reads. Rejected as a carrier. |
| Xbgtasix [gamesave_extra.cpp](https://github.com/ljm-233/Xbgtasix/blob/c42172eeea79/src/xgameruntime/gamesave_extra.cpp#L941-L975) | GPL-3.0 | Reads in submit and keys the outcome by block address (`g_outcome[async]`), so a new read on the block overwrites an unfetched one. Its entry trace logs addresses only. It shares the block-reuse ambiguity measured below. Rejected. |
| sludgemu, Prodigy, xcl-linux, blackwall-core | 63d37e6, e756346, d9e5fc8, 49ec138. GPL-2.0/3.0 | Found by code search for the read API. They are xcl derivatives or similar async/result splits. None assigns a request token or observes title application. |
| GTA6-PC-Port-Archive | 05076f7, no licence | Not read beyond identification. No reuse possible. |

The code search for the read API returned 231 hits. Most of the rest are
copies of the xcl code, SDK headers or unrelated titles. No public mod, release or
discussion found describes a title-side post-deserialization hook. **Decision:**
the probe is an original design. Only the S05 idea of observing at the result
boundary is reused.

## What ran, and what is simulated

| Layer | Status |
| --- | --- |
| `xasync.rs`, `xgamesave.rs` (task queues, async blocks, container versions, reads, writes) | **Actual port code**, byte-for-byte from the pinned revision, compiled natively on Linux |
| `xgameruntime`, `storage`, `xuser`, `placement`, `runtime`, `weather`, `tracing`, `larp-tracy` | Original stand-ins written from the call sites. They cover shared types, a fixed free-space value, one synthetic user, a disposable save root and no-op logging |
| Synthetic saves | Written through the port's own update path: header plus a 720-byte labelled payload per slot |
| Probe ([probe.rs](harness/src/probe.rs)) | Original port diagnostic, active only with `LFC_S06_DELIVERY=1`. It wraps the method-table slots the title calls (0x80, 0xa0, 0xa8, 0xb0) and `XAsyncCancel` |
| Title, completion routines, buffer handling, world hints | **Simulated** ([scenarios.rs](harness/src/scenarios.rs)). Every title or hint record carries `sim: true` |

The probe records `submit`, `complete`, `cancel`, `result` and `abandon` in the
S05 schema with consecutive per-source `seq` on one logical host clock. It
also writes host `epoch` (128-bit random) and `end` records. It writes a buffer ordinal, never an address.
Digests are SHA-256 of the story payload as copied. Header-only results digest
their concatenated blob data, because the S05 schema requires a digest for
any non-empty success. Off by default, the probe is a pure pass-through. The
disabled run returns the same facts as the enabled one and writes no
records.

## Port observations · both revisions unless stated

| Case | Observed |
| --- | --- |
| Async completion | The read happens and completes inside `read_async`. Status is final at return. The routine runs on the completion port: after dispatch for manual, inside the submit for immediate, and possibly on a worker that fetches before the submit returns for the thread pool. |
| Sync read | Each `read_blobs` call reads the files. A small buffer returns BUFFER_TOO_SMALL, leaves the buffer untouched and keeps nothing. The retry returns **the bytes on disk at retry time**. |
| Async retry | A small buffer returns BUFFER_TOO_SMALL and keeps the result. The retry delivers the **submit-time snapshot**, even though a save replaced the payload in between. |
| Late cancel | Never effective for a read after submit. The result is still delivered intact. A cancel after the fetch is a no-op on a dead call. |
| Effective cancel | Impossible on the read path, so the port's pending-call helper was used with synthetic bytes. Status becomes E_ABORT and the fetch returns E_ABORT. The worker's late completion is ignored and the block is reusable at once. **Substitute, not a read.** |
| Cleanup | A successful fetch ends the call. A second fetch returns E_ILLEGAL_METHOD_CALL and the block is reusable. A missing payload returns S_OK at submit and BLOB_NOT_FOUND as status. The routine still runs and the fetch returns the error. |
| Unfetched block reuse | Both revisions refuse an unzeroed block with E_INVALIDARG. **0fef5865:** zeroing the block and reusing it is still refused, but the zeroed size word makes the fetch return **S_OK with zero blobs**. The original result is lost without an error, the call never leaves the map and the block refuses every later call. **d48a918:** the unfetched result is retired unread and the new call delivers the newer save. |
| Restart | Each process starts a new epoch and the token sequence restarts at 1. Nothing carries over. |

## Validator results · 26 scenarios × 2 revisions

`false` counts supported confirmations of a request whose bytes the simulated
title did not apply. `missed` counts applied deliveries that were left unconfirmed.

| Scenario | Supported | False | Missed | Why |
| --- | ---: | ---: | ---: | --- |
| async manual, immediate, thread-pool fetch in callback | 1 each | 0 | 0 | Positive controls |
| sync read, sync retry, async retry | 1 each | 0 | 0 | The sync retry is a new request. The probe closes the small-buffer one |
| late cancel | 0 | 0 | 1 | S05 rejects a cancel that raced completion, although delivery was intact |
| cancel after fetch, effective cancel then fresh read | 1 each | 0 | 0 | No record for a dead call. The cancelled call is closed |
| unfetched block reuse | 0 local / 1 upstream | 0 | 0 | Lost result versus retired result |
| competing, unreported | 0 | 0 | 1 | An undecided delivery competes forever |
| competing, earlier delivery discarded by the title | 1 | 0 | 0 | The title reports `cancel` for the first delivery |
| concurrent header read | 1 | 0 | 0 | A header does not compete |
| buffer reuse, earlier delivery discarded | 1 | 0 | 0 | The second copy supersedes the binding |
| buffer reuse, late report | 0 | 0 | 1 | Bytes changed under the title. Carrier `changed` |
| buffer reuse, identical bytes | 0 | 0 | 1 | Carrier names the later request (misattributed). S05 rejects it as competing |
| title copies the payload first | 0 | 0 | 1 | Carrier `unbound`. Only a hint remains |
| **recycled address, identical bytes** | **1** | **1** | 0 | **Undetectable false confirmation** |
| recycled address after a sync or async header copy into it | 0 each | 0 | 0 | The visible overwrite ends the binding (`superseded`) |
| header copy into a disjoint part of the same allocation | 1 | 0 | 0 | Disjoint bindings stay `bound` |
| failed read | 0 | 0 | 0 | Error at completion |
| double fetch then block reuse | 1 | 0 | 0 | The second fetch is not attributed |
| probe disabled | 0 | 0 | 0 | No records |
| restart, clean | 2 | 0 | 0 | One per epoch |
| restart, stale token injected | 1 | 0 | 1 | A record from the old epoch contests its confirmation |

## When the token follows the buffer

The probe keys live calls by block address. Each successful story copy is bound to
the buffer range with its token, slot, payload data pointer and digest. The
title-side hook asks with the payload pointer it deserializes and the digest
it computed. Only that exact data pointer matches. A buffer base, or any
other pointer into the copy, returns `unbound`, because it does not show which blob
is read. The association
is **exact** only between the return of a successful `read_result` or
`read_blobs` and the first of these:

1. any other successful port copy into an overlapping range, whether sync
   or async and whether or not it contains a story payload (`superseded`). Bindings that do
   not overlap it stay;
2. any change to the bytes (`changed`);
3. the title moving the payload elsewhere, for example to decompress or
   copy it (`unbound`);
4. **the title freeing, recycling or rebuilding that memory**, which the
   port cannot see;
5. process exit.

Points 1–3 and 5 fail closed. Point 4 does not. If identical bytes reach the same address from
outside the port, the carrier is `bound`, and S05 confirms a
request the title never applied. A delivery into a buffer that later receives
identical bytes from a second request is also misattributed to the second.
Only S05's competition rule rejects that case. On the port side the
block-to-token association is ambiguous after a fetch, cancel or retirement,
because the block address is immediately reusable. A fetch or cancel on such a
block is therefore never attributed. Across processes tokens repeat, so only
the epoch disambiguates.

**Consequence.** Address plus digest is necessary but not sufficient. A
title hook must sit at the **direct consumer** of the read result, in the
same call chain and before any copy. It must name the buffer it received and
report one outcome for every delivered request: success, failure or discard.
Hooks at world activation alone cannot be bound.

**Review correction.** The first version superseded bindings only when the
new copy contained a story payload, and it also matched on the buffer base.
Review reproduced an avoidable false confirmation: a header-only read into
the payload buffer, after which the title restored identical payload bytes.
Every copy now supersedes what it overlaps, and only the payload's data
pointer matches. With the first probe the sync and async variants each
gave `bound` and one supported confirmation. They now give `superseded` and
zero. Truly invisible recycling remains the one false confirmation.

## S05 contract findings

No change to `loadtrace.py`. All records passed its schema without protocol
faults. The tests found these requirements:

- **Every delivery needs a title outcome.** One delivered payload request
  left unresolved makes every later confirmation in its epoch compete. S02
  saw 23 story reads for seven loads, so preview and backup reads must be
  reported as failures or discards.
- **Sync small-buffer failures must be closed.** The probe emits `abandon`
  (`why: sync_retry`). Without it the retry competes and nothing confirms.
- **`complete` belongs at the first boundary after completion.** That boundary
  is submit return, result entry or cancel entry. With thread-pool completion,
  waiting for the submit's return could order it after the result.
- **Late cancels are always rejected.** The port never cancels a submitted
  read, so this is conservative. Losing a late-cancel record turns rejection into
  confirmation, and only a sequence gap exposes it. The tests demonstrate both.
- The schema requires `phase: post_deserialize` even for a discard, so the
  simulation uses that phase with `branch: cancel`. A future contract should
  name a discard phase.

## Limits

These are observations of Larp at two revisions, compiled natively on Linux,
with stand-ins for shared runtime types. VODKA is a fork without local source.
Its read path, completion model and block reuse are unverified. The title,
its completion routines, buffer lifetimes and activation are simulated.
Whether the real title copies or decompresses the payload before
deserializing is unknown. That alone decides between `bound` and `unbound`.
The thread-pool case was checked in 300 runs, not proved race-free. The clock
is logical. A port integration needs host monotonic time and bounded,
non-blocking writes. No game, controller, service, save or network
access beyond the read-only source fetch was used.

## Smallest remaining experiment

Offline and static, before any live trial, locate the title's caller of
the game-save object's read-result slot (offset 0xb0) in the supported build.
Then answer four questions:

1. Is the result buffer passed directly to the deserializer, or copied or
   decompressed first? Record the pointer relation as an offset, not as code.
2. Is the buffer stack, heap or pooled memory? Is it freed on both the
   success and failure branches?
3. Is there a failure or discard branch for preview and backup reads that
   could report an outcome?
4. Is there a single function where the deserialized world becomes active?

**Evidence required.** Report the build ID, the function offsets and the
branch structure in a sanitized form. Include no title bytes or decompiled
code. If the buffer reaches the deserializer directly, the carrier above is
usable with a hook at that call. If it is copied first, the hook must move
to the copy and bind on the copy's digest. Only after that, and with separate live
authorization, run the S05 VODKA trial: one pre-submit cancel and one load
of a disposable slot, across one restart, with this probe ported behind its
switch.

## Licence

The harness, probe, driver, tests and fixture are original and MIT-licensed,
like the repository core. The two Larp modules are GPL-3.0. They are copied only
into a disposable build directory and never committed. A harness binary built with them is a GPL-3.0
combined work. It is built locally and not distributed. No other third-party
code or data was used.
