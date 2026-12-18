# LOOP1 handoff · cash fishing trip

For the next agent (Claude or otherwise) picking up LOOP1. Read [LOOP.md](LOOP.md) (LOOP1 and shared rules), the [trip README](../capabilities/trip/README.md) and the [wallet, lure and map test](LOOP1-wallet-lure.md) first.

## Where things are

- Branch `feature/loop1-first-trip`, draft PR #43 against `main`. Never merge it, never edit the board. The base is local `main` 52ce8bb with unpublished prerequisites. Never reset to `origin/main`.
- Coordinator thread `b60757aa-cf06-4790-b044-b2b63be2241a`. Report the PR, head, live and simulated evidence, limitations and verified slot release there.
- The private atlas and shop candidates live under the ignored `captures/c02` of the main checkout. Read only. Never commit coordinates.
- Live tooling sits in a private guard folder beside `vodka-test` (`loop1-guard-*`). `prep.py` creates one fresh `loop1-trial-*` sibling and records `before.json`. `stage-trip.py REPO [--fresh]` builds the clean HEAD and stages it into that sibling only. `launch.py` starts it, `events.py` filters the hook log, `close.py` asks the window to close and `verify.py [--cleanup]` compares originals and removes the sibling once. `stage-trip.py` pins the expected trial DLL hashes. Update them only after rebuilding the DLL from the committed sources.
- Trial DLL: `CLUB_TRIP=1 CLUB_BUILD=$PWD/.build/trip ./build.sh`. The phone: `phone/build.sh` with the same build folder. Lua-only changes need no rebuild.

## Owner preferences (keep)

- One continuous controller session per launch, with a single numbered checklist. Prepare everything before inviting the owner. Don't launch for each small feature.
- Monitor only filtered logs. Don't capture the screen unless asked, because it burns tokens. The owner sends screenshots.
- Never restart while the owner is playing.
- Travel uses only native things: map navigation and purple area blips. Third-party panels only at shops and on the catch screen.
- Store happens on the game's own catch prompt (A Store, X off-book, B release). The licence lock shows there.
- Everything pays story cash now. Club credit was removed from the open-catalogue trip at the owner's request. Quests and upgrades come later.

## State at 84e55e9

| Feature | Evidence |
|---|---|
| Catalogue of 35 species, purple area per species, lure and cash price | Live at f3188f4 (three species switched on the pause map). Prices changed at 84e55e9 (replay only) |
| Store on the native catch prompt, hold animation closes, licence lock | Live at f3188f4 (one Northern Red Snapper). Request binding hardened at 9333e3e (offline) |
| Sales pay story cash through the wallet bridge (wallet.inc, one claim per sale, receipt.txt) | Offline replay with a simulated bridge. **First live test in progress (see below)** |
| Per-species cash price: guide x 6, +$2/lb, +25% above challenge weights, dealer +25% | [balance.py](../capabilities/trip/balance.py). Planning model only |
| Fast boat (Dinghy or Speeder 700 GT) spawned ahead in water | Offline. The owner liked a live Dinghy spawned through ViceMenu earlier |
| Large saltwater lure grant: `item_lure_l_salt_water` 0x4F815757 through the game's give-item task, inventory count logged | Hash found in the game's item catalogue (catalog_sp). Live grant untested |
| Map reveal grid | 59,592 live points, then the window closed. Full grid offline |

## Live session 18 December 2026 (84e55e9)

Fresh sibling, fresh ledger, Club starts empty. The first launch crashed on the boot screen at frame 162, before any script or Club code ran. Originals verified, then relaunched unchanged. Check the filtered log (`trip-events.log` in the guard folder) for `Club story wallet: supported`, `Club claim N: paid`, `Club paid $X`, `Trip lure count A B` and `Trip fast boat`.

What to conclude:
- **Cash:** `paid` with the WALLET line raised by exactly the sale is the first live Club claim. `review` or `blocked` means stop, keep the ledger and never retry. The HUD counter is known to lag until a real purchase (Kerosene cash notes).
- **Lure:** a raised count plus the lure on the wheel shows a grant in this session. Persistence needs a quit and reload of the same sibling without restaging. There's still no cash debit: the game's shop debit path is opaque, so the grant is free and no purchase is claimed.

## Next

1. Record the session result in the trip README and the PR. Then verify originals and clean up the sibling once (`verify.py --cleanup`).
2. If the claim paid: tune prices from real trip times (log timestamps between `Trip track`, landings and sales) and rerun `balance.py`.
3. Lure purchase for cash: either the game's own Prestige Firearms shelf, if the owner reports it offers the lure early, or deduct the price from the next sale payout before the claim. Never lower the wallet quantity directly.
4. Quests and upgrades after the loop is confirmed.

## Tests

`./test.sh`, `./test.sh --phone`, `capabilities/trip/test.sh` and `capabilities/payments/test.sh` all passed at 84e55e9.
