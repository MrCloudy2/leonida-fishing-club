# E04 · Story money for the Club shop

**Offline and opt-in. Production money stays disabled.** [E04](../../tasks/E04.md) adds a working transaction path between the real shop, ledger and counter and an injected wallet adapter. Every story-money result here comes from the **SIMULATED** adapter. No game, wallet, save, launcher or staging was used.

| File | Role |
|---|---|
| [payments.lua](payments.lua) | Journal, adapters (`disabled`, `live`, `simulated`), handle (`buy`, `sell`, `withdraw`, `step`, `refresh`), `counter_shop`, price profiles and a progression model |
| [test.lua](test.lua) | 10 cases: defaults, a walkthrough, faults, restarts, identity, prices and a randomised run. Writes `.build/payments-walkthrough.txt` |
| [../shop/shop.lua](../shop/shop.lua) | `pay="cash"` requests, `withdraw`, optional `cat.prices`, paid-grant rule, optional `cash <payout> <charge>` receipt suffix |

## Which operations have evidence

| Operation | Live game evidence | Here |
|---|---|---|
| Read pocket cash | Yes. `INVENTORY` natives with item `0x7C407083`, used by Club/main.lua and documented by ViceHook and Kerosene | Not called. The adapter's `balance()` is the hook |
| Credit pocket cash | Partial. The game's own credit call in [wallet.inc](../../wallet.inc) (from Kerosene). One Club claim per session, bounded by Club pending, one receipt slot. No Club live claim was recorded (research/vicehook.md) | Sale payouts and withdrawals: **simulation only**. The `live` adapter refuses them |
| Debit pocket cash | **None.** Shop purchases go through opaque transaction natives (Kerosene research/cash/NOTES.md). Kerosene and ViceHook lower cash only by writing the quantity, which E04 forbids | Purchases: **simulation only**. The `live` adapter refuses them |
| Bank (BuckMe) | Credit only, through Kerosene's bank transaction (0.12.0). It deliberately never lowers. Not in the Club | Not used. No bank fallback |

## Rules

- **Opt-in.** `P.open{enable=true, adapter=...}` writes `payments.txt` only when the adapter can credit or debit. The `disabled` and `live` adapters cannot. Without a journal, Club credit works as before. Club-funded quote ids and receipts stay byte-identical.
- **Sales and withdrawals.** The ledger commits first, removing the fish or debiting quest credit. The receipt then becomes one *owed* payout. The journal records *sent* and reads it back before the wallet is asked. *Paid* closes it. A definite *blocked* returns it to *owed* for a later retry under a new request id. Anything else locks.
- **Purchases.** The journal records *sent* before the charge. A pass or upgrade is granted only with `ctx.payment={quote, amount, status="paid"}` matching the quote. A paid grant no longer expires or needs proximity. It may land in a later session after a restart. If the shop rules refuse it, for example because the phone bought the same pass meanwhile, the entry goes to review.
- **Review lock.** No answer within 5 s, an unknown answer after a restart, a torn or edited journal, a changed adapter with an open payment or an ungrantable paid charge locks every action. Nothing is ever resent.
- **Credit labels.** At enrolment all Club credit is labelled *legacy*. Club-funded debits draw on legacy first, then club-held sales. Quest credit is `pending - legacy - sales` and can be withdrawn only at a supplier. A ViceMenu claim reduces the labels, starting with legacy.
- **Binding.** The journal binds owner and save. Each entry records session and site. Each action checks the current identity. A changed owner halts the handle, and a different save or owner gets `off` with nothing written. The site must match the measured supplier.

## Prices (test profile `story`)

| | Club today | `story` |
|---|---:|---:|
| Shore / Coastal / Offshore | $75 / $200 / $450 | $400 / $1,500 / $4,000 |
| Cooler 9 / 12 slots | $100 / $200 | $750 / $2,000 |
| Fish sale | guide price | 5 × guide price |

The model starts with zero cash. It assumes the contract cycle takes 3, 2 and 3 landings for $75, $120 and $150 and that every landed fish is kept once a pass is held. These are planning figures, not gameplay. With `story`, Shore is reachable from quest credit at landing 11 and its cost is recovered by landing 17. Nine slots come at landing 17. Club prices give 10, 28 and 10. The first pass can always be bought with Club credit, so cash-only pricing has no dead end.

## Integration point for N05

```lua
local P = load(vh.read_file("payments.lua"))()
local pay = P.open{shop=shop, ledger=ledger, storage=ledger.vh(vh), cat=P.catalogue(shop, cat, prices),
    adapter=P.disabled(), identity=clubIdentity, clock=vh.ticks, enable=false}
pay:load()                       -- "off" until a verified adapter exists
pay:step(minute)                 -- every frame
pay:buy({kind="pass", tier=1}, ctx)   -- ctx = shop context + save + site
pay:withdraw(amount, ctx); pay:refresh(ctx)  -- after a counter sale commit
desk = counter.new{shop=P.counter_shop(shop), ...}
```

The counter's labels still say *Club credit after* and show `shop.licences` prices. N05 owns that text, the buy and withdraw rows and the payment notice states. One Lua state must stay the only writer of club.txt and payments.txt.

## Evidence (`capabilities/payments/test.sh`)

- **Defaults.** The `disabled`, `live` and not-enabled modes write nothing. Shore costs $75 from Club credit with an unchanged quote id. A cash quote without a paid answer, or with a wrong amount, is refused.
- **Walkthrough on real Club output.** Club output has $420 pending, labelled legacy. A withdrawal is refused, and a cash Shore with $0 is refused. Shore from Club credit leaves legacy at $20. Three verified keeps follow. The real counter sells two fish and pays +$100 cash, while Club credit stays $20. A cash upgrade to 9 slots costs $750 and is granted after *paid*. $195 in quest rewards is withdrawn. A reload pays nothing more, with 3 wallet requests in total.
- **Funds.** Insufficient cash writes nothing. A blocked payout stays owed, and a retry pays once under attempt 2. If the wallet is near $20,000, the sale is refused before the fish leaves.
- **Lost replies.** *lose*, *raise-early* and *drop* lock for review after 5 s. They grant nothing, and a restart stays in review without asking the wallet. *raise* after booking settles through its id-keyed answer. A lost payout reply sells the fish once and pays at most once.
- **Restarts.** A charge sent before a restart is granted in the next session after one poll. A slow answer across a restart goes to review.
- **Torn writes.** A failed *sent* write never asks the wallet, and a retry works. A lost acknowledgement continues. A torn or edited journal locks on every reload.
- **Competing actions.** A second payment while one is open is refused. A phone Club-credit pass during a cash charge leads to review, charged once and granted once. A stale counter quote pays nothing. A replayed sale returns the original receipt.
- **Identity.** A mid-payment owner change halts without polling. The owner gets the grant on return in a new session. Another save gets `off`. A wrong save, wrong site or app-channel withdrawal is refused.
- **Randomised.** 40 runs × 25 steps cover all faults, restarts and timeouts. Each granted entry has a paid debit, and each paid payout was applied exactly once. The simulation raises on any reused request id.

## Prior art · 17 December 2026

| Source (pinned) | Mechanism | Decision |
|---|---|---|
| [Kerosene src/wallet.cpp · b18f3ea](https://github.com/ACDevkit/Kerosene/blob/b18f3ea9ec5c04229f85cdc3e94469a6f2aa81f3/src/wallet.cpp), MIT | Cash credit via the game's pay call. Bank credit via a transaction with the bank currency. `set` lowers cash by writing the quantity. Bank never lowers | Already adapted for wallet.inc credit. Reject quantity writes for debits. No code copied |
| [Kerosene research/cash/NOTES.md · b18f3ea](https://github.com/ACDevkit/Kerosene/blob/b18f3ea9ec5c04229f85cdc3e94469a6f2aa81f3/research/cash/NOTES.md) | $20,000 pocket cap. Purchases are booked by opaque transaction natives. Empty wallet has no cash item | Cap adopted. Debit left unsupported |
| [ViceHook docs/MONEY-LOOKS-MOVEMENT.md · v0.14.0 948af77](https://github.com/0x000NULL/vicehook/blob/948af7768c09246d9754a2d0de816c00694528d8/docs/MONEY-LOOKS-MOVEMENT.md), MIT | Read through inventory natives. Give by running the cheat body. No debit | Read confirmed. Nothing to adopt for debit |
| [ViceJobs bank IPC · 2c44755](https://github.com/Picerus/ViceJobs/blob/2c44755d205e347b232689787ab38dcac12d7032/bank/src/ipc.hpp), MIT | Id-keyed result journal | Followed: request ids `owner:entry:attempt`, never reused |

A web search for GTA VI money mods found ATM input and menu mods, but no story-money debit API. Nothing was imported, so NOTICE.md is unchanged.

## Pending before any live use

1. A bridge with id-keyed, multi-request credit receipts that are not bounded by Club pending. This would be a wallet.inc change with native tests and a disposable save.
2. A game-booked debit, or none. Until then, purchases stay on Club credit in real play.
3. S01 save identity for `save`. Today the integration must supply it.
4. Smallest playtest after 1: on a disposable save, sell one fish at the dock and compare HUD cash before and after, with the journal entry and wallet receipt.
