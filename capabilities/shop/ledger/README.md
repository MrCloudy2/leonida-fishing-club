# E02b · One ledger for Club and shop

**Offline adapter, wired into Club/main.lua by [E02e](#e02e--the-club-saves-through-the-ledger) behind verified evidence that ViceHook 0.9.0 does not provide yet.** [E02b](../../../tasks/E02b.md) maps the real club.txt format onto the merged [E02a shop model](../README.md) and stores each change as one checkable revision. All shop rules come from [shop.lua](../shop.lua). This directory adds no prices, tiers or transition logic. No game, launcher, save, wallet or real file in the game folder was used.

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

## E02e · The Club saves through the ledger

[E02e](../../../tasks/E02e.md) makes the ledger the single writer of club.txt once a save is linked. No game, save, wallet, launcher or live slot was used.

### What changed

| File | Change |
|---|---|
| [Club/main.lua](../../../Club/main.lua) | Managed mode once `shop-anchor.txt` exists. Every save, the app's pass, upgrade, keep and discard buttons, and the wallet claim go through the ledger. Record lines are written in sorted order so an unchanged state never makes a new revision |
| [ledger.lua](ledger.lua) | `save` (main.lua's own changes, rules below), `discard`, `vh` storage over `vh.read_file`/`vh.write_file`, shop module injected because ViceHook has no `dofile` |
| [club_test.lua](club_test.lua) | 22 cases on the packaged script folder in a ViceHook-shaped sandbox, including startup, backlog and malformed count regressions |
| [package.sh](../../../package.sh) | Ships `shop.lua` and `ledger.lua` flat in `mods/scripts/Club/` and in SHA256SUMS. `--scripts DIR` stages only the script folder offline into a new or empty folder. It refuses a non-empty folder or a symbolic link and never deletes anything. The test uses a fresh temporary folder |

### Modes

| Situation | Club behaviour |
|---|---|
| No anchor, no verified owner (today's ViceHook) | Unchanged legacy Club. No ledger, no link offer |
| No anchor, verified owner, claim idle | *Link Club ledger to this save* on the phone and in ViceMenu. Import only on that press, never silently |
| Anchor, verified owner, clean load | Managed. Shop-owned fields always come from the committed revision |
| Anchor, owner unknown or wrong, ledger files missing, or a locked file | *Club needs review*. No writes to club.txt or the anchor, no landings, actions or claims processed |
| Shop block but no anchor (deleted anchor, import cut short) | *Club ledger anchor missing*. Never a legacy save over it |
| Legacy Club, and the file becomes managed while it runs | Each legacy save re-reads both files first and stops instead of overwriting |
| Owner changes or becomes unknown after linking | Checked every frame and in every callback before expiry, claims, actions or landings. The Club stops and writes `club-hold.txt` for that session, so a returning owner never gets the other owner's landings. A new game session continues from the last revision |
| Write failed, torn or unconfirmed | Reload. Continue only if the files hold exactly the intended lines, otherwise review |
| New session with an old claim | Read-only for shop actions. Landings and the claim settlement still save. Once the claim is idle the old session rolls over |

The link offer, on the phone and in ViceMenu, names the owner it was shown to. A press after the owner changed links nothing.

Each managed landing needs `mission(landing) == false` and `landing_owner(landing)` returning `{verified=true, owner=..., session=..., landing=...}` for that event. A matching current owner alone cannot establish ownership of a backlog. Starting with an unknown or mismatched owner also holds the session. A landing without the required evidence is not credited, but the journal position still moves past it, so it is never credited on a later frame or after a restart. A backlog after a restart is judged per landing. Keeps also need stow and area evidence for that landing. Passes, upgrades and wallet claims need `mission() == false` and the same owner. Discards need the same owner.

### Rules for main.lua's own saves (`ledger.save`)

Landings never decrease. main.lua's journal position (header run and seq) only moves forward within a session, and each counted landing uses at least one journal step. The position resets only for the process session the view was loaded under (`view.session`), which also covers a new session that is still waiting on an old claim. A rewound position or a forged session refuses, so the journal cannot be replayed. Credit grows only with landings, by at most $275 per landing (Heavy Lifter $150 plus a timed challenge $125, checked against main.lua). A claim opens for the whole balance with the next wallet serial, settles once (paid: minus its amount, blocked: unchanged) or moves to review. Pass, expiry, capacity, kept lines (including legacy flags), receipts, shop serial, guard and past sessions cannot change. Anything else refuses and writes nothing.

### Evidence (`capabilities/shop/ledger/test.sh`)

The test copies the script folder with `package.sh --scripts`, checks it matches the sources, and runs it with no `dofile`, `io`, `debug` or `require`, text-only `load`, plain file names and a raising `write_file`.

- Legacy play without evidence is byte-for-byte the old format, with no anchor.
- Explicit link, then Shore via the app, a verified keep (`111:11`, guard 11) and the 9-slot upgrade, all as receipts. Missing stow or unknown mission shows the reason and keeps nothing.
- After more landings and a cold reload, receipts, shop serial, guard and ids are unchanged. The wallet header equals the shared balance. Landing 11 refuses as already kept.
- Legacy simulated keeps import as `legacy:` entries, refuse a counter quote, and are removed by the discard button without flag changes.
- Claim: the request writes `claim … ` and `serial 1`. Shop actions refuse while pending, landings still count, and *paid* subtracts exactly the claimed amount once. Across a restart an unknown claim goes to review with the shop session unchanged. A *blocked* answer settles to idle and rolls the session over.
- An unknown owner, no evidence, Lucia's identity or a broken ledger.lua leave both files byte-identical and show review.
- A failed write stops the Club, and a restart replays the journal without loss. A lost acknowledgement continues after readback. A torn write locks and every later start stays in review.
- A second writer committing under the Club makes the next Club save stop with `stale snapshot`. The outside revision is not overwritten.
- PR #25 regressions:
  - R1: Lucia, or an unknown owner, after the link stops the Club. Jason's return in the same session or a restart does not credit the gap, while a new session continues. A stale menu claim callback refuses. Link tickets and menu actions shown to Jason do nothing for Lucia.
  - R2: a deleted anchor, with or without evidence, and an import whose anchor write failed (block only) stay in review across restarts. A running legacy Club stops when another writer links the file or a block appears.
  - R3: a rewound seq, a forged or foreign run, and a landing without a journal step refuse. The reported replay now restarts at 10 landings and $420. A real new session counts from 1, and so does one with an open claim, but not a forged one.
  - R4: landings during a mission or with unknown mission state are not credited, even after mission ends or after a restart. Claims refuse during a mission. A restart backlog credits only landings verified as non-mission. Without a provider the legacy Club still credits all.
  - R5: `package.sh --scripts` refuses a non-empty folder and a symbolic link, and leaves a sentinel file untouched.
- Save rules: credit without a landing, $276 on one landing, fewer landings, pass, capacity or kept-flag edits, a shop line, a forged claim and a wallet serial jump all refuse.

### Live dependencies and rollback

- **Fail-closed owner checks.** If the provider briefly reports no owner, for example on a loading screen, the Club stops for the rest of that game session. The provider must stay answerable while the save is loaded.
- **Evidence.** ViceHook 0.9.0 has no owner, stow or mission source. In real play the Club stays legacy until S01 identity and E01 stow evidence exist as an `vh.club_evidence` provider (or equivalent). That provider is the production gate.
- **Counter.** The E02c/E02d counter must commit through the Club's own view in the same Lua state. A separate writer is detected as `stale snapshot` and stops the Club for review.
- **Runtime.** Atomic replace, the fixed `.tmp` name and two-file ordering on Proton remain as listed above. The instruction budget (50M per call) was not measured with a large club.txt.
- **Rollback.** Before linking, nothing changes. After linking, restore the backed-up club.txt and delete shop-anchor.txt together, with the matching game save. Restoring club.txt alone locks by design. A 0.3.1 main.lua over a linked file drops the block, and the ledger locks rather than re-importing.

### Prior art · 15 December 2026

| Source (pinned) | Mechanism | Decision |
|---|---|---|
| [ViceHook template-lua README · c4f3532](https://github.com/0x000NULL/vicehook/blob/c4f35328796b0b5119c0e2b1412a7839b10870fe/template-lua/README.md#L42-L43), MIT | Sandbox has no `io`, `require` or `debug`. For several files, `load` text read with `vh.read_file` | Adopted. main.lua loads shop.lua and ledger.lua this way and injects shop. No code copied. The local build source of `luahost.cpp` is byte-identical to that commit (sandbox, flat names, raising `write_file`) |
| [VISE wiki](https://github.com/letilav0/VISE/wiki), MIT | Hosts ViceHook mods alongside its own plugins | Not adopted. Coexistence under VISE was not tested. One Club state must remain the only writer |
| Web search for multi-file ViceHook mods and single-writer mod saves | No other Lua mod with a checksummed shared save found | Nothing to reuse |

No third-party code, data or assets added, so NOTICE.md is unchanged.
