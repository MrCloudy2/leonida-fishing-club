# Licences and attribution

The [MIT licence](LICENSE) covers original Leonida Fishing Club work outside phone/ unless otherwise marked. This includes the standalone Club logic, native bridge, research tools and documentation. The [phone component](phone/LICENSE) is GPL-3.0-only. Separate dependencies and third-party material retain their own terms. GitHub's repository label describes only the default.

## Included work

- [Kerosene](https://github.com/ACDevkit/Kerosene/blob/main/src/wallet.cpp) by ACDevkit and contributors. The story wallet in wallet.inc adapts its approach and code. Keep the [MIT notice](Kerosene-LICENSE).
- [larp-phone-mod](https://github.com/aaddrruuss/larp-phone-mod/tree/4406d43eea249800cb8f4a37fd61f701cab47ef3) by aaddrruuss, based on [ReVIctory](https://github.com/ReTerryDavis/ReVIctory) by zeex64, SovietBearz0r and contributors. Club modifications in December 2026 replace web content with local views, adapt input and icons, and add diagnostic support. The source and build changes in phone/ use GPL-3.0-only. Preserve upstream notices and include the corresponding source, modification notices, licence and build instructions when distributing the modified phone binary.
- Club/species.txt contains 35 model identifiers and fish names cross-referenced with [DurtyFree's ped catalogue](https://github.com/DurtyFree/gta-vi-data-dumps/blob/main/peds.json). Club/guide.txt combines location and lure observations with Club-authored tiers and prices. See [sources and uncertainty](docs/integration.md#guide-quality). No licence for the upstream databases, guides, game content or trademarks is granted here. Do not redistribute those sources under the Club licence.

## Build dependencies

[scripts/build-release.sh](https://github.com/MrCloudy2/leonida-fishing-club/blob/main/scripts/build-release.sh) pins the inputs. The build modifies [ViceHook](https://github.com/0x000NULL/vicehook/tree/253970c86cd931351a26370b34de96e5970820dd) by Ethan Aldrich (MIT) and uses [MinHook](https://github.com/TsudaKageyu/minhook/tree/9fbd087432700d73fc571118d6a9697a36443d88) by Tsuda Kageyu (BSD-2-Clause and bundled notices). Preserve both licences and ViceHook's NOTICE, including attribution for [ScriptHook VI NativeDB](https://github.com/modpapi/scripthook-vi) under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). The phone build carries the DejaVu font licence. Check the locked Rust dependencies and corresponding source before any public binary release.

The 0.13.0 Club development build patches src/trace.cpp and src/overlay.cpp for the landing and prompt observers, journal, wallet bridge and catch notification duration. The package includes upstream’s [ViceMenu.asi](https://github.com/0x000NULL/vicehook/releases/tag/v0.13.0) unchanged, including Lua 5.4.7 (MIT, Lua.org and PUC-Rio). Keep the upstream LICENSE, NOTICE.md (including Lua and MinHook), LICENSE-nativedb and MinHook.txt in notices/. The built-in compatibility hosts use letilav0’s MIT headers (VISE-LICENSE and SHVI-headers-LICENSE). The upstream NOTICE includes the Kerosene picture reader and decoder attributions. No vicerpf tools or loader are packaged. Historical trials retain their own pins.

## Research references

EasyFishing and ViceJobs are research references at publication. No code from either is bundled. F02 used EasyFishing's comments, plus native ID listings from sixm, VITA and Darner, only as leads for addresses it re-derived from the local image. See [fight trials](https://github.com/MrCloudy2/leonida-fishing-club/blob/main/research/fight-trials.md). The F02 probe selects the same NativeDB IDs as F04b. See the [reuse workflow](CONTRIBUTING.md#reusing-other-mods) before importing anything.

This independent story-mode project is unaffiliated with Rockstar Games, Take-Two and the referenced projects.

## M01 standalone demo

[ACDevkit and Kerosene contributors](https://github.com/ACDevkit/Kerosene/blob/fa6cc9adc9f4b1e6673873126b0fb9be2789e404/src/engine_vicehook.cpp) supply the MIT pointer-cell removal code in capabilities/markers/demo.cpp. M01 checks existence before retiring ownership. Include [Kerosene-LICENSE](Kerosene-LICENSE). The demo selects handler IDs from ScriptHook VI NativeDB through the ViceHook 0.9.0 SDK for availability checks, with attribution and licensing as above. ViceJobs informed the one-marker design. No landmark data or ViceJobs code is included.

## N01 disposable native page

[VISE Game UI](https://github.com/letilav0/VISE/blob/08a90874e3d01fdf6039c23b653d78ef18f5b9a5/core/src/game_ui.cpp)
by letilav0 (MIT, [notice](capabilities/storefront/VISE-LICENSE)) supplies the
alert signatures, guards and calling conventions used in capabilities/storefront/plugin.cpp.
The Club implementation uses the stock heading and a single owned alert with ViceHook
events and pad navigation. No VISE runtime, custom labels, NMVI files or game assets ship.
