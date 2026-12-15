# Phone app SDK prototype · P01

**Offline only. Not part of club_phone.dll.** [phone/sdk](../../phone/sdk) is pure Rust logic with synthetic fixtures. build.sh and prepare.py do not copy it, so the shipped phone behaves exactly as at a5ad581. No game, launcher, port, save or controller was used. See the [invitation spec](invitation.md) and the [survey](research.md).

| File | Role |
|---|---|
| [lib.rs](../../phone/sdk/lib.rs) | Registry, view grammar, navigation with focus by key, host capture and action routing, invitation state machine. No I/O and no app names. |
| [tests.rs](../../phone/sdk/tests.rs) | 32 tests: registration, duplicates, malformed files, reserved folders and case aliases, focus, safe actions, replays, hijack attempts and eight invitation traces. |
| [fixtures](../../phone/sdk/fixtures) | Synthetic registries, a generic *Tide Board* demo view, a forged view and invitation traces. |
| [test.sh](../../phone/sdk/test.sh) | Needs only rustc with edition 2024. Run by `phone/test.sh`, so by `./test.sh --phone`. |

`./test.sh --phone` also draws the demo through the unchanged apps.rs renderer into `.build/phone-test/demo.png`.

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

## Integrating later

1. Replace `slots()` in apps.rs with `registry::parse` and log diagnostics to club-phone.log. Keep the v1 path as the default.
2. Replace `Nav` with `sdk::nav::Nav`. Call `Host::suspend` when `active_app` changes and `Host::refresh` after each re-read.
3. Replace the `ends_with("Club/phone.txt")` check with `Event::Write`, then report the result with `written`.
4. Live checks: controller flow on VODKA, B releasing the phone, focus after refresh and coexistence with a second phone renderer.

## Licence

phone/sdk and these notes are original P01 work in the GPL-3.0-only phone component. No code was copied. FruitBasket (GPL-3.0) informed the id rule and the focus-landing rules, recorded in [research](research.md). Fixture text is synthetic. No game data, names beyond the species already in the Club catalogue or third-party assets are included.
