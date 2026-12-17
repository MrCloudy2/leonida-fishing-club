# Development

Start with the [task board](../TASKS.md). Use a separate branch per assignment. Keep the game closed during installation. Offline tests and builds can run while someone is fishing.

## Test a fresh checkout

Use Bash on Linux with a C++17 compiler, Lua 5.4 (lua5.4) and Python 3. For the phone tests, install stable Rust and Cargo, librsvg's rsvg-convert, ImageMagick 7 (magick) and DejaVu Sans Bold. Cargo needs network access on the first run unless its dependencies are cached.

```bash
./test.sh
# Set this if your distribution uses another font location
export CLUB_FONT="$(fc-match -f '%{file}' 'DejaVu Sans:style=Bold')"
./test.sh --phone
```

The standard suite exercises the landing detector, Lua state and research analysis. The phone suite also renders sample data without the game. Inspect .build/phone-test/check.png for clipping. No save or trace is needed. See the [fight protocol](../research/README.md) for experiments.

## Build the Windows test package from Linux

Install Git, curl, unzip, sha256sum, clang-cl, lld-link, the x64 MSVC libraries and headers, and Windows SDK headers and libraries. Use paths without spaces for the SDK. Copy scripts/env.example.sh outside the checkout and edit its three paths. Use the same toolchain for rustup and Cargo. Set CLUB_FONT_LICENSE to the DejaVu licence file if your distribution does not provide /usr/share/licenses/ttf-dejavu/LICENSE.

```bash
rustup target add x86_64-pc-windows-msvc
export CLUB_ENV="$HOME/.config/fishing-club/env.sh"
./scripts/build-release.sh
unzip -t .build/release/FishingClub-0.3.1-test.zip
```

CLUB_ENV is a trusted Bash script. The default local fallback is ../larp-build/env.sh. The release script fetches pinned ViceHook, MinHook and larp-phone-mod revisions into .build/release, checks for local edits, builds both DLLs and checks the package hashes. It extracts only ViceMenu.asi from the SHA-256 checked official 0.13.0 Windows archive. Set VICEHOOK_ZIP to the archive path to use a local copy. Start with a fresh .build/release when changing revisions. The script does not install or launch anything. Follow the [test profile instructions](../README.md#install-on-a-test-profile) for installation and rollback.

For the Windows observer regression test, run `.build/release/out/observer-test.exe` on Windows or with Wine in a disposable prefix. It uses synthetic handlers and a temporary Club directory. It checks the landing journal through shared nativeWatch, plugin watcher removal and both trace stop paths. The executable stays outside the package. See [ViceHook verification](../research/vicehook.md) for fingerprints, SDK limitations and live evidence.

## Code map

| Area | Files |
|---|---|
| Landing and session events | landing.h, observer.inc, bridge.inc |
| Wallet requests and receipts | wallet.inc and Club/main.lua |
| Contracts, licences, cooler, views and persistence | Club/main.lua |
| Model keys and suggested fishing conditions | Club/species.txt and Club/guide.txt |
| Phone input, rendering and icons | phone/apps.rs, phone/prepare.py and phone/*.svg |
| Native build integration | prepare.py, build.sh and phone/build.sh |
| Keep reservation and acknowledgement (offline, not wired in) | capabilities/keep/ |

The catalogue, check-build and replay helpers are optional local investigations. They expect adjacent data or a particular recorded session. Keep those inputs outside version control. Use synthetic data for regression tests. Never copy a runtime Club directory into the source tree.
