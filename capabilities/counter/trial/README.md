# E02d · Live supplier counter trial

**Opt-in trial. Synthetic ledger. Not wired into the Club.** [E02d](../../../tasks/E02d.md) binds the
merged E02c [controller](../counter.lua) and E02a [shop](../../shop/shop.lua), unchanged, to a
temporary ViceMenu page in a separate Lua mod, `CounterTrial`. It holds one clearly marked synthetic
ledger in memory. It never writes the Club, the game wallet, real inventory or a save. Its only file is
`trial.log` in its own folder.

| File | Role |
|---|---|
| [main.lua](main.lua) | The ViceMenu mod. Loads the modules with `vh.read_file` and `load` (the sandbox has no `require`), measures the player, builds the page from the view each time it changes and acknowledges commits from the in-memory host. |
| [ledger.lua](ledger.lua) | The synthetic ledger (owner `SYNTHETIC-TRIAL`, $400, 260 XP, Shore pass, two identical Bluegill, a Bass, an illicit Pickerel) and a compare-and-swap host. |
| [selfcheck.lua](selfcheck.lua) | Scripted checks on the real controller with synthetic positions. Runs offline and again inside ViceMenu at load. |
| [test.lua](test.lua) | Runs main.lua under a fake `vh` in a ViceMenu-like sandbox (restricted `os`, no `io` or `require`). |
| [build.sh](build.sh), [test.sh](test.sh), [manifest.ini](manifest.ini) | Package from the pinned ViceHook 0.9.0 release zip (digest checked) and offline test. |

```sh
capabilities/counter/trial/test.sh
VICEHOOK_ZIP=…/ViceHook-0.9.0-windows-x64.zip capabilities/counter/trial/build.sh   # .build/counter-trial/package
```

## Binding

- **Counter position.** *Place counter here* (page action, or PAGEDOWN with the menu closed) stores
  the player's position from `PLAYER_PED_ID` and `GET_ENTITY_COORDS`. The counter is that point, with
  the shop's 4 m radius. There is no marker or world object, and it is forgotten when the script stops.
  A failed or empty reading is "position unknown", never the origin.
- **Each frame.** The page passes these values:
  - `tick` from `vh.ticks()`;
  - `minute` from the game clock, as in Club/main.lua;
  - the measured `position`;
  - `eligible=false` with *Get out of the vehicle* from `IS_PED_IN_ANY_VEHICLE`;
  - test values for `owner`, `session` and `mission=false`.

  The page says so on its first lines. These test values are not verified game state.
- **Controls.**
  - Each row is a `page:action` that sends `{key="pick", id=…}`.
  - *Use the counter* and *Continue* send an A edge.
  - *Cancel* and *Leave counter* are rows, because ViceMenu has no back callback.
  - A test toggle feeds an unverified position, to exercise "position unknown".
- **Commits.** Every commit goes to the in-memory host. The host stores it only against the exact
  ledger it was quoted from, and is acknowledged at once. Each commit is logged with the ledger summary
  before and after.

## Offline results

`capabilities/counter/trial/test.sh` and the packaged copy pass. The scripted checks cover:

- the initial Use prompt at the counter;
- unknown position;
- 12 m out of range;
- opening at 3.5 m and closing at 6 m;
- an offer showing credit before and after;
- Cancel and Leave changing nothing;
- early and held confirms ignored;
- one confirmed sale, with credit after equal to credit before plus the receipt;
- the sold fish leaving the cooler;
- a repeated Confirm committing nothing;
- the cooler upgrade (6 → 9) and the Coastal pass;
- a ledger that is still valid at the end.

The fake-`vh` test covers placement at the measured position, the page labels, a vehicle, failed
coordinates, Remove, and confirms that only `trial.log` is written.

## Prior art · 15 December 2026 (targeted)

| Source | Revision | Finding | Licence | Decision |
|---|---|---|---|---|
| ViceHook Lua API | [d637051](https://github.com/0x000NULL/vicehook/blob/d63705171535e75aede55a30ebcf7c2916a08893/docs/lua-api.md) against the pinned 0.9.0 | Still no page close or back callback and no world prompt in Lua. 0.9.1 adds only model change functions. | MIT | Keep the Cancel and Leave rows and stock 0.9.0. Nothing copied. |
| ViceHook 0.9.0 release | `ViceHook-0.9.0-windows-x64.zip` sha256 `3816da41…` (GitHub asset digest) | Stock ViceHook.dll and ViceMenu.asi, as F04c used. | MIT, NativeDB CC BY 4.0 | Shipped unmodified in the trial package with its LICENSE and NOTICE. |
| E02c survey | see [counter README](../README.md#prior-art--15-december-2026) | leonida-patrol's opening delay and edge reading. | GPL-3.0 | Already adapted as ideas only. No change. |

## Live results · VODKA 0.7.5, 15 December 2026

Two staged attempts, each on fresh disposable copies of the data, Proton prefix, runtime and shader
cache, through the guarded launcher with an offline story save copy. Both packages contained only
ViceHook, ViceMenu (original ViceMenu.ini) and `CounterTrial`, with no Club mod and no phone DLL.

**Attempt 1, stock ViceHook 0.9.0** (release DLL `09a195f4…`):
- The title needed an A press, which the owner gave. Loading continued, but gameplay stayed black at
  1 draw per frame, and ViceHook never got a game script thread, so no Lua ran.
- The boot logs were identical to E01b up to that point.
- Stopped (Result=success) and restored.
- The cause is unknown. A single failed launch cannot establish incompatibility with VODKA 0.7.5.

**Attempt 2, Club-built ViceHook** `d1d4e65e…`: rebuilt byte for byte from the E01b trial at ea3bcfa,
with no Club folder and no `keep-trial.on`. Free roam was reached without input and the Lua mod loaded.

| Check | How | Result |
|---|---|---|
| Scripted checks in ViceMenu's Lua | at load | 17 of 17 passed, with the real game minute |
| Placement | owner, PAGEDOWN | counter stored at the measured player position, radius 4 m, game minute known |
| Initial position | owner | closed view offered *Use the Club counter*; Use opened the list |
| List | owner | $400, Shore 2d 1h left, cooler 4 of 6, XP 260, Shore *Held*, Offshore *240 XP short*, upgrade $100, illicit Pickerel *Not bought here*, two Bluegill and a Bass |
| Confirmed sale | owner | one Bluegill. Offer showed $400 → $410. One commit, receipt `r:e02d:1`, credit 400 → 410, `e02d:12` left the cooler, serial 0 → 1 |
| Cancel | owner | a second Bluegill sale offer, Cancel: list again, no commit |
| Out of range | owner | walking off closed the list with *You walked away*. Back in range the prompt returned |
| PAGEDOWN while the list was open | owner | logged as a repeated Use and ignored |
| Pass time | log | *Shore 2d 1h* → *1d 23h* as the game clock ran |
| Leave, position unknown toggle, held Enter, pass and upgrade purchase | — | **not exercised live**; scripted and offline only |

Owner report: all as described. They sold first and cancelled afterwards. No first-chance exceptions
in play.log. Teardown Result=success. After each attempt all four original trees matched their
manifests (hashes, file sets, links), play.log and sessions/latest were restored, the game folder
listing was unchanged and the original ViceHook is installed. The slot is released.

## Gaps

- **Controls.** The ViceMenu page needs the keyboard (End or F4 for the menu, PAGEDOWN). There is no
  controller binding or world prompt, and no close callback, so an open list stays open while the menu is
  closed until the player walks away.
- **Placement.** The counter is a point at the player. There is no prop, marker or chosen location, and
  it is lost on reload. A real counter needs an owner-approved place (see below).
- **Integration.** The owner, session, mission and eligibility values are test values. The ledger is
  synthetic and acknowledged at once by an in-memory host. The production writer, save identity,
  mission source and wallet stay with E02b, E02e and S01–S06.
- **Runtime.** Stock ViceHook 0.9.0 showed a black screen on VODKA 0.7.5 once. The Club build worked.

## Toward a real in-game counter (owner design decision)

| Piece | Evidence | Effort |
|---|---|---|
| A fixed place at a real shop or dock counter | Proximity is already measured live | Small: pick coordinates with the owner and store them |
| A visible prop or map marker | ViceHook SDK `spawnObject` (0.9); map markers through M01 or ViceHook #49 (merged, unreleased) | Moderate: respawn per session, clean up, check reloads |
| A world prompt (*Use counter* on a button) | Prompt natives work on the catch screen from a native script fiber (E01); outside that context, unverified | Research risk: may not draw outside fishing |
| Menu or panel | This ViceMenu page works now; an overlay panel through the native hook is feasible | Small to moderate |

Offline review added checks for invalid coordinates, missing player or vehicle state, malformed clock values and queued input across placements. These changes have not been retested in game.
