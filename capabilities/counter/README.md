# E02c · Playable supplier counter

**Offline capability. Not wired into the Club, the phone or the native build.** [E02c](../../tasks/E02c.md) is a Lua 5.4 controller for the legal supplier counter. It is built directly on the merged E02a [shop.lua](../shop/shop.lua). The host injects the player position, clock, eligibility, mission state, owner and the one E02a ledger every frame. The controller returns a view and, on confirmation, a proposed ledger and receipt. It has no balance of its own, no persistence, no wallet access and no remote sales. No game, launcher, save, controller or file was used.

| File | Role |
|---|---|
| [counter.lua](counter.lua) | Controller: gate, rows, input edges, offer, confirm, host acknowledgement, view model and text rendering |
| [harness.lua](harness.lua) | Synthetic host for tests and demo: one ledger, compare-and-swap commits, phone purchases on the same ledger, a made-up counter position |
| [test.lua](test.lua) | 21 cases, including the PR #22 review regressions and seeded random play |
| [demo.lua](demo.lua) | Scripted walkthrough, or `-i` for an interactive session on stdin |
| [test.sh](test.sh) | Runs the tests and checks the walkthrough. Works from any directory |

## What the player sees

Standing within 4 m of the counter, the prompt says *Use the Club counter*. A blocked counter explains why, but only to a player standing at it. No map marker is needed. The list shows:

- Club credit, the pass and its time left (or *none*, *expired*, *time unknown*), cooler use and XP.
- One row per pass tier with price and term. Unavailable tiers give the reason: *Held*, *90 XP short*, *$20 short* or *Game clock unavailable*.
- The next cooler upgrade and its cost, or *Cooler at its largest size*.
- One row per cooler entry. Legal fish show species, weight, a short tag (*catch 12*) and the sale price, with a `[ ]`/`[x]` selection. Illicit entries are listed as *Not bought here* and cannot be selected.
- *Sell n fish $total*, and *Leave counter*.

Rows are keyed by stable ids: `pass:2`, `upgrade`, `fish:<ledger id>`, `sell`, `leave`. Two identical Bluegill are separate rows (`fish:111:12`, `fish:111:13`). Focus follows the id across rebuilds.

Selecting a pass, the upgrade or *Sell* asks `shop.quote` on channel `shop` and shows the offer: items, price and *Club credit $180 → $204*. The offer screen has *Confirm* and *Cancel*. Confirm calls `shop.confirm` and the screen shows *Saving…*. It then settles to one of three outcomes. **Saved** shows the receipt (*Sold 2 fish +$24 · Receipt r:111:1*). **Not saved** reads *Not saved. Nothing changed*. **Not confirmed** reads *Save not confirmed yet. Check your Club receipts before trying again*, or *Save needs review* when the ledger contradicts the commit. Back cancels an offer, then closes the counter. A cancel never asks the host for anything, so it can never consume a fish.

## Guards

| Situation | Behaviour |
|---|---|
| Held confirm | Input is edge-detected per key. A key still down is a repeat and is ignored, so the A that opened an offer cannot confirm it however long it is held. A confirm within 300 ms of the offer appearing is ignored as well. This also covers menu bindings without hold state. |
| Stale view | The view is rebuilt from the injected ledger each frame. If the ledger fingerprint differs from the offer's basis, the offer is dropped: *Your Club credit or cooler changed. Check the new offer*. `shop.confirm` also refuses stale quotes. |
| Walking away | Leaving the 4 m radius closes the counter and drops any offer: *You walked away. Nothing was sold or bought*. The counter must be opened again. Proximity is measured on the confirm frame itself and passed to `shop.confirm`, which refuses an unverified or distant reading even if the controller's radius were mis-bound. |
| Clock faults | A missing tick, or one that goes backwards, closes the counter until the tick passes the last good value. An unknown game minute disables passes with a reason, while sales still work. A pass offer is dropped if the game minute goes back or becomes unknown. |
| Unknown ownership | A missing owner or session, a mismatch with the ledger, or a ledger that fails `shop.validate` keeps the counter closed (*Shop unavailable: save owner unknown*) and closes an open one. |
| Missions and eligibility | `mission=nil` (unknown) or `true` blocks and closes. `eligible` must be exactly `true`, and the host's `why` is shown. The counter never reopens by itself. |
| Competing app purchase | A phone purchase changes the ledger. The open offer is dropped on the next frame. If it lands after the commit was proposed, the host's compare-and-swap refuses the commit and the result is *Not saved*. |
| Pending claim | Every pass, upgrade and sale shows *Finish the wallet claim in ViceMenu first*. Selection still works. |
| Malformed host fields | The frame is copied and checked before any comparison or rendering. A tick that is not an integer in 0..`MAX_COUNT` is a clock fault. A game minute of the wrong type or range reads as unknown, which drops a pass offer. A `why` that is not short text is replaced, `mission` must be exactly `false`, and a frame or input list of the wrong type is ignored. Every field is exercised with bad values on every screen without a throw or a commit. |
| Duplicate submissions | While *Saving…* every input is ignored and no second commit is proposed, even when walking away. Until a commit settles, every pass, upgrade and sale row is disabled (*Last save not confirmed*), so nothing is ever retried or sent alongside it. An acknowledgement with a foreign token, or a second one, is ignored. |
| Settling a commit | At confirm the controller keeps only immutable text. That is the exact proposed ledger, the complete receipt (id, quote, kind, credit, debit and items) and the base's receipts and closed sessions. The tables handed to the host are never read back. **Saved** needs one of two proofs. The acknowledgement can carry exactly the proposed ledger, compared as a whole encoding, receipts and closed sessions included, because the fingerprint leaves those out. Or a frame's injected ledger, for the verified owner, can hold the identical receipt, with the base's closed sessions and newest receipts directly before it. Later revisions qualify too: a phone purchase after the sale, or a session rollover. **Not saved** needs proof that the commit cannot land: another receipt holds its number, or the host refused while the ledger is still at the base serial. **Not confirmed** covers everything else. It appears after 10 s without either proof, for example with no answer, an unverified owner, or a receipt that has scrolled out of the kept 16. It also appears when the ledger contradicts the base or holds a different receipt for the same quote (*Save needs review*). The controller keeps watching. A later answer or ledger settles it, as a notice if the player has moved on (*Earlier save confirmed: …*). |

## Host contract

```lua
local c = counter.new{shop=shop, catalogue=cat, counter={x=, y=, z=}}  -- counter position from the host
local view, effects = c:step(env, inputs)        -- once per frame
for _, e in ipairs(effects) do                    -- e.kind == "commit"
    local stored = host_apply(e)                  -- the host's own code
    c:acknowledge(e.token, stored)                -- stored = the saved ledger, or nil
end
```

- `env = {tick=, minute=, owner=, session=, state=, position={x=, y=, z=, verified=true}, mission=false, eligible=true, why=}`. `state` is the host's current E02a ledger. The controller never changes it.
- In the synthetic harness, `host_apply(e)` stores `e.state` only if `shop.encode(current) == e.base`. That is the whole ledger, receipts and closed sessions included, not just the fingerprint. It does so in one save that also persists ids, guard, past sessions and receipts (see [E02a persistence gates](../shop/README.md#persistence-gates-not-done-here)). It then acknowledges with the stored ledger. Anything else acknowledges `nil`. An answer may come late or never. The controller settles the commit from `env.state` as described under *Settling a commit*, and never resends it.
- With the [shared ledger](../shop/ledger/README.md), verify the base, recheck current eligibility and proximity, and pass `e.quote` to `ledger.confirm`. Never persist the proposed state directly. Acknowledge the stored state after readback. Reserve a nil response for a definite refusal. For an ambiguous write, wait for reliable readback and keep further spending locked.
- `env.state` must be the host's current ledger every frame, including while *Saving…*. It is the trusted source for settling a commit.
- `inputs` are edge events: `{key="up"|"down"|"accept"|"back"|"use", down=true|false}`, or `{key="pick", id=<row id>}` for menus that activate an item directly.
- `view = {screen, title, info, rows={id, label, enabled, reason, selected}, focus, prompt, notice, hint}`. `counter.text(view)` renders it as plain text.

## Binding to the in-game controls (pending)

From [ViceHook 0.9.0 lua-api.md](https://github.com/0x000NULL/vicehook/blob/d63705171535e75aede55a30ebcf7c2916a08893/docs/lua-api.md) and the local SDK natives.h. Not tried in game.

| Need | ViceHook 0.9 option | Gap |
|---|---|---|
| Position | `vh.native("ENTITY::GET_ENTITY_COORDS", vh.native("PLAYER::PLAYER_PED_ID"), true)` (verified-medium) each frame. Pass `verified=true` only when a vector came back. | The counter location must come from owner-approved candidates (E02). Not chosen here. |
| Clock | `vh.ticks()` for `tick`, main.lua's `clock()` for `minute` | — |
| Prompt and list | A `vh.page` rebuilt from the view: `page:info` for info lines, `page:action(label, fn)` per row sending `{key="pick", id=row.id}`, `page:open()` on use. Or draw the view from the phone DLL overlay. | ViceMenu gives no close or back callback. Keep the *Cancel* and *Leave counter* rows, and close the counter when the page is not shown. No world prompt API in Lua 0.9. |
| Use key and pad | `vh.hotkey` works only while the menu is closed, with a few free keys (`PAGEUP`, `PAGEDOWN`). `PAD::IS_CONTROL_JUST_PRESSED` and `DISABLE_CONTROL_ACTION` are verified-high in natives.h. | GTA VI control ids for A, B and the D-pad are not mapped in this project. |
| Mission | No Lua mission flag in 0.9. Plugins get `getFlowState` and `getFlowActiveNodes` (ViceHook changelog, unreleased). | Until a verified source exists, pass `mission=nil`, which keeps the counter closed. |
| Owner | Save ownership is unverified (S01–S06). | Pass `owner=nil` in real play until it is verified. |
| Eligibility | `PED::IS_PED_IN_ANY_VEHICLE` (corroborated) for *Get out of the vehicle*. Other conditions are the host's choice. | — |

So the counter cannot be enabled in real play until ownership, mission state, persistence and the location are settled. The offline flow is complete.

## Tests

`capabilities/counter/test.sh` runs 21 cases on the real catalogue and the merged shop.lua:

- **Display:** prompt only at the counter. List contents: credit, pass time, three shortfalls, capacity, upgrade, illicit and legal fish, and disabled-row reasons.
- **Selling:** one of two identical fish plus a Bass. Held A, saving state, spam during saving, walking off while saving, acknowledgement, receipt and list after.
- **Cancel and Back:** neither changes the ledger.
- **Walking away:** the offer is dropped. An unverified confirm position, and a mis-bound radius at 6 m, are refused by the shop.
- **Clock faults:** backwards and missing tick, unknown minute, rewound minute.
- **Ownership:** missing, foreign and changed mid-offer, plus a malformed ledger.
- **Missions and eligibility:** mission start mid-offer, unknown mission, ineligible and unknown eligibility.
- **Competing app purchase:** before the commit, and after it through compare-and-swap.
- **Pending claim:** before and during an offer.
- **Acknowledgements:** foreign, repeated and lost acknowledgements, and a real failure. An acknowledgement with a different ledger or without the receipt is refused.
- **Review regressions (PR #22):**
  1. Stored with no answer, even 90 s later, settles to *Saved*. No store and no answer gives *Not confirmed* after 10 s, with no commit sent while it is unsettled. Then a late store gives *Earlier save confirmed*, and a late refusal or a phone purchase gives *Not saved*. An unverified owner never settles it.
  2. The sale is proven by a later revision (a phone upgrade, or a session rollover). A receipt that scrolled out gives *Not confirmed*, never *Not saved*.
  3. A forged receipt with the same id, items and credit is not success, whether it arrives in the answer or in the ledger. The same holds for rewritten earlier receipts, an extra earlier receipt, a replaced closed session, a rewound serial, a rollover that did not close the session, and effect tables the host mutated. The harness's compare-and-swap sees history too.
  4. Every env field gets malformed values on every screen, including `minute="bad"`: nothing throws and nothing commits.
- **Pass and upgrade:** both bought at the counter.
- **Menu binding:** picks with the confirm delay.
- **Purity:** the injected ledger is never changed.
- **Random play:** 40 seeds × 300 frames of random keys, picks, walking, missions, missing or malformed clock and owner, and phone upgrades. Host answers are immediate, failed, missing with the commit stored, late, forged or lost. Credit always equals the start plus receipts minus phone debits. No fish is sold twice, and the controller never writes the ledger. *Saved* is only ever shown for a stored commit, and *Not saved* for one that never lands. Every commit the host still holds, other than the one unsettled commit, is ruled out by compare-and-swap. The run commits 21 sales, 28 passes and 12 upgrades, and shows 49 *Saved*, 5 *Not saved* and 1 *Not confirmed*.

**Mutation check (manual):** removing any of 16 guards fails a case. They are: held repeat, confirm delay, backwards tick, distance, unknown mission, mission, session match, stale view, pending lock, acknowledgement token, ledger match, receipt presence, lost-acknowledgement reconciliation, minute rewind, unknown eligibility and proximity recheck. Pruning sold ids from the selection is housekeeping only. Ids never return, so removing it changes no outcome.

After the review fixes, a second scripted pass removed each of 19 new guards. Every removal fails a case. The guards are:

- the exact-ledger answer and the complete-receipt compare;
- review on a same-quote receipt;
- the history checks: earlier receipts, closed-session prefix, closed-session count, rollover and rewound serial;
- absent only at the base serial, and refusal needed for *Not saved*;
- the owner check and the 10 s bound;
- blocking new commits while unsettled, and one answer per commit;
- minute, reason and mission cleaning, the closing-notice tick and non-table inputs.

The first set of 16 was not run again.

## Prior art · 15 December 2026

Searched GitHub for GTA VI shop, vendor, counter and prompt projects pushed since E02a, and reread ViceHook's API at its current head. Nothing was installed or run. No code, data or assets were copied, so NOTICE.md is unchanged.

| Source (pinned) | Mechanism | Decision |
|---|---|---|
| [leonida-patrol shop · 208b453](https://github.com/Zockernext/leonida-patrol/blob/208b45342d157b7efdd8906daaa0277b388da3f9/scripts/lib/leonida_patrol_shop.luau#L810-L860), GPL-3.0 | Showroom shop step. Input is ignored for a short delay after opening, keys are read as just-pressed edges, the shop closes when the car is driven away, and the opening press is kept from also closing it. Pays and saves in separate steps (rejected in E02a). | **Adapt** the ideas independently: opening delay as the confirm delay, edge detection, close on leaving. No code. |
| [ViceHook · d637051](https://github.com/0x000NULL/vicehook/tree/d63705171535e75aede55a30ebcf7c2916a08893), MIT | Lua pages, actions, hotkeys and natives. No world prompt or close callback in Lua. Plugin flow-state calls unreleased. | Binding table above. Nothing copied. |
| [phone-kit · 68df9af](https://github.com/dazacode/phone-kit/tree/68df9af4c6cd1683506b50d72fdfa47049b6f77d), MIT OR Apache-2.0 (P02 survey) | Pad events carry a repeat flag. B backs out one level. | Confirms the edge and back rules. VISE only. No code. |
| [leonida-undead · 00f37f5](https://github.com/ssyst3mfr/leonida-undead/tree/00f37f541214ad0e245109c656ca2a2af7d383a8), no licence asserted · [Disc Golf · 86434cd](https://github.com/extralifemike/gta6-discgolf/tree/86434cd9c56211200a1b495a36afda955b2c16cd), MIT · [SixM resources · 1160f0e](https://github.com/PlaySixM/resources/tree/1160f0ed73248d9915bbd5532467b84c2991b2fd), multiplayer, licence not asserted | Wave-mode points shop. Phone shop on VISE. Server shop examples. | No inventory sale against a receipt. Nothing to reuse. SixM is a multiplayer server framework and was not pursued. |

No public GTA VI mod sells inventory at a counter against a quote and receipt. The design here follows E02a and the project's own Keep acknowledgement.

## Integration gaps

- One shared ledger in main.lua (E02b), with ids, guard, past sessions and receipts persisted in the same save as the cooler. The host's compare-and-swap and acknowledgement must live there.
- An owner-approved counter location, a verified owner, a verified mission source and mapped controls, as listed in the binding table.
- Phone purchases should go through `shop.confirm` with channel `app` on the same ledger, as in the harness.
- A commit that is never answered and never shows up in the ledger stays *Not confirmed*, and the counter's purchase and sale rows stay disabled. That lasts until the host answers or the ledger moves on, for example through a phone purchase. Restarting the script drops the watch, because the ledger is the record. E02b should decide whether the host also gives up on unanswered commits after a bound.
- Root `./test.sh` does not run these tests yet, because this brief owns only capabilities/counter/. Add `capabilities/counter/test.sh` there when integrating.
- No game, controller or rendering check.

## Reproduce

```sh
capabilities/counter/test.sh            # Lua 5.4, from any directory
lua5.4 capabilities/counter/demo.lua    # scripted walkthrough; add -i to play on stdin
capabilities/shop/test.sh
./test.sh --phone
```
