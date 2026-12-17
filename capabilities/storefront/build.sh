#!/usr/bin/env bash
# Build only against the verified V02 SDK. No installs.
set -euo pipefail
cd "$(dirname "$0")/../.."
source "${CLUB_ENV:-../larp-build/env.sh}"
src=${VICEHOOK_SRC:-.build/release/vicehook}
out=.build/storefront
pin=253970c86cd931351a26370b34de96e5970820dd
[[ $(git -C "$src" rev-parse HEAD) == "$pin" && -z $(git -C "$src" status --porcelain -- sdk) ]]
mkdir -p "$out"
{ echo "LIBRARY ViceHook.dll"; echo EXPORTS; awk '!/^#/ && NF {print "    " $1}' "$src/sdk/abi/exports.txt"; } > "$out/ViceHook.def"
llvm-lib /nologo /machine:x64 /def:"$out/ViceHook.def" /out:"$out/ViceHook.lib" >/dev/null
clang-cl --target=x86_64-pc-windows-msvc /nologo /Brepro /c /O2 /MT /std:c++17 /EHsc /DNOMINMAX /DWIN32_LEAN_AND_MEAN \
    /I"$src/sdk/inc" $INC -Wno-nonportable-include-path capabilities/storefront/plugin.cpp /Fo"$out/plugin.obj"
asi=$out/ClubPage.asi
lld-link /dll /Brepro /nologo /out:"$asi" "$out/plugin.obj" "$out/ViceHook.lib" \
    /libpath:"$MSVC/lib/x64" /libpath:"$SDKL/ucrt/x64" /libpath:"$SDKL/um/x64" kernel32.lib
imports=$(llvm-readobj --coff-imports "$asi")
[[ $(awk '/Name:/{print $2}' <<<"$imports"|sort -u|xargs) == "KERNEL32.dll ViceHook.dll" ]]
echo "9f8b40fcea63cdd05740ac8aa1097762ff52a0b71d55891a637d2b348c7c7a44  ${CLUB_RELEASE:?}/mods/ViceHook.dll" | sha256sum --quiet -c -
exports=$(llvm-readobj --coff-exports "$CLUB_RELEASE/mods/ViceHook.dll" | awk '/Name:/{print $2}')
for s in $(awk '/Name:/{vh=$2=="ViceHook.dll"} vh && /Symbol:/{print $2}' <<<"$imports"); do
    grep -qx "$s" <<<"$exports"
done
cp "$src/LICENSE" "$out/ViceHook-LICENSE"
sha256sum "$asi"
