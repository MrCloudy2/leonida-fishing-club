#!/usr/bin/env bash
# E02d trial package. Offline: writes only under .build/counter-trial/. Installs and launches nothing.
# mods/ = stock ViceHook 0.9.0 and ViceMenu from the pinned release zip, plus the CounterTrial Lua mod
# (this folder, the merged E02c counter.lua and E02a shop.lua, and the Club catalogue). No Club mod.
set -euo pipefail
cd "$(dirname "$0")/../../.."
zip=${VICEHOOK_ZIP:-../mod-dev/vicehook-0.9.0/release.zip}
want=3816da41e86a65f8e4149c56a2b759e54ff674dae5b39995fd063743f2fd771f  # GitHub v0.9.0 asset digest
echo "$want  $zip" | sha256sum --quiet -c -
out=.build/counter-trial
rm -rf "$out"; mkdir -p "$out/release" "$out/package/mods/scripts/CounterTrial" "$out/package/notices"
unzip -q "$zip" bin/ViceHook.dll bin/ViceMenu.asi LICENSE NOTICE.md -d "$out/release"
cp "$out/release/bin/ViceHook.dll" "$out/release/bin/ViceMenu.asi" "$out/package/mods/"
# Stock ViceHook 0.9.0 gave a black screen at gameplay on VODKA 0.7.5 (E02d attempt 1). The live run used
# the Club-built ViceHook from the same pinned source instead: set VICEHOOK_DLL to it, for example
# .build/keep-trial/out/ViceHook.dll from capabilities/keep/trial/build.sh. Without keep-trial.on and a
# Club folder its additions stay inactive.
if [[ -n ${VICEHOOK_DLL:-} ]]; then cp "$VICEHOOK_DLL" "$out/package/mods/ViceHook.dll"; fi
mod=$out/package/mods/scripts/CounterTrial
cp capabilities/counter/trial/{main.lua,manifest.ini,ledger.lua,selfcheck.lua} "$mod/"
cp capabilities/counter/counter.lua capabilities/shop/shop.lua Club/species.txt Club/guide.txt "$mod/"
cp "$out/release/LICENSE" "$out/package/notices/ViceHook-LICENSE"; cp "$out/release/NOTICE.md" "$out/package/notices/ViceHook-NOTICE.md"
cp LICENSE "$out/package/notices/Club-LICENSE"
(cd "$out/package" && find mods -type f -print0 | sort -z | xargs -0 sha256sum > SHA256SUMS)
echo "built $out/package (nothing installed)"
cat "$out/package/SHA256SUMS"
