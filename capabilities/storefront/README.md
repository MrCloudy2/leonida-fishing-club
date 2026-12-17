# Tackle & Supply storefront · N04

**N05** moved the fixture's counter onto the [location registry](../locations/README.md#n05--physical-counter-and-live-trial) and a measured door. On a pad the approach card now always shows at the counter: focus loss no longer pauses it and B no longer hides it. `sites.lua` tests the packaged fixture with a private `locations.txt`.

## N04b · live controller trial

One owner-played pad session on VODKA 0.7.5 with ViceHook 0.13.0 (V02), from a guarded
disposable sibling. There were four launches, and the originals were verified unchanged
afterwards. The following controller checks passed: all three tabs, held Right and Down,
B to cancel a quote, walking away mid-quote, a licence, the cooler upgrade, Mark all and sell,
receipts against the phone, and restart persistence. The second run bought Coastal for $200, sold two fish for $20 and upgraded the cooler for $100.
The third run retained all three receipts, $120 and nine slots after session rotation.

**Stability remains open.** The fourth launch used a fresh fixture and ended with host GPU
device removal (`0x887A0005`) about one second after leaving a quote. Its ledger held the
single sale, $420 and no pending write. Earlier sessions also showed this error. The cause
is unknown. Repeat the walk-away check with and without the overlay on disposable profiles.
Full-window captures interrupted the first launch, so later runs captured only the overlay.

Changes from the live trial follow.

* **Starts and comes back by itself.** The supplier no longer waits for Page Down. It comes up,
  and back after a pause (focus loss, the pause menu, the phone or a frame hitch over 450 ms),
  once nothing has conflicted for a second. B at the approach card leaves it alone until the
  player walks out of range. Page Down still works, but no pad player needs it.
* **Hovering point and map icon.** Away from the counter, a coral fish pin with the shop's name
  and distance hovers over it, through `GRAPHICS::GET_SCREEN_COORD_FROM_WORLD_COORD`. It hides at
  the counter itself and turns itself off if the native fails. The map marker uses the game's
  `blip_style_activity_fishing` style (the pink objective dot is the fallback). The pin is
  drawn 1.1 m above the measured spot until the counter gets a real building or dock.
* **Fonts.** Under Wine, ViceHook draws text with GDI, and the prefix has no Segoe UI or
  Bahnschrift. Font 0 fell back to a face drawn wider than GDI measures it, so line ends were
  cut off. Fonts 2 to 4 fell back to a wider sans, so tab badges and TOTAL overlapped their
  labels. The supplier detects that path: GDI widths are whole pixels of the window. When it
  finds it, it passes `wide` to the layout. Body text then uses font 3, which drew cleanly,
  and fonts 2 to 4 get 1.15 times the width of font 0. Tight labels shrink before they are
  trimmed. Windows layout is unchanged.
* **Frame cost.** ViceHook warned that the mod took 5.6 ms a frame with the list open. Text
  widths are now cached until the window size changes. Afterwards the drawn page averaged
  0.1 to 0.7 ms a frame over 600-frame windows, and the warning never came back. Those figures
  come from the fixture-only `Supplier draw ms` log, which has 1 ms clock resolution.
* **Prompts.** Quest hints such as `A next · B skip` and `A or B close` now give two prompts.

`preview.lua bench` times layout and paint for every scene. `preview.lua` also renders the pin
and a `-wide` variant of each scene.

The fixture now draws a full storefront with ViceHook's overlay calls (`vh.draw`, 0.12+, pinned
0.13.0 at 253970c). [Club/shopview.lua](../../Club/shopview.lua) turns the counter's view into
draw commands. It has no I/O, game calls or money. [Club/supplier.lua](../../Club/supplier.lua)
paints them every captured frame. If `vh.draw` lacks rect, text, line or poly, or a frame fails,
the supplier logs it and falls back to the earlier Club window for the rest of the session.
The N01 native alert page ships only with `N01_ALERT=1`.

* **Layout.** Header with shop, site and fixture chip. Credit, pass with XP, and cooler with a slot
  meter. Segmented **Sell Fish / Licences / Cooler** tabs with counts and a D-pad or key prompt at
  each end. Six two-line rows with an icon, name, detail, right-aligned price or payout and an
  action glyph by every enabled item. The focused row is lit and shows its verb. Disabled rows show
  why (`$20 short`, `240 XP short`, `HELD`, `Not offered here`). A footer shows notices or the
  marked count and total. A prompt bar shows the current bindings. Confirmation, saving, receipt,
  Dot's dialogue and the approach card share the same style.
* **Model.** `counter.new{..., tabs=true}` (opt-in, used by the walk-up supplier) groups rows
  into tabs and drops the Leave row. It adds Mark all and structured row and status fields. Left
  and right (`talk`/`use`, or `prev`/`next`) switch tabs only on the open list, and each tab
  keeps its focus. The counter opens on Sell Fish when the cooler has fish, else Licences. The
  quote, 300 ms confirm, pending, stale and receipt logic is unchanged. Dot now passes Left to
  an open counter.
* **Controls.** Pad: D-pad, A and B only. ViceHook blocks only these, so no LB/RB/X/Y prompt
  is shown or used. Keyboard bench: U/O move, H/Y tabs, P select, B back. An optional
  `keys.txt` (`keys v1`, then `up=I` and so on) rebinds them. Single letters or digits, all
  different, never W/A/S/D. Any bad line keeps the defaults. Prompts follow the binding.
* **Sites.** Every regular site in `capabilities/locations/sites.lua` now offers sell, pass and
  upgrade on the one ledger. All remain disabled and unmeasured. A restricted site shows its
  other tabs as CLOSED. Black markets and lures are left out.

**Offline evidence.** `./test.sh --phone` passes. It includes 11 tab cases
([test_tabs.lua](../counter/test_tabs.lua)) and four N04 location cases (all three services across
three synthetic sites on one ledger, cross-site licence offer, restricted site). It also runs
[drawn.lua](drawn.lua) on the default fixture package. That covers drawn pages, focus release,
pad-only blocking, held Right, Mark all, total, one write per sale, the confirm delay, a
shortfall, phone, menu, walk-away, draw-fault fallback, the keyboard bench, rebinding and a bad
`keys.txt`. [preview.lua](preview.lua) drives the real counter over synthetic ledgers for 15
scenes. [render.py](render.py) rasterises 90 frames for both input styles at 1280×720 and
1920×1080. `--check` fails on integer colour errors, text past the panel, text below 12 px at 720p
or anything off screen. With `VICEHOOK_SRC` set to the pinned checkout,
[pinned.lua](pinned.lua) draws every scene inside ViceHook's own template-lua host, using its
sandbox and vh.draw argument checks. At most 288 draw calls per frame.

**Simulated rendering differences.** Previews use Noto Sans Medium and Fira Sans Condensed instead of
Segoe UI SemiBold and Bahnschrift. They use a drawn dusk backdrop, not the game. Text tops,
glyph widths and antialiasing will differ slightly. In game, font 0 is measured with
`vh.text_width`. Other fonts scale that measurement, and a 16:9 window is assumed. On other
aspect ratios the text still fits but round glyphs stretch. Under Wine, ViceHook may use its
software text path. The live trial above covered Wine and controller input. Windows DirectWrite and
coexistence with stock shops remain unverified.

**Reuse.** Uses only ViceHook's documented MIT Lua API and its template-lua fake host for tests
(not shipped). The N01 survey below still applies. NMVI, Marina and Wardrobe Studio reserve
rights and were not used. No new external search was made for this layout. The design is
original: the palette comes from the Club phone icon, and the shapes are generic rects and polys.

**Smallest playtest.** Build `capabilities/storefront/package.sh NEW_DIR X Y Z` with private
coordinates and use it on a fresh guarded disposable sibling. With a pad, open with D-pad Right
and step through all three tabs. Mark both fish, sell them and confirm, then check the receipt
and the phone balance. Use B during a confirm, then walk away during another confirm. Repeat
once with `N01_BENCH=1` and the keyboard. Capture 720p and 1080p screenshots.

# Key Lento · N01

This fixture uses the game's warning-screen manager as a single native page.
It has no stock store route. The approach prompt, Dot and fallback still use
the Club window. The ASI never reads or writes a save. Only the existing
supplier can propose a quote to the existing ledger.

## Repeat

Run `./test.sh --phone`. Set CLUB_ENV to the cross-build environment,
VICEHOOK_SRC to a clean checkout of the [V02 pin](../../research/vicehook.md)
and CLUB_RELEASE to the verified V02 test package. Check both images with
`python capabilities/storefront/check.py GAME_PE TRANSLATED_IMAGE`. Run
`N01_ALERT=1 capabilities/storefront/package.sh NEW_DIRECTORY X Y Z` with private
coordinates. N01_PROBE=1 adds one automatic 12-second read-only display test.
Use the package's mods alone with the V02 INI on a fresh, guarded disposable
sibling. Verify SHA256SUMS before launch. Discard the sibling after shutdown.

On foot use Page Down near the objective, Right to browse, Left for Dot.
Up/down changes the item. A marks a fish or opens a quote. Release, check
the price and press A again after 300 ms. B cancels. Page Up retires the dot.
A missing bridge or rejected page pauses the supplier. Wait half a second and
use Page Down again for the fallback. See [fixture limits](../counter/supplier/README.md).

N01_BENCH=1 explicitly selects keyboard placement for this package. In free
roam, Page Down fixes the spot for this session. Page Down again starts the
supplier. Y browses, H talks, U/O moves, P selects or confirms, B backs out.
Use the normal package for a pad. No LT/X/Y pad suppression is assumed.

## Live evidence

VODKA 0.7.5, Xbox 1.0.2.1, Series S, V02 binaries, trainer and Club phone.
At 539992d the alert updated and closed, but the default heading read
“Load Error” on white. At b44891b with both switches, the title in the body
and stock background 6 were readable. One keyboard run in free roam placed
the fixture locally, cancelled Shore, then bought it ($75), upgraded to nine
($100) and marked and sold two fish (+$20). Three receipts at revisions 5–7.
Page Up removed the dot. B yielded to the phone. Home showed $245 and Shore,
Cooler showed 0/9. A new process retained the three identical receipts,
expiry and balance, regenerated the phone view and reopened the native page.
End interrupted a Coastal quote and closed the alert without a fourth receipt.
No wallet request. VODKA again exceeded its suspension timeout on exit.
The rebuilt manifest matched the played package. Original runtime, prefix,
data, cache and launcher hashes, game/session lists and links matched.
The disposable sibling was removed and the services were idle.

This verifies a native alert with Club navigation. The location preset,
clerk, LT/Y, controller, stock shop coexistence and live walk-away remain
untested. Next compare a vanilla clerk in free roam, then use a pad at
the measured site and walk out during confirmation. No production evidence
for ownership, missions or stowing. The ordinary package remains unchanged
in behavior.

## Compatibility and reuse

* [NMVI 8267783](https://github.com/sjackp/nmvi/blob/8267783df3984400b9cabb2968e01708cd5a7d9f/src/NMVI.cpp#L245-L252)
  rejects 0x000D00 before opening a shop. It requires exactly 0x000302 and a
  composition export from its patched VISE stream provider. The [compatibility host](https://github.com/0x000NULL/vicehook/blob/253970c86cd931351a26370b34de96e5970820dd/src/visehost.cpp)
  implements plugin callbacks and lacks that provider. Also checked [upstream](https://github.com/0x000NULL/vicehook/tree/893aa6e2d9b108ee5f3cb6cd43a997fcf9489af7).
  [Marina 7f79a91](https://github.com/sjackp/brians-boatworks-marina/tree/7f79a9132f6a85636c56cf756152f22de36a09c3)
  adds contextual screens and private events through NMVI. [Wardrobe Studio 7201753](https://github.com/SirReborn/wardrobe-studio/blob/7201753ea6e6a24c2c9e7a6ab4b074f996e3b814/SOURCE.md)
  builds replacement catalogues and mounts them. All three reserve rights. No
  imports, recipes, installers, bypass or downgrade. ViceHook shop UI issue
  search yielded no match and gta6mods.sh timed out.
* [VISE pages 08a9087](https://github.com/letilav0/VISE/blob/08a90874e3d01fdf6039c23b653d78ef18f5b9a5/docs/ui/pages.md)
  documents the native alert surface. Adapted the build-specific ABI under MIT
  ([notices](../../NOTICE.md)). ViceHook's MIT SDK supplies the script thread,
  image, guarded reads, event bus and unload callback. No new hook or loader.

The smallest useful ViceHook addition here would be an owned literal page with
show/update/close, current visibility and automatic removal on unload. A real
shop route also needs composition before flow caching. The local v1 example
uses Club.Page.v1 with shop ID, generation (opening tick), revision, timestamp
and body. Empty body closes. Club.Page.reply.v1 echoes ID, generation, revision
and ok/blocked. An acknowledgement means sole manager entry. Verify pixels separately. Events convey no input or authority. See test.cpp for a competing
client, stale messages, expiry and failed updates.
