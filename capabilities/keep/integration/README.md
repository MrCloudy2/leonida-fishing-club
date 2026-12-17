# E01c · Licensed Keep through sale

**Offline integration. Not wired into the Club, the phone, the native build or any game.**

[keepsale.lua](keepsale.lua) is a reusable adapter. It joins the merged modules without changing them: the [E01a authority](../authority.lua), the [E02a shop](../../shop/shop.lua), the [E02b/e ledger](../../shop/ledger/ledger.lua) and the [E02c counter](../../counter/counter.lua). The native catch screen and the phone decide through one reservation per landing. A fish enters the cooler only through `ledger.keep`, with stow evidence for that exact landing. Phone, counter and reload all read the same `club.txt`, and every refusal leaves it byte-identical.

```sh
capabilities/keep/integration/walkthrough.sh   # one landing from locked prompt to sale and restart
capabilities/keep/integration/test.sh          # regression suite; all output in one temporary folder
```

| File | Role |
|---|---|
| keepsale.lua | Adapter: authority config, shop gates as reason tokens, idempotent ledger keep, phone model, counter host |
| world.lua, host.lua | Temporary Club folder with synthetic owner, area, counter position and stow, plus the line server for native.cpp |
| native.cpp | The merged `keep.h` controller against host.lua, over real `keep-request.txt`/`keep-ack.txt` files |
| test.lua | 23 Lua cases, including 30 seeds of random play with conservation checks |
| bridge.py, evidence.lua | Replay of the E01b fixtures with the merged replay.py, labelled by origin |

## Reasons shown on the native prompt and on the phone

`licence-N` (pass too low or none), `pass-expired`, `no-clock`, `area-unknown`, `area-closed`, `full` (confirmed holds count), `claim-pending`, `ledger-review`, and on the phone also `stow-unverified`, `mission`, `mission-unknown`, `owner-unknown`, `busy`, `kept`, `released` and `quarantined`. The texts come from `KS.describe`. A STOWED without ledger-acceptable evidence is quarantined as `stow-unverified` and sent to review.

## Host contract

```lua
local a = KS.new{modules=, storage=, catalogue=, session=, generation=, now=, minute=,
                 evidence={identity=, mission=, area=, stow=}, counterAt=, baseline=}
a:landed(seq, key, oz)          -- from the landing tracker
ack = a:request(line)           -- keep-request.txt line -> keep-ack.txt line or nil (retry)
a:tick()
offer = a:keepOffer()           -- phone button: ticket or reason
ok, why = a:phoneKeep(ticket)
view = a:counter(host, inputs)  -- host = {tick, position, eligible, why}
a:restartLua(gen, baseline)     -- new Lua load, same session
```

A `nil` ack means `store` could not prove the write. The native side resends the same nonce. Readback makes a lost ledger answer commit exactly once.

## Evidence (offline, 17 December 2026)

- `test.sh`: 23 Lua cases and 13 native cases. The native cases are B, A+B, missed and unanswered acks, failed request writes, hold without stow, mismatched stow, Lua reload, phone against native, mission, area and expired pass, owner change, and restart with stale files. The random play over 30 seeds made 165 keeps and 137 sales, with 206 quarantines and 242 session restarts. Credit always equalled the start plus credits minus debits of the stored receipts. No fish vanished, was duplicated or was sold twice. No released or quarantined landing reached the cooler.
- A manual mutation run removed 13 adapter guards one at a time. Every removal failed the suite. The guards are the stow pre-check, expired pass, unknown area, closed area, holds in capacity, readback after a lost write, phone stow, phone mission, the phone recheck, owner match, counter base, counter mission and the claim gate.
- The merged suites (`capabilities/keep`, `keep/trial`, `shop`, `shop/ledger`, `counter`) and `./test.sh` pass unchanged.

## E01b replay and the missing live signal

All 14 replayed fixture screens are synthetic. Only `synthetic-stow` gives a `stow-signal`, and `evidence.lua` never marks a replay row as verified. Fed as stow evidence, every row is quarantined, and the cooler stays empty. The walkthrough's stow is a test input and says so.

**Missing:** a live positive control with these four steps, in an intact segment:

1. The game's Keep prompt `0x1837D675` and its done callback appear for the screen ped.
2. Ped flag `1<<11` turns on.
3. Flag 32 stays off.
4. Screen-off follows.

The dinner-mission plan is in [trial/README.md](../trial/README.md#next-discriminating-experiment). No signal exists yet for a stow after the mod's held release in free roam. Until one is verified, the native path quarantines and the phone shows *Stow not verified*. Owner and mission providers (S01/S04) are still unverified as well.

## Not done here

Root `./test.sh` does not run this suite, and Club/main.lua does not use the adapter. Both are shared files outside this folder. main.lua's managed keep would call `a:phoneKeep`, and its counter host would call `a:counter`. No live check was made.

## Prior art and licence · 17 December 2026

Web searches for GTA VI mods that keep, stow or sell fish found only GTA V scripts. These were RDIAdvancedFishing (ScriptHookVDotNet, cooler storage) and libertylocked's Fishing Mod (ScriptHookV, sells fish). Neither has a reservation or acknowledged native action, and nothing was taken from them. The E01a, E01b, E02b and E02c surveys stand. No third-party code, data or assets were added, so NOTICE.md is unchanged.
