# Phone app SDK · P01 and host integration · P02

P01 wrote [phone/sdk](../../phone/sdk) as pure Rust logic. **P02 compiles it into club_phone.dll.** build.sh copies lib.rs next to apps.rs as `phone_sdk.rs`, and apps.rs uses it for registration, focus, suspend, refresh and acknowledged writes. The invitation state machine is compiled but unused. Offline only: no game, launcher, port, save or controller was used. See [host integration](#host-integration--p02), the [invitation spec](invitation.md) and the [survey](research.md).

| File | Role |
|---|---|
| [lib.rs](../../phone/sdk/lib.rs) | Registry, view grammar, navigation with focus by key, host capture and action routing, invitation state machine. No I/O and no app names. |
| [tests.rs](../../phone/sdk/tests.rs) | 34 tests: registration, duplicates, malformed files, reserved folders and case aliases, focus, repeated labels, replaced tickets, safe actions, replays, hijack attempts and eight invitation traces. |
| [fixtures](../../phone/sdk/fixtures) | Synthetic registries, a generic *Tide Board* demo view, a forged view and invitation traces. |
| [test.sh](../../phone/sdk/test.sh) | Needs only rustc with edition 2024. Run by `phone/test.sh`, so by `./test.sh --phone`. |
| [apps.rs](../../phone/apps.rs) | The host. `Runtime` reads the registry and views, maps phone input, calls the SDK and writes `action.txt`. `start()` only drives it from the phone module and renders. |
| [host_test.rs](../../phone/host_test.rs) | Ten host scenarios on throwaway mods trees under `.build/phone-host`, through the real `Runtime` and file system. |
| [host_club.lua](../../phone/host_club.lua) | Runs the unchanged Club/main.lua against a real Club folder with a synthetic clock and wallet, so host and Lua exchange phone.txt and action.txt as in game. |

`./test.sh --phone` also draws the Club views and the demo through the host into `.build/phone-test/check.png` and `demo.png`.

## Register an app

The registry stays `mods/phone-apps.txt`. A first line of `#phone-apps 2` selects the new format. Each further line is one app:

    #phone-apps 2
    id=club|title=Fishing Club|dir=Club|view=phone.txt|actions=1
    id=tideboard|title=Tide Board|dir=TideBoard|view=view.txt

| Key | Rule |
|---|---|
| id | Required. `[a-z0-9_]`, 1–23 characters. Stable identity for focus memory and diagnostics. |
| title | Required. Printable ASCII, 1–18 bytes. |
| dir | Required. One folder under mods/scripts, `[A-Za-z0-9_-]`, 1–48 characters. No dots or separators. |
| view | Required. `<stem>.txt` with the same stem rule. |
| actions | Optional, `0` (default) or `1`. Allows confirmed rows to reach `<dir>/action.txt` and nothing else. |

Blank lines and `#` comments are ignored. The SDK knows no app by name. The host build passes a `Legacy` policy, which only tests.rs defines today. It holds the default tiles and the approved action bindings, here `("club", "Club/phone.txt")`.

### Trust boundary

phone-apps.txt and every view file are untrusted: any mod or user can edit them. Only the host policy compiled into the DLL can grant actions in a reserved folder, meaning a folder that contains a bound view. Within a reserved folder, actions need the exact bound id **and** the exact view spelling. Entry order does not matter, so an entry registered first or alone gets no Club actions.

| Entry | Result |
|---|---|
| `id=deals`, `dir=Club`, `actions=1` (first, alone or later) | Registered read-only (`ReservedFolder`). The real Club still fills a free tile. |
| `dir=CLUB`, `club/PHONE.txt` and other case aliases | Read-only (`ReservedFolder`). Windows folds case, so the folder and view are compared without it. Only the exact spelling is granted. |
| `id=x`, `dir=Club`, `view=phone.txt`, `actions=1` | Read-only. It shows the real Club view but cannot send. It also takes the view, so the default Club tile is not added. |
| `id=club` with any other folder or view | Refused (`ReservedId`), so the bound id cannot be squatted. |
| A second action owner in any folder, case-insensitive | Read-only (`ActionsOwned`). |

Actions from a read-only app are refused in the host. An app with actions can only write `<its dir>/action.txt`. Club/main.lua then still checks the ticket against its own current view. This layer limits who can reach the Club request file. It does not protect against code already running with the user's rights.

### Versioning and malformed files

| Input | Result |
|---|---|
| File absent | Host defaults, as now. |
| No header | v1, parsed like apps.rs: line *n* is tile *n*, an invalid line falls back to that tile's default. Identity follows the view path, as in apps.rs. The exact bound path keeps its id and actions, even with a renamed title or on tile two. A case alias or another file is read-only, as apps.rs's exact path check already makes it. Other custom lines get `v1_slotN`. One deliberate difference: if both tiles show the bound view, apps.rs lets both write, but here only the first owns actions. |
| `#phone-apps 2` | Each entry checked alone. A bad entry is reported with its line number and skipped. |
| Unknown key, repeated key, bad flag | Entry refused. An unknown key may be a newer capability, so the host fails closed. |
| `#phone-apps 3` or a bad header | Whole file refused, host defaults used. The host never guesses at a newer format. |
| Over 4 KiB, not UTF-8 | Whole file refused, host defaults used. A UTF-8 BOM and CRLF are accepted. |
| Fewer than two valid apps | Free tiles take host defaults that do not clash by id, view or action folder. |

### Duplicates and capacity

The first valid entry wins. A later entry with the same id or the same `dir/view`, compared without case, is skipped. A second entry asking for actions in a folder that already has an action owner stays registered read-only. Reserved folders follow the [trust boundary](#trust-boundary) whatever the order. FruitBasket replaces an app with a later one of the same slug. That suits an installer, but a hand-edited file needs a stable winner. The host keeps eight apps. The renderer has two tiles, so the first two valid apps get them and the rest are reported as having no tile.

## View format

Unchanged from [phone/README.md](../../phone/README.md#create-an-app): `@` tabs (five at most), `>` entries with detail lines, `!id|caption` buttons, `# ` labels, `>~` locked rows, 16 KiB per read. The SDK parses the same grammar without layouts. apps.rs still keys layouts and copy on Club tab names: Overview, Species (X sort and its summary line), Cooler, Quests and Competition shown as Cup. Every list also shows “*n* / *m* discovered”. A generic app gets the default layout, as the demo render shows. A later v2 view could declare these with directives instead of tab names. That is not implemented.

## Input and focus

| Input | Controller | Keyboard | Effect |
|---|---|---|---|
| Tabs | D-pad left / right | Left / right | Leaves a detail, drops a pending confirmation and lands on the tab's remembered row. |
| Move | D-pad up / down | Up / down | Moves through entries or buttons. In a detail it changes the shown entry. Drops a confirmation. |
| Accept | A | Enter | Opens an entry, arms a button, then confirms it. Held repeats are ignored. |
| Alt | X | X | Reserved for sorting. Held repeats are ignored. |
| Back | B | Escape | Cancels a confirmation, then leaves a detail, then closes the app. |

Focus is held by key, meaning the entry name or the button's action id, not by index. After a refresh that reorders a list or swaps buttons, focus stays on the same item. Back from a detail lands on the entry shown. Each tab remembers its row. Reopening within a session lands on the last tab and row, without the detail. The one exception is the first open after the invitation, which lands on the first tab and first item. When the app closes by B, or the game suspends it, the host stops capturing input. Every key then passes through to the phone and game. Disabled buttons never arm.

## Safe actions

- Two separate presses of A on the same enabled button. A held A cannot confirm.
- Any move, tab change, B, close, suspend or refresh that removes or replaces the armed id drops the confirmation. A replaced Club ticket therefore needs two fresh presses.
- Only an app registered with `actions=1` can send. The request goes to its own `<dir>/action.txt`. A view's content never selects the path.
- Ids must be 1–89 bytes of `[A-Za-z0-9 _.:-]`. Pipes, newlines and path characters are refused.
- Only one write per tile at a time. The host must report the write result. A failed write may be retried. A result reported with no write pending is ignored, so a stray success cannot mark a failed id as delivered.
- Every delivered id is remembered while the view still offers it, not just the latest one. Sending A, then B, then A again refuses the second A. Ids drop out once a refresh no longer shows them, so a new ticket is accepted. Club Lua still rechecks and replaces the ticket.
- The request format remains the bare id that Club/main.lua reads. A v2 request carrying the app id and a sequence number would need a coordinated Lua change.

The fixtures and tests cover several attempts:

- A read-only demo copying a real Club ticket: refused.
- The same demo with its own action capability: its writes reach TideBoard/action.txt only.
- An app in the Club folder registered alone, first or later: read-only.
- Case aliases of the folder or view: read-only.
- The `club` id on another view: refused.
- A traversal folder: refused.

## Host integration · P02

| Step | Where | What happens |
|---|---|---|
| Registry | `load` | Reads at most 4 KiB + 1 of mods/phone-apps.txt once, parses it with the host policy `LEGACY` and logs the format, both tiles and every diagnostic to club-phone.log. No file means the 0.3 defaults. v2 needs the `#phone-apps 2` header, so it is opt-in. |
| Titles | `title(i)` | The tile titles from the registry. An unfilled tile shows *No app* and only B works. |
| Display | `display` | Each list is shown in the X sort order with locked rows last, as at 0.3. The SDK then works on the displayed order, so focus keys match what the player sees. |
| Input | `Runtime::map` | D-pad, arrows, A, Enter, X and B become SDK keys. A second pad A or Enter down without a release is a repeat, so a held button never confirms. The press that opened the tile is not an app input. |
| Switches | `Runtime::step` | A different `active_app`, or none, calls `Host::suspend`. Opening a tile re-reads the view, reconciles focus against the previous body and calls `Host::open_tabs`. A confirmation never survives. |
| Refresh | `Runtime::step` | Once a second the open view is re-read. A change calls `Host::refresh_tabs`, which follows focus by key and forgets delivered ids the view dropped. |
| Writes | `write_action` | `Event::Write` writes the bare id to `<dir>/action.txt` under mods/scripts, after checking the path shape and id again. `Host::written` gets the result. A failure shows *Write failed* and may be retried with two fresh presses. |
| Sort | `Runtime::step` | X on Species outside a detail cycles the four sorts and moves to the top, as at 0.3. It stays host code because the SDK names no app. |

Club ticket ids are `<run>-<ticks>-<revision> <action>`. When a refresh replaces the ticket, the SDK keeps focus on a button whose id ends in the same action word. The confirmation still drops, so the new ticket needs two fresh presses. Entry names are never split this way. Repeated entry labels keep focus on the nearest copy.

### Changes for players since 0.3.1

- Reopening a tile in the same game session lands on the last tab and row, without the detail. A tab change lands on that tab's last row. 0.3.1 always started on the first row.
- After a refresh focus stays on the same species or action instead of the same index.
- A request id that was written is not written again while the view still shows it. A second attempt says *Already sent*. 0.3.1 rewrote action.txt, which Lua ignored once the ticket was replaced.
- A confirmed button in a read-only app says *Read-only app*. 0.3.1 did nothing.
- If both tiles show Club/phone.txt, only the first can write.
- A registry over 4 KiB or not in UTF-8 is ignored as a whole. A UTF-8 BOM and CRLF now work.
- club-phone.log gets one line for the registry, one per diagnostic and one per request result with the app id and its folder. Tickets and paths outside mods are not logged.

Unchanged: default tiles and titles, icons, view grammar and layouts, 16 KiB reads once a second, the bare-id request format and Club/main.lua.

### Tests through the host

| Scenario | Checks |
|---|---|
| Club views | The former render checks: five tabs, details, four sorts, Cooler buttons, locked rows, Catch Log and the Tide Board demo. |
| Licence purchase | Held pad A and held Enter never confirm. B cancels. Two presses write the tier1 ticket once. Repeats before and after a refresh say *Already sent* and recreate no file. Lua charges $75 once, also with the stale request left in action.txt. |
| Cooler | Keep, upgrade and discard through Lua. An armed upgrade loses its confirmation when a new catch replaces the ticket, but focus stays on it. One press then sends nothing. The $200 upgrade without credit never arms. A keep already delivered is refused before the refresh and Lua keeps one fish. |
| Claim | Wallet claims run from ViceMenu and have no phone button. While one is pending the licence button disappears and the upgrade is disabled. After a synthetic paid receipt the upgrade says *Need credit*. No request is written. |
| Failed write | action.txt as a folder: *Write failed*, nothing charged. After the folder goes, one press sends nothing and two send the ticket. |
| Isolation | The hijack registry with Tide Board copying every live Club ticket and two path ids. Its writes reach TideBoard/action.txt only, path ids are refused and Club stays at $345. The real Club tile then buys normally. |
| Reserved and traversal | `dir=Club` with another id or view, `CLUB/PHONE.txt` and v1 case aliases are read-only. `..` in v1 or v2 leaves the defaults in charge. `write_action` refuses other paths and ids. |
| v1 | Production file, a renamed title, Club on tile two, both tiles on Club and a BOM with CRLF. |
| Missing and malformed | No registry, no view, a view that appears later, v3, a bad header, 5 KB, non-UTF-8, the malformed fixture and a registry that leaves one tile empty. |
| Navigation | Back order, B closing, reopen on the same fish after a new species moved it, X sort, tab memory, an app switch and a game close while armed. |

### Rollback

Close the game and restore the previous club_phone.dll, or rebuild it from c32d0e3. Nothing else changes: Club/main.lua, club.txt, action.txt and the view format are as before, and phone-apps.txt v1 files work in both builds. A `#phone-apps 2` file is harmless there: 0.3.1 reads its lines as invalid v1 lines and shows the defaults.

### Pending live checks

Use VODKA 0.7.5 with the controller when the live slot is free.

1. club-phone.log shows `phone apps: format 1 (no phone-apps.txt), tiles 1 club (actions), 2 catch_log`.
2. A held A on opening Fishing Club does not arm. Two A presses buy a licence once. A third pair says *Already sent* until the view changes.
3. Reopen the phone and switch between both tiles while a purchase is armed. One A never buys.
4. Keep and upgrade in Cooler after a landing, and B back to the native phone.
5. Optional: a v2 registry with the Tide Board demo on tile two, then restore the v1 file.

Also confirm Proton writes action.txt and that frame cost is unchanged. Coexistence with a second phone renderer and Windows case folding were reasoned about and not run.

## Licence

phone/sdk and these notes are original P01 work in the GPL-3.0-only phone component. No code was copied. FruitBasket (GPL-3.0) informed the id rule and the focus-landing rules, recorded in [research](research.md). Fixture text is synthetic. No game data, names beyond the species already in the Club catalogue or third-party assets are included.
