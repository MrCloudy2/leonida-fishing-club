#!/usr/bin/env bash
# E01d: load the built ClubKeepObserver.asi in a stand-in host under Wine, in a fresh private prefix.
# Usage: wintest.sh <build folder from build.sh>. Writes only inside that folder.
set -euo pipefail
cd "$(dirname "$0")/../../.."
here=$PWD
source "$(realpath "${CLUB_ENV:-../larp-build/env.sh}")"
top=$(realpath "$1")
run=$top/wintest
rm -rf "$run"; mkdir -p "$run/mods"
flags=(--target=x86_64-pc-windows-msvc /nologo /O2 /MT /std:c++17 /EHsc /DNOMINMAX /DWIN32_LEAN_AND_MEAN /D_CRT_SECURE_NO_WARNINGS $INC)
libs=(/libpath:"$MSVC/lib/x64" /libpath:"$SDKL/ucrt/x64" /libpath:"$SDKL/um/x64" kernel32.lib)
clang-cl "${flags[@]}" /DFAKE_VICEHOOK /c "$here/capabilities/keep/observer/wintest.cpp" /Fo"$run/fake.obj"
lld-link /dll /nologo /out:"$run/ViceHook.dll" /implib:"$run/fake.lib" "$run/fake.obj" "${libs[@]}"
clang-cl "${flags[@]}" /c "$here/capabilities/keep/observer/wintest.cpp" /Fo"$run/host.obj"
lld-link /nologo /out:"$run/wintest.exe" "$run/host.obj" "$run/fake.lib" "${libs[@]}"
cp "$top/package/mods/ClubKeepObserver.asi" "$run/mods/"
mkdir -p "$run/mods/scripts/Club" && cp "$top/package/mods/scripts/Club/keep-observer.on" "$run/mods/scripts/Club/"
export WINEPREFIX="$run/prefix" WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml="
trap 'wineserver -k 2>/dev/null || true' EXIT
(cd "$run" && wine wintest.exe 2> "$run/wine-stderr.txt")
python3 -B capabilities/keep/trial/replay.py "$run/mods/scripts/Club/keep-observer.log" | grep -q "screen 1 landing 1 release" \
    && echo "ok  replay of the Wine log: release, segment intact"
