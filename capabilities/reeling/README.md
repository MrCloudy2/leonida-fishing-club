# F04a · Fishing skill, offline prototype

A recognized free-roam landing earns one unit of experience. Keeping and releasing count equally. Only active player reeling during a hooked fight gets a bonus. Rank changes take effect on the next cast. This is a Python 3.10+ standard-library model using synthetic data. It has no game, save, Club, phone or native bindings.

## Reproduce from the repository root

```sh
./capabilities/reeling/test.sh
python3 capabilities/reeling/skill.py
./test.sh --phone
```

The first command runs 18 progression tests plus the [F04b observation replay tests](observation.md) and the [F04c input-response tests](response.md). The last runs the existing regression suite including the offline renderer. It does not install or exercise this feature in the phone. The middle command prints the following provisional balance.

Landings | Rank | Bonus | Input | To next
---:|---:|---:|---:|---:
0 | 0 | +0% | 1.00x | 10
9 | 0 | +0% | 1.00x | 1
10 | 1 | +5% | 1.05x | 15
24 | 1 | +5% | 1.05x | 1
25 | 2 | +10% | 1.10x | 25
49 | 2 | +10% | 1.10x | 1
50 | 3 | +15% | 1.15x | 50
99 | 3 | +15% | 1.15x | 1
100 | 4 | +20% | 1.20x | MAX
101 | 4 | +20% | 1.20x | MAX

For example, the model scales a baseline of 1.375 to 1.65 at rank 4. At half input the modeled contribution goes from 0.6875 to 0.825. Zero input still produces zero. These are input calculations. Time to land, difficulty and effects on the game's fight simulation remain unmeasured.

## Progression contract

- [skill.py](skill.py) keeps rank calculation independent of event history. Only call `rank_for` with a trusted count. `History.summary()` returns structured fields or `None` if unbound. At the cap `to_next` is `None` and `phone()` returns `Rank 4 | Reel +20% | MAX`. Rank numbering starts at zero as in F04.
- The fixture supplies a verified owner key representing account, slot, lineage and character, a session and a trusted checkpoint per owner. A missing or rolled-back checkpoint invalidates the binding. Switching away and back invalidates the cast too. This follows the [S01 model](../../tests/ledger/ledger.py) conceptually. No production identity or checkpoint detection exists here.
- Submit a globally unique, stable catch ID assigned by a trusted producer. A landed, kept or released event must certify the landing itself. The first eligible event consumes the ID across all owners and sessions. Two equal fish with distinct IDs count twice. Never derive identity from species, weight or a timestamp. Rejected observations do not consume IDs. The producer must resolve conflicting evidence before admission.
- No credit for mission or uncertain eligibility, bites, losses, misses, sales, licence spending or expiry. Ambiguous installation-wide totals get zero credit. Preserve old records separately until individual eligible landings can be proven and replayed once. Never infer them from XP, cooler items or wallet totals. The in-memory ID set grows with accepted events and disappears on process exit. Future integration needs transactional deduplication and recovery with the ledger.
- Other skills can derive separate summaries from the same accepted events. Keep future equipment and specialization modifiers separate from earned rank. Resolve any combined limit once at cast start and retain one writer. No stacking policy or extra perks are implemented.

## Simulated adapter

[simulator.py](simulator.py) gives the adapter access to one coefficient. The caller supplies verified context, input and hooked state. Unknown build, disabled feature, unknown ownership, another controller, mission or unverified profile prevents activation. A positive finite baseline must be available. The caller must attest it is clean. The model cannot identify an already modified, untagged baseline.

1. Call `begin` once for a new cast or use `with reel.cast(context)`. Capture the current summary and baseline. A repeated begin cannot replace an active snapshot.
2. Feed fresh context to `sample` for every input transition. It returns the effective coefficient. Positive player input while hooked uses baseline × multiplier. Idle, payout and lure retrieval restore the baseline. Rank zero never writes. The adapter has no access to fish pull, struggle, tension, snags, line breaks or escape.
3. Call `stop` on disable, exit, profile changes, interruption and before reload. Scoped use also cleans up on exceptions. Invalid context at the next sample ends the cast. The caller must stop immediately when samples cease. Re-enabling requires a fresh cast.
4. Every simulated write creates an immutable reading. Only the exact reading written by this adapter can be restored. Any intervening write, even to an identical number, forfeits control. A fresh adapter refuses a slot left owned after an unclean reload. It cannot safely restore that orphan. Real game floats have no such owner tag or generation. Equal values alone cannot establish ownership.

See [research and the proposed live trial](research.md) for what can transfer. The smallest later test is a matched vanilla, rank-zero and rank-four comparison on a disposable free-roam profile with identical input, lure, location and frame cap. Repeat each condition and verify ordinary losses, zero input, restoration and conflict refusal before widening scope.
