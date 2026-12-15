# E02b · One ledger for Club and shop

**Offline adapter. Not wired into main.lua, the phone or the native build.** [E02b](../../../tasks/E02b.md) maps the real club.txt format onto the merged [E02a shop model](../README.md) and stores each change as one checkable revision. All shop rules come from [shop.lua](../shop.lua). This directory adds no prices, tiers or transition logic. No game, launcher, save, wallet or real file in the game folder was used.

| File | Role |
|---|---|
| [ledger.lua](ledger.lua) | `import`, `load`, `commit` (shop operations only), `quote`, `confirm`, `keep`, the club.txt mapping and a temp-and-rename storage for directories |
| [test.lua](test.lua) | 17 cases, four of them review regressions. The tests run the unchanged [Club/main.lua](../../../Club/main.lua) for real output and use an in-memory storage with injected failures |
| [test.sh](test.sh) | `capabilities/shop/ledger/test.sh` from any directory |

## File format

club.txt keeps every line main.lua writes, in main.lua's order. A shop block is appended:

```
v1 <run> <seq> <total> <pending> <stage> <progress> <first> <best>   ← wallet line 1 (pending)
<last catch>                                                         ← wallet line 2
<claim>                                                              ← wallet line 3
serial <wallet serial>                                               ← unchanged
cup … / member … / capacity … / kept <key> <oz> <flag> … / order … / fish … / recent …
shop rev <revision> <digest of the previous club.txt, zeros for the import>
shop shop1 · shop owner … · shop serial <shop serial> · shop guard … · shop past … · shop kept <id> … · shop receipt …
shop end <digest of everything above>
```

- **Shop-owned fields.** The ledger changes only the shop's own fields: header pending, the first two `member` fields (pass and expiry), `capacity` and the `kept` lines. All other lines stay byte-identical, including cup, fish, order, recent, challenge fields, the claim and the wallet serial. Pending in line 1 always equals the shop's balance, so the wallet bridge's `sscanf("v1 %*s %*d %*d %d")` reads the shared balance.
- **Two serials.** The shop serial lives only in the block. `serial N` on line 4 stays the wallet's claim serial.
- **Anchor.** shop-anchor.txt (`anchor v1 <owner> <revision> <digest>`) records the last committed revision. It is separate because a legacy writer rewrites club.txt without the block. The anchor is how the ledger notices that.
- **Agreement.** On load, the duplicated fields in club lines and block must agree: total, pending, claim, pass, expiry, capacity, and each cooler entry's key, weight and flag in order. Any disagreement locks the ledger.

## Import (once)

`ledger.import(storage, catalogue, identity)` accepts a current v1 file. It also accepts older v1 files:

- **Early two-line files.** These are normalised the way main.lua upgrades them, by adding claim `idle` and `serial 0`.
- **Claim-era files without `member` or `capacity`.** Defaults are added after the cup line.

Parsing and validation use merged `shop.from_club`. Unrelated lines are kept verbatim.

- **Runs once.** A second import, or an import over an existing anchor, refuses. Malformed input writes nothing.
- **Simulated keeps are never promoted.** Every imported cooler entry gets a stable `legacy:<run>:<n>` id. The shop holds it as not legal, so it is never quoted or sold. Its `kept` line keeps the original 1 or 0 flag for main.lua and later manual review.
- **No silent regeneration.** If the anchor exists but the block is gone, `load` locks with `shop metadata discarded`. Nothing re-imports automatically.
- **Pending claims.** An imported claim stays in line 3. Every mutation refuses at the commit boundary while the claim is `claim …` or `review …`. That includes keeps, sales, purchases and session rollover, until main.lua's existing claim flow settles it. A load under a new session returns a read-only view instead of rolling over.
- **Import faults.** Both import writes are protected. A failed, raised, torn or unacknowledged write returns `nil, "uncertain: …"` and never a view. Reload then shows the true state: not imported, `anchor missing`, `anchor unreadable` or `truncated or malformed file`.

## Load results

| Situation | Result |
|---|---|
| Unknown or unverified identity | `nil, "unknown owner"`, nothing written |
| Anchor names another owner (wrong character) | `nil, "wrong owner"`, nothing written |
| No anchor, no block | `nil, "needs import"` |
| Torn, truncated or edited file, bad digest | locked `truncated or malformed file` |
| Anchor present, block missing (legacy writer) | locked `shop metadata discarded` |
| Block present, anchor missing, or anchor unreadable | locked |
| Revision older than anchor (restored club.txt alone) | locked `older snapshot than anchor` |
| Same revision, different content | locked `competing snapshot` |
| One revision ahead of the anchor but not built on the anchored text | locked `not a successor of the anchor` |
| Revision more than one ahead of anchor | locked `revision gap` |
| Club fields disagree with block | locked `club and shop disagree` |
| New process session | `shop.rollover`, committed at once, old session closed |
| Back to a closed session | locked `session already closed` |
| New session while a claim is open | read-only view, no rollover |

A locked view refuses every action. Recovery is manual review of both files.

## Commit protocol

`ledger.commit(storage, catalogue, view, op)` takes an operation, never a finished state. The operations are `{kind="keep", catch, ctx, stow}`, `{kind="confirm", quote, ctx}` and `{kind="rollover", session}`.

1. **Compare-and-swap on both files.** Re-read club.txt and the anchor and require the exact texts the view was loaded from. Otherwise refuse with `stale snapshot`, and nothing is written. A deleted or replaced anchor is never regenerated.
2. **Base from storage, not the view.** Re-check those texts as a load would, and decode the base from storage. Refuse while a claim is open. Then apply the operation with `shop.keep`, `shop.confirm` or `shop.rollover`. The new state is always one shop.lua transition of the stored base: owner and session continuity, explicit rollover only, append-only receipts, and nondecreasing guard and serial. A mutated view cannot change that.
3. **Repair a lagging anchor.** If the anchor lags one revision, rewrite it first. If that fails, refuse with `anchor write failed`, and club.txt is unchanged. So club.txt is never more than one revision ahead of the anchor.
4. **Write the new club.txt in one replace.** Its first shop line carries the digest of the previous club.txt. Any error or exception marks the view `ambiguous write`. Only a reload can tell whether the new text landed, and the reload gives either the old or the new complete revision, or a lock.
5. **Write the anchor (best effort).** A failure here leaves the commit valid with a one-revision lag.
6. **Supersede the view.** The used view becomes `superseded`. `confirm` and `keep` return the reloaded next view and the receipt only when that readback is clean. Otherwise they return `nil, "uncertain: <lock>"` with no receipt.

`ledger.keep` also requires stow evidence `{verified=true, session=, landing=, key=, oz=}` matching the catch exactly. The area permission and pass checks then run in `shop.keep`.

## Evidence

`capabilities/shop/ledger/test.sh`: 17 cases.

- **Dock loop on real Club output.** The unchanged main.lua played 10 mixed landings and earned $420. Then: import, Shore pass via the app (−$75), two verified keeps, a sale at the counter (+$10), an upgrade to 9 slots (−$100), and a reload giving the identical revision.
  - Wallet line 1 pending is 255. The catch line, the `idle` claim and `serial 0` are unchanged, while the shop serial is 3.
  - A replay after reload returns the original receipt and writes nothing.
  - Unchanged main.lua then reads the file and shows `1 OF 9` stored and `$255 pending`.
- **Legacy writer.** One more landing through the unchanged main.lua drops every `shop` line but keeps member, capacity and kept flags. The ledger locks, and a re-import refuses.
- **Refusals write nothing.** Unknown or unverified owner, wrong character, unverified or mismatched stow, the other lead's context, and a pending claim imported from main.lua all leave both files byte-identical.
- **Legacy fixture** ([tests/ledger/legacy.txt](../../../tests/ledger/legacy.txt)): both simulated keeps are unsellable. After an upgrade their flags stay 1 and 0, and cup, order, fish, recent, membership and the wallet serial are byte-identical.
- **Older snapshots.** Early two-line and claim-era files import once. Malformed legacy files write nothing.
- **Truncation.** Every proper prefix of a committed club.txt locks, as do a truncated anchor, a missing club.txt and a missing anchor.
- **Competing snapshots.**
  - A second view from the same revision gets `stale snapshot`, and a superseded view refuses.
  - A restored older club.txt locks, and so does a fork at the same revision.
  - Edits resealed with a valid digest still lock unless the anchor matches. With a matching anchor, the club fields must still agree with the block.
- **Interrupted writes.** All four fault types (error return, exception, torn half write, write landed but ack lost) were injected on club.txt and on the anchor. The reload always gave the old or new complete revision, or a lock for torn files.
- **Anchor lag.** Two anchor failures in a row cannot open a gap.
- **Randomised run.** 2,000 seeded steps of keeps, quotes and confirms with faults on either file, plus manual restore of the last good files after each lock.
  - Each observed revision is exactly one after the last good one.
  - Balance always equals the start plus the credits minus the debits of the receipts actually stored.
  - No fish is sold twice or returns after sale.
- **Review regressions (PR #21).**
  - R1: a pending or review claim with an active pass blocks the reported verified keep, a rollover and a new-session load. Both files stay unchanged.
  - R2: an anchor deleted after loading makes the keep refuse, and also refuses before an anchor repair; nothing is regenerated. Branch A's revision 3 with branch B's revision-2 anchor locks as not a successor, while A's own anchor accepts it.
  - R3: a raw or foreign state is refused as an unknown operation. A quote from Lucia's ledger cannot be confirmed on Jason's. A view with mutated state, owner or text cannot change the stored base. Rollover only goes forward, and the guard and serial never decrease.
  - R4: every fault mode on each import write returns "uncertain" without raising, including the reported always-throw storage. Reload shows the true state, and a clean retry after a failed write imports.
- **Mutation check (manual).** Removing any of 23 guards fails at least one case:
  - integrity: digest, discarded block, older snapshot, competing snapshot, predecessor binding, revision gap, agreement, missing anchor
  - commit path: both halves of compare-and-swap, the legacy not-legal flag, single import, owner, ambiguous and superseded marking, anchor repair, stow match, pending write-back
  - claim and readback: the claim boundary, the read-only new session, the readback-before-receipt check, pcall around writes, read-only refusal
- **Merged suites.** `capabilities/shop/test.sh` (19 cases on main) still passes unchanged.

## Integration contract

1. **One writer.** Once imported, every write to club.txt must go through the ledger. That includes main.lua's own saves: landings, contract rewards, challenges, claims and receipts, and the app's pass, upgrade, keep and discard buttons. Today's main.lua `save()` is a legacy writer, so the next shop action after it would lock. This adapter has no path yet for main.lua's own state changes. That is the main remaining work, and it belongs in a serial shared-Lua change.
2. **Identity.** The integration supplies `identity.owner` (≤24 characters, no colon), which binds account, slot, lineage and lead, and `identity.verified=true`. S01's identity rows are still production blockers, so until they are proven the shop must stay disabled in real play.
3. **Session.** `identity.session` is the process session. Loading under a new session commits a rollover.
4. **Stow.** `keep` is called only with E01 stow evidence for that exact landing.
5. **Wallet.** No wallet calls. The claim stays in main.lua's flow and its line 3. The shop refuses while it is not `idle`.
6. **Locks.** Surface every lock to the player as "Club needs review" and stop. Do not retry, re-import or regenerate.

## Guarantees that still need runtime support

- **Atomic replace.** The ledger assumes a replace leaves either the old or the new file. [ViceHook 0.9.0 `vh.write_file`](https://github.com/0x000NULL/vicehook/blob/c4f35328796b0b5119c0e2b1412a7839b10870fe/menu/luahost.cpp#L59-L67) writes `<name>.tmp`, closes it and renames with `MoveFileExW(REPLACE_EXISTING | WRITE_THROUGH)`, raising a Lua error on failure. That matches the model's error and exception cases. It does not flush the temp file before the rename, so power loss can still leave a torn or empty club.txt. The digest catches that as a lock, but it cannot recover the data. Byte-level durability is unverified.
- **One writer.** ViceHook uses one fixed `.tmp` name per file, so two writers racing on the same file are not safe. Compare-and-swap here is check-then-write, not a lock. The runtime must guarantee a single writer, such as one Lua state with no external editor.
- **Two-file ordering.** The anchor protocol relies on the club.txt rename being visible before the anchor rename. This holds for one thread with sequential `MoveFileExW` calls, but it was not observed on Proton or Wine.
- **Save rollback.** Loading an older game save while club.txt stays newer cannot be seen here. That needs S01's checkpoint lineage.
- **Lua state loss.** A crash between a successful replace and the caller's next step is covered by reload. Lua state lost mid-transition is equivalent to an exception before the write.
- **No live checks.** Nothing here was run against the game.

## Prior art · 15 December 2026

| Source (pinned) | Mechanism | Decision |
|---|---|---|
| [ViceHook 0.9.0 luahost.cpp · c4f3532](https://github.com/0x000NULL/vicehook/blob/c4f35328796b0b5119c0e2b1412a7839b10870fe/menu/luahost.cpp#L59-L67), MIT | Temp file, `fclose`, `MoveFileExW` replace-existing plus write-through, Lua error on failure, 4 MiB cap, fixed `.tmp` name | The runtime the integration will use. The model's fault cases match it. Missing flush and the shared temp name are recorded as runtime gaps. No code copied |
| [VISE storage.cpp · e3be05e](https://github.com/letilav0/VISE/blob/e3be05ee3bf494edc08623b4a35f9392225013b2/plugins/luau/src/storage.cpp#L702-L816), MIT | Exclusive per-process temp names with a counter, rename with retries when scanners hold the file, no explicit flush | Adopt the idea of a unique temp name as a recommendation for the integration. No code copied |
| [ViceJobs bank IPC · 2c44755](https://github.com/Picerus/ViceJobs/blob/2c44755d205e347b232689787ab38dcac12d7032/bank/src/ipc.hpp), MIT (reviewed in S01 and E02a) | Whole-file rename, request-id journal | Already adopted as id-keyed receipts in E02a |
| [S01 design](../../../docs/s01.md) and [tests/ledger](../../../tests/ledger/ledger.py), project MIT | Quarantined legacy import, explicit enrolment, never award journal history | Followed: legacy cooler entries stay unsellable, import is explicit and single, identity is injected |
| [leonida-patrol · 208b453](https://github.com/Zockernext/leonida-patrol/tree/208b45342d157b7efdd8906daaa0277b388da3f9), GPL-3.0 | Charges first, then saves its own storage separately | Rejected ordering (E02a). No code |

Searched GitHub for GTA VI save, ledger, journal and storage code in ViceHook, VISE and mod repositories. No GTA VI mod found that checksums a mod-owned save or detects a legacy rewrite. Nothing imported, so NOTICE.md is unchanged.
