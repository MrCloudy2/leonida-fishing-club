# E01a · Keep reservation and acknowledgement

**Offline capability. Not wired into the Club or the native build.** A reusable
reservation and acknowledgement protocol between a native catch-screen prompt
and the Club's Lua state, with deterministic tests. No game, runtime, staging,
process or save access was used. Native Keep stays local and opt-in on the
private prototype branch.

| File | Role |
|---|---|
| [authority.lua](authority.lua) | Lua 5.4. The one authoritative reservation per landing, shared by native and phone. Commits the cooler entry once. |
| [keep.h](keep.h) | C++17. Native controller for the catch screen. Decides prompt, B injection, release hold and messages. No I/O. |
| [test.cpp](test.cpp) | Native decisions with a scripted transport, plus the failed-write reproduction. |
| [test_authority.lua](test_authority.lua) | Authority cases with synthetic messages and inventory. |
| [test_legacy.lua](test_legacy.lua) | Ticket expiry reproduced against the unchanged [Club/main.lua](../../Club/main.lua), then fixed. |
| [e2e.cpp](e2e.cpp), [serve.lua](serve.lua) | The real controller against the real authority over a faulty two-file transport. |

## Reproduce

From a clean checkout on Linux with a C++17 compiler and Lua 5.4:

```sh
capabilities/keep/test.sh   # also part of ./test.sh
./test.sh --phone
```

## The two prototype failures

Both reproduced before the fix. The prototype is local branch e01-native-keep at 4cc01dd (keep.inc).

1. **Unchecked write.** On A the prototype wrote the phone ticket to action.txt, logged
   "sent to the cooler" without checking the open, then held the release and injected B.
   With a failed write the fish is neither released nor stored. `test.cpp` models that
   decision order and shows it. The controller here never touches the release without a
   positive acknowledgement. With every write failing it stays vanilla, and a failed
   CONFIRM write times out into a cancel before anything is touched.
2. **Ticket replaced or expired before validation.** Club tickets are `run-ticks-revision`
   and every republish of phone.txt replaces them. An hour change, any other action or a
   licence refresh between screen open and A silently drops the request. A write just after
   the 90 s window is also dropped silently. `test_legacy.lua` shows both on main's Club, with a
   control that the current ticket keeps the fish. The native path now uses its own landing-bound
   messages instead of a view ticket. The phone's Keep ticket is bound to the landing. It survives republishing,
   and expiry returns an explicit `expired` reason.

## Protocol

Two single-line files in the Club folder, each replaced whole (temporary file, then rename):
`keep-request.txt` (native → Lua) and `keep-ack.txt` (Lua → native). Every line carries a
FNV-1a checksum. Both parsers require the exact field count and token shapes and ignore
anything else.

```
KEEP1 <OPEN|CONFIRM|CANCEL|STOWED|UNSURE> <session> <landing> <screen> <player> <nonce> <arg> <sum>
KEEP1 <ACK|HELLO> <session> <landing> <screen> <player> <nonce> <generation> <status> <reason> <sum>
```

- **Binding.** session is the process session from landings.txt. landing is the bridge's
  landing sequence, unique per session, so two identical fish are two landings. screen counts
  catch screens on the native side. player is the ped's two cells. The native side drops a
  screen whose ped is not the player's, or with no landing in the last 15 s that an earlier
  screen has not already used. A reply must match all five fields and the nonce. Lua binds a
  landing to the first screen and player that reserve it and refuses any other screen or player
  for that landing, also after an exit cancel. It never rebinds silently.
- **Landing order.** `landed` accepts only a sequence above every sequence seen so far. A
  replayed or older landing event is ignored, also after its record was pruned, so it cannot
  reopen a kept or released catch or supersede a newer reservation.
- **Deadlines.** Both sides apply their deadlines at the start of every event: each message,
  pad sample, release request, stow evidence, phone call and write. No decision depends on a
  periodic tick having run first. A retried request whose landing has moved on since its
  first answer gets the current state, not the cached `confirmed`.
- **Ordering.** Nonces rise per session. Lua ignores older nonces, re-acknowledges an
  identical repeat and ignores a different message under a used nonce. Each request is
  self-contained, so a CONFIRM that overwrote an unread OPEN still works.
- **Generation.** A Lua load announces a new generation with HELLO and ignores the request
  that was on disk when it started. The native side re-asks before confirmation and
  quarantines after it.
- **Crash.** A new process has a new session. Both sides ignore files from the old one.

## Transitions

| Native state | Event | Next | Effect on the game |
|---|---|---|---|
| — | Screen, ped ≠ player, no fresh landing, or busy | vanilla | none |
| — | Screen for the player and its landing | opening | OPEN sent. No prompt yet |
| opening | `ready` / `locked r` | ready / locked | Store on A / locked Store with reason r |
| opening | `vanilla r`, `denied r`, no answer in 1.5 s | vanilla | none. CANCEL on timeout |
| ready | Fresh A edge (a held A from the catch does not count) | confirming | CONFIRM sent. Nothing touched |
| locked | A | locked | ignored and logged |
| ready, confirming | B (release request for this ped) | released | release passes. CANCEL release |
| opening, ready, confirming | screen closed | exiting (0.5 s) | prompt removed. Nothing sent yet |
| exiting | release request for this ped | released | release passes. CANCEL release |
| exiting | 0.5 s without a release | cancelled | CANCEL exit |
| cancelled (before interference) | release request for this ped | released | release passes. CANCEL release |
| confirming | B down before the answer (A+B) | released | release passes. Late `confirmed` ignored |
| confirming | `locked r` (licence expired, cooler full) | locked | prompt locked. B vanilla |
| confirming | no answer in 1.5 s, also when the late answer is the next event | cancelled | none. CANCEL timeout |
| confirming | matching `confirmed`, screen open, no B | closing | prompt removed, B injected |
| closing | release request for this ped within 1 s | holding | request held back, hold ended (task clear) |
| closing | release for another ped | closing | that release passes |
| closing | late release | released | passes. CANCEL release |
| closing | 1 s, screen still open | cancelled | injection stopped. CANCEL no-effect |
| closing | 1 s, screen closed, no release seen | quarantined | UNSURE no-release |
| holding | stow evidence for this ped and landing | committing | STOWED sent |
| holding | 10 s without stow evidence, also when late evidence is the next event | quarantined | UNSURE no-stow |
| closing, holding, committing | new Lua generation | quarantined | UNSURE lua-reload |
| committing | `committed` / other | committed / quarantined | — |
| any | mission evidence before confirmation | vanilla | prompt removed. CANCEL mission |
| busy (outcome outstanding) | another screen opens | unchanged | that screen stays vanilla and its events are ignored |

| Lua landing state | Message or call | Next | Cooler |
|---|---|---|---|
| open | OPEN, all gates pass | reserved (slot held) | 0 |
| open/reserved | CONFIRM, all gates pass | confirmed, legality fixed | 0 |
| — | `landed` with a sequence not above every earlier one | ignored | 0 |
| bound | any message from another screen or player | unchanged, `denied wrong-screen/wrong-player` | 0 |
| any | OPEN/CONFIRM, owner or mission unknown, mission, wrong player | `vanilla`, an unconfirmed hold reopens | 0 |
| reserved | CONFIRM after the save owner changed | open, `vanilla owner-changed` | 0 |
| open/reserved | licence tier, clock, capacity incl. other holds | open, `locked` | 0 |
| reserved/confirmed/open | CANCEL release (also after an exit cancel) | released (final) | 0 |
| reserved/confirmed | CANCEL other | open (phone fallback allowed) | 0 |
| confirmed | STOWED, same screen, player and owner, before the deadline | committed | +1 |
| confirmed | STOWED after the owner changed | quarantined, review record | 0 |
| committed | STOWED again | committed | 0 |
| not confirmed | STOWED | quarantined, review record | 0 |
| confirmed | UNSURE, or any event 30 s after confirmation | quarantined, review record | 0 |
| reserved | offer lapses (90 s + 1 s grace) | open | 0 |
| open/reserved | phone Keep with the ticket issued for this landing | committed (phone) | +1 |
| any | phone Keep with a missing, empty, malformed or unissued ticket | `no-ticket` | 0 |
| confirmed | phone Keep | `busy` | 0 |
| released/committed/quarantined | phone Keep, OPEN, CONFIRM | refused with reason | 0 |

Outcomes: **B** releases as in vanilla. **A+B** releases. A press that arrives with B,
or B before the answer, never leads to interference. **Held A** from the catch is ignored
until A is released. **Loss** before landing has no landing. A landing without a screen
lapses with the offer and binds no later screen. **Screen exit** before confirmation waits
0.5 s for the release that the game sends after closing the screen. A release makes it final,
so the phone cannot keep a fish the player threw back. Without a release it cancels and the
phone fallback stays available. After interference an exit quarantines unless the release followed. The task clear and timers never count as stow.

## Integration points for a later opt-in build

- **Native adapter** (replaces the A path in the prototype keep.inc): own one `Controller`
  per process, created with the bridge session and `GetTickCount64()` as nonce base. From the create observer call `screenOpened` with the Throw Back ped and
  `PLAYER_PED_ID` cells and `landingFor` from the tracker's latest sequence and time. A
  script-created Keep prompt on the same screen is `missionEvidence`.
  Screen off is `screenClosed`. Call `releaseRequest` from the release-request observer and
  return early only when it is true. Sample the raw pad for `pad`. On the script fiber
  call `tick`, write `outgoing` to keep-request.txt by temp and rename, report the real
  result to `written`, read keep-ack.txt into `deliver` and apply `take()` effects. Hold one
  lock for controller calls and release it around file I/O.
- **Stow evidence** is the missing input. No verified signal exists. Candidates are the
  mission Keep path, an inventory delta or a stow animation event. Until one is verified,
  every native keep quarantines. That is intended: a task clear, the fish entity disappearing
  after it and timers are not evidence.
- **Club/main.lua**: create the authority with `session=run` and a fresh generation per
  load. Write `hello()` at start. Call `landed` after an offer is made. In `publish`, use
  `phoneTicket(ticket)` for the keep button and its reason text from `describe`. In the
  action handler, route `<ticket> keep` to `phoneKeep` and notify refusals. Each frame
  pass the request line to `handle` and write any result. Call `tick`. `store` appends the
  cooler entry with frozen legality and saves. `owner` and `mission` must return nil until
  S01/S04 provide a verified owner and mission state. The native path then stays vanilla
  by design. The phone path keeps today's simulated behaviour and refuses only a known mission catch.
  `player` is optional: Lua sees a ped handle, not the two cells. Without it the binding
  is enforced by the native check and by consistency of every later message with the OPEN.
- Show locked reasons with a lock icon and a translated text. The prompt keeps the prototype's
  global "Store" label while the "Keep" text table is not loaded.

## Remaining limits

- **Stow evidence** is still missing (see above). Native keeps quarantine until it exists.
- **Landing order across a Lua reload.** The authority is in memory, so a new generation starts
  from the first sequence it is given. On main the Club only passes landings above the sequence
  saved in club.txt, which blocks a replay of a catch kept before the reload. The module alone
  cannot, without production persistence.
- **Exit window.** The 0.5 s wait assumes the observed order (screen off, then the release in
  the same frame, 6/6 VODKA catches on the prototype). A later release still ends as released,
  but a phone Keep in the gap after an exit cancel would commit first. Needs a live check.
- **Owner** is compared by equality of whatever `owner()` returns. Its meaning comes from S01/S04.
- **Unbound screens.** A screen that opens while an earlier outcome is outstanding stays vanilla
  and its events are ignored. If it had a landing, that landing lapses with the offer and the
  phone fallback stays open for it.
- The Lua side cannot compare the player's ped cells (see `player` above).

## Compatibility and rollback

No change to club.txt, landings.txt, receipt.txt, the wallet bridge or its first three lines.
The phone ticket contract (`!ticket action|caption`, `ticket action` in action.txt) is
unchanged. Only the keep ticket's lifetime differs. Cooler entries stay `kept key oz legal`.
The landing id and source are available for S01's durable catch IDs but are not persisted
here. Reservations are in memory. A Lua reload loses them on purpose and the native side
quarantines anything it already touched.

Rollback: remove keep.on (prototype switch) or the two keep files. Stale files from an older
process are ignored by session. Uncertain keeps are review records, not cooler entries, so
disabling the capability leaves no partial inventory.

## Live acceptance matrix

Pending. Needs the live slot, a disposable VODKA profile and a build that integrates this
capability. Repeat on LarpCity before parity. Compare with a vanilla run each time.

| Case | Expected |
|---|---|
| Ordinary A, eligible | Store shown, one CONFIRM, B path closes the screen, release held, stow evidence, cooler +1, rod control returns, no fish left |
| Ordinary B | Vanilla throw, CANCEL release, cooler 0, phone Keep refused |
| Locked (no licence, 6/9/12 full) then B | Locked Store with reason, A ignored, vanilla throw |
| A+B, B before acknowledgement | Vanilla throw, no injection |
| A held through the catch | No request until a fresh press |
| Delayed Lua (Lua paused or busy) | No interference, vanilla B after 1.5 s |
| Failed request write (read-only file) | Vanilla, logged failure |
| Mission catch | No prompt, mission Keep unaffected |
| Fish lost, re-cast, second identical fish | New landing, no carry-over |
| Lua reload during hold | Quarantine, no cooler change |
| Game restart with files present | Old files ignored |
| Phone Keep before and after the screen | One item in total |

## Prior art and licence decision · 14 December 2026

No public GTA VI mod with a licence-aware Keep, inventory reservation or acknowledged
native action was found. Searched GitHub repositories and code, web results and mod
listings. See [research/prior-art.md](../../research/prior-art.md#e01a-keep-acknowledgement--14-december-2026).
Adopted ideas, no code: the VISE prompt ownership and generation rules (MIT), the ViceJobs
journal of results by id (MIT), and the existing Club session and sequence binding. The
ragetools native notes have no licence and were used only as a cross-check of names.
Nothing was imported. No NOTICE change.
