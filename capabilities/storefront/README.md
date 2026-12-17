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
`capabilities/storefront/package.sh NEW_DIRECTORY X Y Z` with private
coordinates. N01_PROBE=1 adds one automatic 12-second read-only display test.
Use the package's mods alone with the V02 INI on a fresh, guarded disposable
sibling. Verify SHA256SUMS before launch. Discard the sibling after shutdown.

On foot use Page Down near the objective, Right to browse, Left for Dot.
Up/down changes the item. A marks a fish or opens a quote. Release, check
the price and press A again after 300 ms. B cancels. Page Up retires the dot.
A missing bridge or rejected page pauses the supplier. Wait half a second and
use Page Down again for the fallback. See [fixture limits](../counter/supplier/README.md).

## Compatibility and reuse

* [NMVI 8267783](https://github.com/sjackp/nmvi/blob/8267783df3984400b9cabb2968e01708cd5a7d9f/src/NMVI.cpp#L245-L252)
  rejects 0x000D00 before opening a shop. It requires exactly 0x000302 and a
  composition export from its patched VISE stream provider. The [compatibility host](https://github.com/0x000NULL/vicehook/blob/253970c86cd931351a26370b34de96e5970820dd/src/visehost.cpp)
  implements plugin callbacks, not that provider. Also checked upstream 893aa6e.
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
and ok/blocked. An acknowledgement means sole manager entry, not proof of
pixels. Events convey no input or authority. See test.cpp for a competing
client, stale messages, expiry and failed updates.
