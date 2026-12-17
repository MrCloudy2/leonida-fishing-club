# E02f · One Club balance for counter and phone

**Offline. Opt-in host binding. Not enabled in real play.** [E02f](../../../tasks/E02f.md) connects the merged E02c [counter controller](../counter.lua), unchanged, to the packaged Club in the Club's own Lua state. [Club/main.lua](../../../Club/main.lua) is the only writer. The counter sells and buys against the same E02b/E02e ledger view as the phone app and the ViceMenu claim, so it shows one balance. No game, controller, launcher, wallet or real save was used.

| File | Role |
|---|---|
| [Club/main.lua](../../../Club/main.lua) | Reads the `vh.club_counter` binding. Steps the controller every frame while bound. Re-checks each commit and confirms the original quote through `ledger.confirm` |
| [package.sh](../../../package.sh) | Ships `counter.lua` flat beside main.lua in `mods/scripts/Club/` and in SHA256SUMS |
| [test.lua](test.lua) | 17 cases on the packaged script folder in a ViceHook-shaped sandbox. Synthetic owner, mission, stow, position, location and controller edges |
| [test.sh](test.sh) | Stages with `package.sh --scripts` into a fresh temporary folder and runs the cases. Also run by root `./test.sh` |

## Host binding

The Club looks for `vh.club_counter` with `rawget`, as it does for `vh.club_evidence`. ViceHook 0.10.1 provides neither. A host must install it in the Club's Lua state, for example a Club build of ViceHook. A separate Lua mod cannot, because each mod has its own sandbox. Without the binding, or on a legacy (unlinked) Club, or while the Club is in review, nothing changes. Not even `counter.lua` is loaded.

```lua
vh.club_counter = {
    location = function() return {x=, y=, z=} end,                -- configured counter point
    position = function() return {x=, y=, z=, verified=true} end,  -- player, measured now
    inputs   = function() return {{key=, down=}, {key="pick", id=}} end,  -- edges since last call
    eligible = function() return true end,                         -- or false, "Get out of the vehicle"
    show     = function(view, text) end,                           -- optional: draw the view
}
```

| Function | Called | Rules |
|---|---|---|
| `location()` | Once, when a managed view first exists | Three finite numbers (under 10⁷). Kept for the Lua state. If invalid, the counter stays off and asks again next frame. The Club holds no location of its own. |
| `position()` | Every frame, and again inside every commit | Only `verified=true` with three finite numbers counts. Anything else is *position unknown*. |
| `inputs()` | Every frame | At most 8 events. `key` is one of `up`, `down`, `accept`, `back`, `use`, `pick`. `down` is a boolean or nil, and `id` is a string of at most 80 characters. Fields are read with `rawget`. Other entries are dropped. The controller does the edge detection. |
| `eligible()` | Every frame, and again inside every commit | Must return exactly `true`. The second value is a short reason for the prompt. |
| `show(view, text)` | When the rendered text changes | The E02c view model and `counter.text(view)`. Optional. The Club draws nothing itself. |

Every call goes through `pcall`. Returned tables are read once with `rawget`, so a metatable never runs. If the counter step itself raises, the binding is switched off for the rest of the Lua state. The Club carries on, and the ledger decides about anything half-done.

Owner, mission and the game clock are not taken from the binding. They come from the Club's existing `vh.club_evidence` provider and `clock()`. `tick` is `vh.ticks()`.

The Club's main poll runs every 250 ms, but the counter step runs every frame. So the step checks the owner itself on every frame. Any unknown or foreign identity it sees halts the session exactly as the poll would: `club-hold.txt` is written for the session, and the Club goes to review. A short flicker of another owner, or of no identity, cannot be missed between polls (review #28).

## Commit path

The controller's effect carries the proposed ledger, receipt, base encoding and quote. The Club never stores the proposal. For each commit it:

1. refuses without writing if the Club is in review, or the view is locked or read-only;
2. re-reads the owner and halts for review if it changed;
3. refuses unless `e.base` is exactly the encoding of the Club's current view, and the claim is idle in both the Club and the ledger;
4. re-reads the mission (`false` exactly) and the host's eligibility;
5. measures the position again and computes the distance to the configured location. The proximity is stamped with the commit tick;
   - It also reads the game clock again, inside `pcall`. The reading must be an integer and must continue the Club's last good minute: not earlier, and at most 60 game minutes later. Otherwise a pass is refused. Sales and upgrades need no clock. A pass term starts at the minute measured at commit, never at the cached one (review #28);
6. calls `ledger.confirm(store, cat, view, e.quote, ctx)` on channel `shop`. The shop re-prices the original quote from the stored base, so a proposed balance is never accepted;
7. on success adopts the read-back view, so the phone and ViceMenu redraw at once. It acknowledges with that stored ledger only when it is the exact proposal, receipt included. A pass bought a game minute later has a different expiry. The controller then judges the ledger on the next frame and finds the receipt;
8. on a definite refusal, acknowledges `nil`. The next frame shows *Not saved. Nothing changed*;
9. on a stale snapshot (another writer), stops the Club for review and acknowledges `nil`. Nothing of ours was written;
10. on an ambiguous or uncertain write, reloads once. With the exact receipt in a continuing history it adopts and settles. Otherwise the Club goes to review and the commit is **not** acknowledged. The controller shows *Save not confirmed yet*, blocks every new commit and never resends.

While not usable, the counter stays closed with *Club needs review*. It still receives the Club's last adopted ledger, so an unsettled commit is judged instead of forgotten. The existing identity, journal, stow, pass, claim and save rules in main.lua are unchanged. Phone purchases still go through `transact`. Phone button tickets are reissued whenever the page is republished, so a counter commit makes an older phone press stale. The player presses again.

The base and claim checks in step 3 duplicate `ledger.confirm` and `shop.confirm`, which refuse a changed snapshot, a changed fingerprint and a pending claim. Removing them alone fails no case. They are kept as the brief's explicit commit checks.

## Tests

`capabilities/counter/host/test.sh` (from any directory):

- **Unchanged without a counter.** A bound legacy Club writes byte-identical club.txt, phone.txt and logbook.txt to an unbound one and shows no counter. A managed unbound Club is the E02e Club.
- **Full loop.** Earn credit from ten landings and buy Shore on the phone. Keep a stow-verified Bass. Walk up (prompt), open with Use, move with the D-pad and sell it once. The receipt is `r:111:n` with the fish id. The phone shows the new balance and an empty cooler at once, and the wallet header line equals the shared balance. Upgrade to 9 at the counter. A reload in the same session writes nothing and opens with the same credit. A new session continues from the same serial.
- **No pass and expiry.** Keep refuses without a pass. Shore bought at the counter allows the keep. Eight game days later the pass shows *expired*. Keeps refuse, the fish still sells and a renewal works.
- **Full cooler.** A seventh keep refuses until a counter sale frees a slot.
- **Duplicates.** An A held from opening the offer, a fresh A within 300 ms and A spam while saving give one receipt. A sold fish disappears from the list.
- **Cancel and Leave.** Nothing is written.
- **Competing app purchase.** An app upgrade drops the open counter offer on the next frame. A counter sale and an app press in the same frame apply once each, and the older phone ticket does nothing.
- **Walking away and remote sales.** Nothing opens at 12 m. The offer drops at 6 m. If the controller sees 1.5 m but the Club's own reading at commit is 9 m, the result is *Not saved*. An unverified reading never opens the counter.
- **Owner and mission changes.** Lucia, mission `true`, mission unknown and ineligibility close an open offer. Mission, unknown mission and ineligibility on the confirm frame itself (after the controller read its frame) refuse at commit. An owner change there stops the Club for review with club.txt untouched.
- **Pending claim.** Opening a ViceMenu claim disables every counter row. A claim opened between proposal and commit (re-entrant on purpose) refuses.
- **Stale write.** A second writer under the Club: *Not saved*, review, the outside revision kept.
- **Torn, failed and lost writes.** Torn: review, *Save not confirmed yet* and no further club.txt write across 40 frames of spam. A restart stays in review without a counter. Failed: review, cooler intact. Lost acknowledgement: the read-back holds the exact receipt and the sale shows as saved.
- **Simulated fish.** A legacy simulated keep imports as `legacy:111:1` and is listed as *Not bought here*. Sell stays disabled.
- **Review #28 · clock at commit.** The offer is open while the Club's cached minute is good, then the clock is unknown, raising, non-integer, backwards, more than an hour ahead or out of range on the confirm frame. Each is *Not saved*, with no receipt and $420 unchanged. A sale still works with the clock unknown. A clock 30 minutes on gives an expiry from 12:30, not the cached 12:00. The reviewer's repro is included.
- **Review #28 · owner on short frames.** Lucia, or no identity, for 10 ms between two 250 ms polls writes `hold 111` and puts the Club in review. Afterwards the counter stays closed and a confirm sells nothing. A landing after Jason returns is not credited. A same-session restart stays in review with no counter and club.txt unchanged. A new session continues from the last revision without the held landing. The reviewer's repro is included.
- **Malformed binding.** Nil, wrong types, NaN, huge values and a table that raises on access in position, inputs and eligibility, an unusable location and a raising `inputs`. Nothing throws or writes, and landings still count.

**Mutation check (manual, scripted).** Removing each of 12 host guards was tried. These 9 fail a case: owner re-check, mission re-check, eligibility re-check, re-measurement, read-back receipt, exact acknowledgement, review on stale, ledger while in review, and leaving unknown results unacknowledged. The base and claim re-checks survive, because the ledger refuses first (see above). The `pcall` guard around the step also survives: input sanitising already absorbs every malformed value the tests use.

For review #28, the 78f1762 main.lua fails both new cases. Three changes each fail a case: removing the per-frame owner check, passing the cached minute to the ledger, or dropping the continuity check. The explicit pass refusal on an unknown clock survives, because `shop.confirm` refuses a pass without a minute (*game clock unknown*).

```sh
capabilities/counter/host/test.sh
./test.sh --phone
```

## Prior art · 17 December 2026

A focused GitHub search for ViceHook and GTA VI shop or counter repositories pushed since 15 December. Nothing was installed or run. No code, data or assets were copied, so NOTICE.md is unchanged.

| Source (pinned) | Mechanism | Decision |
|---|---|---|
| [Brian's Boatworks & Marina · 3a071f1](https://github.com/sjackp/brians-boatworks-marina/tree/3a071f19e8769acb53cad8f0fe5c30f52b04e516), licence "Other" (not a standard licence) | On-foot marina visit, quoted price before confirming, phone requests. Native shop UI through VISE and an older ViceHook | Confirms quote-then-confirm on foot. Not reused: unclear licence, a different host |
| [Vice-Restoration · 13d5bfa](https://github.com/HailLucifer666/Vice-Restoration/tree/13d5bfac28c556617f0684fc78f605a8c722fa2c), GPL-3.0 | C++ addon with a car shop and separate wallet, garage and stock ledgers, tested headlessly | Not adopted. Separate files per feature, rather than one checked ledger with a single writer |
| [vicehook-lua-template · 96f6e79](https://github.com/0x000NULL/vicehook-lua-template/tree/96f6e7971af63a9901add18454c1b1ab0c1acfb6), MIT | Offline tests against a stand-in `vh` | Same approach as this repository's sandboxes. Nothing copied |

No public mod binds a walk-up counter to a shared, receipt-checked save. E02c/E02d prior art still applies.

## Remaining gates

- **A real binding.** No installed host provides `vh.club_counter`. E02g's trial measures the controller event mapping, a location candidate and the prompt. A production binding must come from the Club's own ViceHook build, in the Club's Lua state, after E02g reports.
- **Evidence.** The counter only runs on a managed ledger, so it inherits the E02e gates: verified owner (S01), mission source and stow evidence (E01) through `vh.club_evidence`. Today the Club stays legacy and the counter never appears.
- **Location.** It must be owner-approved. Nothing is configured here.
- **Rendering.** `show` hands over the view. Drawing, input capture without ViceMenu and preventing input from leaking into gameplay belong to the host (E02g).
- **Frame cost.** The step runs every frame while bound. Rows are only built while open, and `shop.validate` only runs within the radius. This was not measured in game.
- **Root suite.** Root `./test.sh` now runs this test after the E02d trial test.
