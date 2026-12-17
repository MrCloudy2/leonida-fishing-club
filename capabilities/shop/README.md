# E02a · Legal supplier and fish sales

**Offline capability. Not wired into the Club, the phone or the native build.** [E02a](../../tasks/E02a.md) adds a Lua 5.4 model of one legal supplier and its executable tests. It uses no game, runtime, launcher, save, wallet or file I/O. Location selection, persistence, wallet collection and game integration are left for later work.

| File | Role |
|---|---|
| [shop.lua](shop.lua) | Pure state transitions: pass check at retention, quotes, confirmation, pass and cooler purchases, session rollover, snapshot encode/decode, club.txt import |
| [test.lua](test.lua) | 18 cases, four of them review regressions. Runs the unchanged [Club/main.lua](../../Club/main.lua) for the reward schedule and uses the real [catalogue](../../Club/guide.txt) |
| [test.sh](test.sh) | `capabilities/shop/test.sh` from any directory |

## Rules used

All rules come from Club/main.lua and Club/guide.txt. A test fails if the licence table, upgrade table, seven-day term, 10 XP per fish or six starting slots drift from main.lua.

| Rule | Value |
|---|---|
| Passes | Shore 100 XP $75 · Coastal 250 XP $200 · Offshore 500 XP $450 · 7 game days from purchase · paid from Club credit |
| Cooler | 6 slots → 9 for $100 → 12 for $200 |
| Retention | The species' guide tier must be ≤ the active pass tier |
| Sale price | The species' guide price per fish, as the Club page shows it today. No weight or demand factor |
| Illicit entries | Never quoted or sold. No exceptions |

No new prices are introduced. A weight or demand factor for sale prices remains a proposal for the owner. It is not implemented here.

## First pass by catch and release

The test plays the unchanged main.lua with synthetic landings of real species. Wallet natives and the game clock are absent, so timed challenges stay off. This is the slowest path.

| Path | Landings | XP | Club credit | First pass |
|---|---:|---:|---:|---|
| Worst case: one species, every fish under 5 lb | 9 | 90 | $75 | Refused, 10 XP short |
| Same | 10 | 100 | $75 | Shore bought, credit falls to $0 |
| Mixed: three species, one 6.2 lb fish | 10 | 100 | $420 | Shore with $345 left |

The first pass has no dead end. First Cast pays $75 after three landings, the Shore price, and XP decides the timing.

**Flag.** With a single species and no 5 lb fish, Mixed Bag never completes, so contract credit stops at $75. Coastal then needs $200 more from timed challenges (which need the game clock), from selling kept fish, or from another species. This is not a dead end in the game, but the passive contracts alone are one. Buying Shore also leaves no credit to claim.

## Pass check at retention

`shop.can_keep(state, catalogue, catch, ctx)` and `shop.keep(...)` refuse, in this order:

malformed state · unknown context (owner, session) · unknown catch · unknown species · game clock unknown · no pass · pass expired · needs a higher pass · **eligibility unknown** · not permitted here · landing already kept · cooler full.

**Landing guard.** The state persists `guard`, the highest landing kept in the current session. A landing at or below it can never be kept again, whether or not its receipt is still in the bounded history. Landings are kept in order because main.lua replaces the offer on each new catch. `shop.rollover(state, session)` starts a new game session. It moves the old session into `past` (up to 512 sessions), resets the guard and refuses any session already in `past`. When that history is full, rollover refuses and keeping stops until integration decides how to archive old sessions.

**Location condition.** `ctx.area = {session=, landing=, permitted=true|false}` is the only place where area permission enters. It must name the exact landing. Anything else counts as unknown and refuses, including a missing value, another landing, or a table holding the guide spot. The model does not include coordinates or boundaries. A future location check must produce this value from its own verified evidence. A guide spot is a suggestion and never proof of where the player fished. The integration must call `keep` only after E01 confirms an actual stow. The model itself cannot observe a stow.

## Sale at the supplier

1. `shop.quote(state, cat, ctx, {kind="sell", ids={...}})` prices the selected entries. Quoting does not change state. Cancelling simply means never confirming.
2. `shop.confirm(state, cat, quote, ctx)` recomputes everything from the current state and catalogue and returns `newState, receipt`. Inventory removal and Club credit are in the same returned state. Wallet collection stays in main.lua's claim flow.

Confirmation rechecks:

- **Proximity.** `ctx.proximity = {supplier="supplier-1", session=, tick=, metres=, verified=true}`, measured at most 1 s before the confirm tick and within 4 m. Missing, unverified, foreign, future, stale, NaN or distant values refuse. Sales require the shop channel. Passes and upgrades are also allowed from the app.
- **Ownership.** `ctx.owner` and `ctx.session` must equal the state's. Save ownership is still unverified (S04–S06), so an integration without a verified owner must refuse.
- **Entry identity.** Every cooler entry has a unique id (`session:landing`). Selection is by id, so two identical fish of the same species and weight stay distinct.
- **Legality, price and claim.** The entry must still be legal. The catalogue price must equal the quote. Any wallet claim (`claim …`, `review …`) refuses.
- **Freshness.** Quotes expire after 60 s. A quote binds a fingerprint of owner, session, XP, credit, claim, pass, expiry, capacity, serial and every cooler entry. Any change in between makes it stale, including a keep, a discard, an app purchase or another sale.
- **Replay.** The quote id is a 64-bit digest of the owner, session, channel, tick, exact request (kind, tier, ids in order) and fingerprint. Confirmation first rebuilds that id from the quote's own fields. It refuses a quote that is malformed or altered (missing items, a request that is not a table, sparse ids, a changed channel or owner). It then requires the caller's owner, session and channel to match. Only then does an identical quote with a matching receipt return `nil, "already applied", receipt`. Two quotes for different fish in the same tick get different ids. Once the first is confirmed, the second goes stale. It is never confused with the first. The last 16 receipts are kept. An older quote is still refused because the serial in its fingerprint has moved on.

## Proven by the tests

- A fresh player can earn the first pass using the real reward schedule (table above).
- Retention refusals for each listed reason.
- One sale credits once, removes exactly the selected fish and leaves an identical fish untouched.
- A replay before and after reload (encode → decode) returns the original receipt.
- An interrupted confirm, where the new state is discarded, leaves fish and credit untouched. The retry applies exactly once.
- An app upgrade racing a shop sale, in both orders, stales the loser. A keep after quoting also stales the quote.
- Forged quote prices, a changed catalogue price, duplicate or missing selections, illicit entries and a flag flipped after quoting all refuse.
- Passes and upgrades follow the app rules in both channels. A renewal after expiry costs the full price.
- Ids stay within 64 characters. The longest valid owner and session (24 characters each), the largest landing and the heaviest fish round-trip through encode and decode. Overlong or colon-bearing names, an odd claim string, an exhausted serial and an out-of-range clock refuse cleanly and never raise. Every successful transition re-validates its result before returning it.
- club.txt import checks the lines it relies on. It refuses malformed, truncated or extra-field `kept` lines (for example `kept badrow`), duplicate `member` or `capacity` lines, unknown capacities, a missing serial, CRLF text and a truncated file. Before, main.lua's loose pattern skipped such rows and the fish were lost.
- Malformed snapshots fail closed: negative credit, unknown capacity or level, duplicate ids, a sold id back in the cooler, too many entries, unknown species, misordered or unknown lines, truncation, integer overflow and stray fields. The same holds for malformed catalogues and club.txt.
- Sparse cooler, receipt or session lists, an id sold twice, a receipt whose items do not fit its kind, a cooler entry above the guard and repeated past sessions are malformed too.
- In 3,000 seeded random operations with reloads, credit always equals the start plus receipt credits minus debits. No fish id is sold twice or reappears after sale. Every call leaves its input state byte-identical.
- Mutation check (manual, after review): removing any of 20 guards fails at least one case. These were the fingerprint, receipt match, quote digest, landing guard (check and update), legality, claim, area permission, quote equality, proximity age, capacity, pass tier, sold-id uniqueness, dense lists, duplicate member line, past-session uniqueness, closed-session rollover and serial exhaustion. The strict `kept` match in from_club is backed up by state validation: removing it alone still refuses.

## Integration contract

For a later brief, keep shared Lua changes serial.

1. **One ledger.** main.lua builds the snapshot (`owner, session, total, pending, claim, level, expiry, capacity, cooler, serial, receipts`). It calls one function, and on success replaces all of these fields from the returned state before one `save()`. On failure it changes nothing and shows the reason. The app's licence and upgrade buttons should call the same `quote`/`confirm` with `channel="app"`, so both channels share one balance and one set of rules.
2. **Clock.** `ctx.minute` is main.lua's `minute`, which is nil while the clock is unknown. `ctx.tick` is `vh.ticks()`.
3. **Proximity.** The integration measures the player's distance to its chosen counter. It passes the measurement with the measuring tick and session. The counter's location must come from owner-approved candidates (E02). The dock transaction must not depend on a map marker.
4. **Keep.** Call `shop.keep` only from the E01 authority after confirmed stow. Use the landing sequence as the identity.
5. **Wallet.** The shop never touches the wallet. main.lua's existing claim flow collects `pending`. While a claim is pending, the shop refuses.

## Persistence gates (not done here)

- Persist `guard` and `past` with the cooler. Losing them would reopen old landings.
- club.txt `kept` lines have no id. `shop.from_club` assigns `legacy:<run>:<n>` positional ids **once**. Repeating the import after a sale would renumber them. The integration must persist ids, `serial` and receipts before enabling sales. One option is to extend `kept` with an id and add `receipt` lines, written in the same atomic replace as the rest of club.txt. Preserve the first three lines read by the wallet bridge.
- `owner` needs verified save and character ownership (S01). Until then the Club shares one installation-wide ledger, and the shop must stay disabled in real play.
- Receipts are bounded at 16. Replay safety for older quotes relies on the serial, so the integration must never decrease it. It also must not restore a club.txt older than the last receipt without restoring the matching game save.
- A real stow (E01), the counter's location, mission exclusions and a cold reload in game remain unverified. No game access was used.

## Prior art · 15 December 2026

Searched GitHub for GTA VI shop, store, vendor, economy, ViceHook and fishing projects. Nothing was installed, run or imported. No public GTA VI mod sells kept fish or quotes an inventory sale against a receipt.

| Source (pinned) | Mechanism | Decision |
|---|---|---|
| [leonida-patrol shop · 208b453](https://github.com/Zockernext/leonida-patrol/blob/208b45342d157b7efdd8906daaa0277b388da3f9/scripts/lib/leonida_patrol_shop.luau#L733-L762), GPL-3.0 | Charges duty pay, then records the purchased look and saves it in separate steps, with no receipt or quote binding | Reject the ordering. Here charge and inventory change in one returned state. No code |
| [ViceJobs bank IPC · 2c44755](https://github.com/Picerus/ViceJobs/blob/2c44755d205e347b232689787ab38dcac12d7032/bank/src/ipc.hpp), MIT (reviewed in E01a) | Result journal keyed by request id, repeated ids answered once | Adopt the id-keyed idempotent answer independently. No code |
| [VISE prompt hub · 74ddbe1](https://github.com/letilav0/VISE/blob/74ddbe1121aff1f4c135b77bec94cfd751120e7e/scripts/lib/prompt_hub.luau), MIT (reviewed in E01a) | Discards cached ids when the host generation changes | Adapted as fingerprint staleness. No code |
| [leonida-undead · 00f37f5](https://github.com/ssyst3mfr/leonida-undead/tree/00f37f541214ad0e245109c656ca2a2af7d383a8), no licence asserted · [ExtendedShops · 5410c32](https://github.com/iMex6K/ExtendedShops/tree/5410c32d774bb79b018b4b99a6d93ead488ef913), GPL-3.0 | Points shop in a wave mode; cosmetic shop catalogue | No inventory sale or receipt. Nothing to reuse |
| [EasyFishing · 5356af6](https://github.com/Koma431/GTA6-EasyFishing/tree/5356af64d990539f43f6754773cb7d843b0d31d6), MIT | Fishing assists only | No economy. Unchanged since F01 |

No third-party code, data or assets are included, so NOTICE.md is unchanged.

## Reproduce

```sh
capabilities/shop/test.sh     # Lua 5.4, from any directory
./test.sh --phone
```

## E04 · Story-money requests

[E04](../payments/README.md) adds opt-in `pay="cash"` sale, pass and upgrade requests, `{kind="withdraw", amount, pay="cash"}` and an optional `cat.prices` table. Club-funded quotes, ids and receipts are unchanged. A cash receipt carries a ` cash <payout> <charge>` suffix. A cash pass or upgrade is granted only with a matching paid answer in `ctx.payment`. Cash requests work only on channel `shop`, and their quote ids cover the N03 site and generation from the proximity. A withdrawal needs `ctx.allowance` to cover it. `ledger.enrol` records the payments epoch once as an optional `pay <epoch>` state line, which legacy states never have.
