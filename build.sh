#!/usr/bin/env bash
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
source "${CLUB_ENV:-$here/../larp-build/env.sh}"
cd "${CLUB_BUILD:-$here/../mod-dev/build-club}"
mkdir -p out
cd out
python3 "$here/prepare.py"
flags=(--target=x86_64-pc-windows-msvc /nologo /c /O2 /MT /DNOMINMAX /DWIN32_LEAN_AND_MEAN /I../minhook/include /I../minhook/src /I../vicehook/src /I"$here" $INC -Wno-nonportable-include-path -Wno-ignored-attributes)
clang-cl "${flags[@]}" ../minhook/src/{buffer,hook,hde/hde64}.c trampoline.c
clang-cl "${flags[@]}" /std:c++17 /EHa ../vicehook/src/{core,console,input,spawn,flow,patterns,vehparts}.cpp
clang-cl "${flags[@]}" /std:c++17 /EHa overlay.cpp trace.cpp
lld-link /dll /out:ViceHook.dll /libpath:"$MSVC/lib/x64" /libpath:"$SDKL/ucrt/x64" /libpath:"$SDKL/um/x64" *.obj psapi.lib user32.lib gdi32.lib ole32.lib advapi32.lib shell32.lib uuid.lib
