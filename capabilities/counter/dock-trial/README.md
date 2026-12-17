# E02g · Dock trial

Opt-in, one player, one free-roam session. Stand still on foot at a clear spot
with other UI closed. Press **Page Down** to place the supplier there. The
first valid reading fixes the spot for the session. No default coordinates,
route calls, entity spawning, save operations, Club files or wallet interface.
The label **DOCK TRIAL / Synthetic only** applies to all prices and receipts.

| Input | Effect |
|---|---|
| Page Down | Place once, then resume at the same spot after yielding input |
| Page Up | Hide only the temporary pink objective dot. Shopping stays available |
| Walk within 4 m | After 150 ms with neutral navigation buttons, request capture and show Use |
| D-pad right | Use, without opening ViceMenu |
| Up / down | Previous / next list row |
| A | Select, then release and press again after 300 ms to confirm. Continue from a receipt |
| B | Cancel offer, return from receipt, close list, or pause capture at Use |
| Walk out | Close and drop any quote. Return with buttons released to see Use again |

The ASI embeds [E02c](../counter.lua), [E02a](../../shop/shop.lua), the Club
catalogue and the [E02d](../trial/ledger.lua) in-memory host. Test values include
owner, session, mission false and minute zero. Start with $400, Shore, 260 XP
and four sample fish. Only the exact quoted base can advance. Closing the game
discards it all. This is separate from the shared ledger host.

## Input and ownership limits

* The script fiber reads both player entity cells, coordinates and vehicle state.
  Invalid or missing positions never open the counter. Each frame uses the
  current measurement, including confirmation. Disconnect, focus loss and
  detected UI conflicts require deliberate resume. A ped change or tick gap
  over five seconds retires the trial without calling removal on an uncertain
  ID. No save loads, character switches or plugin reloads during a trial.
* M02 resolves optional exports. Missing add/remove or failed creation leaves
  the prompt usable. Page Up calls hide on that instance only. Removal failure
  retires ownership. ViceHook owns cleanup on plugin reload. Its registry is
  global, so this cannot establish ownership through a reload or ID reuse.
* ViceHook merges pads. Use one controller. The game block covers **all four
  D-pad buttons and A/B**, even at Use. It takes effect at frame end. Sticks
  remain live. A held edge cannot repeat or cross into a second action. The
  adapter drains held navigation on exit. Block requests are not proof that
  VODKA suppressed gameplay. Test Up for phone leakage and A/B for movement.
* End, RB, Menu/View, Esc, keyboard Up, F10, a detected mobile task and
  uncovered D-pad Up suspend shopping. B at Use releases capture for a phone
  check. Close other UI before pressing Page Down again. The mobile task is
  corroborated only. No authoritative menu or phone focus query exists here.
  Other plugins still see raw buttons. The keyboard bindings assume the V01
  INI. No console, simultaneous controls or remapped bindings during testing.

## Reproduce offline

From the repository root, use the [Windows toolchain](../../../docs/development.md)
and an existing clean V01 build with the exact local hook and menu fingerprints.
The script checks those hashes and downloads only the pinned Lua source on a
cache miss. It writes under .build/dock and never installs or launches.

```sh
./test.sh
lua5.4 capabilities/counter/dock-trial/test.lua
CLUB_ENV=/path/to/env.sh V01_BUILD=/path/to/.build/release capabilities/counter/dock-trial/build.sh
(cd .build/dock/package && sha256sum -c SHA256SUMS)
```

Use the package alone on a disposable isolated runtime, retaining the V01
ViceMenu.ini. Do not overlay a working Club installation. The Club hook
requires scripts/Club/main.lua to start its journal and wallet. The trial omits
that directory and the custom phone renderer. The ordinary game phone remains
a control conflict to check.

## Focused reuse check · 17 December 2026

* [ViceHook 01ab183 input](https://github.com/0x000NULL/vicehook/blob/01ab1838b89446963f27db5faad2a047b6cb1138/src/input.cpp)
  masks navigation through XInput and hooked SDL reads for up to 500 ms after
  the last request. [ViceMenu](https://github.com/0x000NULL/vicehook/blob/01ab1838b89446963f27db5faad2a047b6cb1138/menu/menu.cpp)
  consumes RB + right independently. Use the supported SDK on the script
  fiber, including M02 because of [issue 58](https://github.com/0x000NULL/vicehook/issues/58).
  The [newer release](https://github.com/0x000NULL/vicehook/tree/253970c86cd931351a26370b34de96e5970820dd)
  is outside V01. No upgrade. See [component notices](NOTICE.md).
* [ViceJobs 04a22cd](https://github.com/Picerus/ViceJobs/blob/04a22cdf5e4a2412c0dda1bfebfa41deb7beaebd/mod/main.lua)
  checks an experimental horn input and moves a remembered marker, hiding
  it by scale. Reviewed its MIT licence and separate data notices. Reject
  remembered handles and scale hiding given [M01](../../markers/README.md).
  No copied code, coordinates or assets.
* GitHub ViceHook controller, GTA6 shop and gamepad issue searches turned up
  no verified shop capture adapter. The gta6mods.sh listing timed out.
  Kept the E02c edge rules and E02d synthetic inventory. No external mod installed.

## Evidence · 17 December 2026

**Offline.** The commands above passed before staging and after the display
follow-up. The main suite includes M02 lifecycle and unavailable-export cases,
the existing counter and trial regressions, and 53 Python tests. The dock
replay checks held entry and confirm, competing buttons, cancel, leaving on
confirm, loss of position, disconnect, suspension, re-entry and three receipts
(Coastal, nine slots and one Bluegill). Final synthetic credit $110. Windows
x64 build, exact three-file mod list and package checks passed. The first
packaging attempt rejected an extra import library, now written outside mods.

**Live.** One watched session at `3548fe3`, VODKA 0.7.5
`926b76cb0a93-20261215054955`, Xbox Series 1.0.2.1, Series S mode, Proton
Experimental, XInput, LARP_TRAINER=1, CLUB_PHONE=0. Loaded one V01 Club hook
and the official ViceMenu 0.10.1 with the [V01 hashes](../../../research/vicehook.md).
DockTrial.asi SHA-256
`ceee19279eb49e32ae9b639e0f68672ac81991840a6983333b8b69e6188b1581`.
Verified the mapped files against the package, including shadow copies after
one plugin reload. Zero ViceMenu Lua mods. No fishing, mission, payment,
manual save, load or route operation. Private evidence consists of the E02g
checkpoint, mapped file check, trial hook and VODKA logs and owner reports.

1. The owner chose the grass on the landward approach to the short dock at
   Key Lento, near the steps. Two explicit placements about one metre apart
   across separate plugin lifetimes. Coordinates remain private. Treat this
   as a candidate for another test. No production location decision.
2. First placement showed Use. Walking out hid it at 4.02 m. Opening the
   map suspended input. After explicit resume, right opened the list at
   2.88 m. Up/down changed focus. A twice upgraded six slots to nine exactly
   once ($400 to $300). Offshore was refused at 240 XP short. B closed the
   list and another B paused capture. The owner reported no input leak.
3. **Failed return.** After a long focus change the owner saw no prompt.
   The ownership guard retired the first trial and left the pink dot visible.
   That build logged a single reason for either ped change or a tick gap over
   five seconds. The exact trigger is unknown. A controlled Insert reload of
   just the same two verified plugins cleared the dot and reset the synthetic
   host. No DLL replacement. This reset is unsuitable for shared play.
4. Second placement showed Use. Right opened at 1.01 m. Down selected Coastal.
   A held for 1,419 ms produced one offer, no receipt. B cancelled. Walking
   away with the list open closed it at 4.05 m. Re-entry showed Use at 3.61 m.
   Page Up returned successful marker removal. The owner confirmed the dot
   disappeared and Use still worked. Two opens at 2.40 m without a marker.
   End opened ViceMenu and keyboard Up opened the stock phone in separate
   checks from Use. Both suspended capture. No second transaction.
5. The guarded launcher used fresh verified copies of runtime, prefix, data
   and warmed cache. The watched launcher ran directly to keep the phone
   installer from copying in Club files. The disposable INI gained only
   walkOnWater=0. Ordinary window close returned success with the known
   suspension timeout. No first-chance exception or ERROR lines. After
   services and prefix users left, one restore matched all 224,347 tree
   entries, hashes and links, the launcher files, package, game listing,
   play log and latest-session link. Slot released. No upgrade or promotion.

**Limits for integration.** The final source adds end padding for Wine GDI
clipping and notifications for refused placement and retirement, with separate
log reasons. These display changes were cross-built only. Focus loss can
still end a trial. Keep a single writer outside this adapter. Before enabling
a persistent counter, verify ownership, mission state and modal input focus.
Next test a sale and pass confirmation with another marker and an existing
route present, checking that both survive. No live evidence for those purchases,
other marker owners, missing exports, the Club phone, other controllers,
LarpCity or recovery across loads. No claim of exclusive pad capture.
