#!/usr/bin/env bash
# E01d: cross-build the standalone ClubKeepObserver.asi against the exact V02 pin (ViceHook 253970c, the Club's
# 0.13.0 build). Installs nothing and touches no shared build folder.
#   KEEP_OBSERVER_BUILD  output folder (default .build/keep-observer, ignored by Git)
#   VICEHOOK_SRC         optional local Git mirror holding the pin (offline); otherwise fetched from GitHub
#   V02_DLL              optional: the tested Club ViceHook.dll; must match the V02 digest, and every import is
#                        checked against its export table
set -euo pipefail
cd "$(dirname "$0")/../../.."
here=$PWD
source "$(realpath "${CLUB_ENV:-../larp-build/env.sh}")"
top=$(realpath -m "${KEEP_OBSERVER_BUILD:-$here/.build/keep-observer}")
pin=253970c86cd931351a26370b34de96e5970820dd
v02=9f8b40fcea63cdd05740ac8aa1097762ff52a0b71d55891a637d2b348c7c7a44
src=$top/src/vicehook
if [[ ! -e $src ]]; then
    git init -q "$src"
    git -C "$src" fetch -q --depth 1 "${VICEHOOK_SRC:-https://github.com/0x000NULL/vicehook.git}" "$pin"
    git -C "$src" checkout -q --detach FETCH_HEAD
fi
if [[ $(git -C "$src" rev-parse HEAD) != "$pin" || -n $(git -C "$src" status --porcelain) ]]; then
    echo "Expected clean vicehook at $pin in $src" >&2
    exit 1
fi
out=$top/out pkg=$top/package
rm -rf "$out" "$pkg"
mkdir -p "$out"
# Import library from the pinned ABI list (sdk/abi/exports.txt), not from a prebuilt binary.
{ echo "LIBRARY ViceHook.dll"; echo "EXPORTS"; awk '!/^#/ && NF {print "    " $1}' "$src/sdk/abi/exports.txt"; } > "$out/ViceHook.def"
llvm-lib /nologo /machine:x64 /def:"$out/ViceHook.def" /out:"$out/ViceHook.lib" >/dev/null
clang-cl --target=x86_64-pc-windows-msvc /nologo /Brepro /c /O2 /MT /std:c++17 /EHsc /DNOMINMAX /DWIN32_LEAN_AND_MEAN /D_CRT_SECURE_NO_WARNINGS \
    /I"$src/sdk/inc" /I"$here/capabilities/keep/observer" $INC -Wno-nonportable-include-path \
    "$here/capabilities/keep/observer/plugin.cpp" /Fo"$out/plugin.obj"
lld-link /dll /Brepro /nologo /out:"$out/ClubKeepObserver.asi" "$out/plugin.obj" "$out/ViceHook.lib" \
    /libpath:"$MSVC/lib/x64" /libpath:"$SDKL/ucrt/x64" /libpath:"$SDKL/um/x64" kernel32.lib
# Passive by construction: the only ViceHook imports allowed, and no other DLL than the system kernel.
imports=$(llvm-readobj --coff-imports "$out/ClubKeepObserver.asi")
dlls=$(grep -oP 'Name: \K\S+\.(dll|DLL)' <<<"$imports" | sort -u | tr '\n' ' ')
[[ $dlls == "KERNEL32.dll ViceHook.dll " ]] || { echo "unexpected DLL imports: $dlls" >&2; exit 1; }
vh=$(awk '/Name: ViceHook.dll/{on=1;next} /Name: .*\.(dll|DLL)$/{on=0} on && /Symbol:/{print $2}' <<<"$imports" | sort | tr '\n' ' ')
allowed="getFlowState getGameVersion getPadState logLine nativeWatch scriptRegister scriptUnregister scriptWait unloadHandlerRegister "
[[ $vh == "$allowed" ]] || { echo "unexpected ViceHook imports: $vh" >&2; exit 1; }
for s in $vh; do grep -q "^$s " "$src/sdk/abi/exports.txt" || { echo "$s not in the pinned ABI" >&2; exit 1; }; done
if [[ -n ${V02_DLL:-} ]]; then
    echo "$v02  $V02_DLL" | sha256sum -c --quiet -
    exports=$(llvm-readobj --coff-exports "$V02_DLL" | awk '/Name:/{print $2}')
    for s in $vh; do grep -qx "$s" <<<"$exports" || { echo "$s missing from the V02 DLL" >&2; exit 1; }; done
    echo "imports verified against the V02 Club ViceHook.dll"
fi
mkdir -p "$pkg/mods/scripts/Club" "$pkg/notices"
cp "$out/ClubKeepObserver.asi" "$pkg/mods/"
printf 'passive\n' > "$pkg/mods/scripts/Club/keep-observer.on"
cp LICENSE "$pkg/notices/Club-LICENSE"
cp "$src/LICENSE" "$pkg/notices/ViceHook-LICENSE"
cp "$src/sdk/inc/../../NOTICE.md" "$pkg/notices/ViceHook-NOTICE.md"
(cd "$pkg" && find mods -type f -print0 | sort -z | xargs -0 sha256sum > SHA256SUMS)
echo "built $pkg (nothing installed; needs the V02 Club ViceHook 0.13.0)"
cat "$pkg/SHA256SUMS"
