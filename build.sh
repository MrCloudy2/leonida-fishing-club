#!/usr/bin/env bash
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
source "${CLUB_ENV:-$here/../larp-build/env.sh}"
cd "${CLUB_BUILD:-$here/.build/release}"
mkdir -p out
cd out
python3 "$here/prepare.py"
flags=(--target=x86_64-pc-windows-msvc /nologo /Brepro /c /O2 /MT /DNOMINMAX /DWIN32_LEAN_AND_MEAN /I../minhook/include /I../minhook/src /I../vicehook/src /I"$here" $INC -Wno-nonportable-include-path -Wno-ignored-attributes)
input=../vicehook/src/input.cpp
spawn=../vicehook/src/spawn.cpp
if [[ ${CLUB_TRIP:-0} == 1 ]]; then
    flags+=(/DCLUB_TRIP)
    input=input.cpp
fi
clang-cl "${flags[@]}" ../minhook/src/{buffer,hook,hde/hde64}.c trampoline.c
clang-cl "${flags[@]}" /std:c++17 /EHa '/DVH_COMMIT="3f0355f Club"' "$spawn" ../vicehook/src/{core,console,flow,patterns,vehparts,events,menuapi,hooks,crash,pipe,rpfmods,visehost,shvihost,ttpf,hidpad,audio,present,textlabel,bundle,radio,gamefields,keyclaims,entityowners,textures,pose,peddress,plate,updates,picture,catalog,gameatlas,thumbs,handling}.cpp "$input"
clang-cl "${flags[@]}" /std:c++17 /EHa overlay.cpp trace.cpp
libs=(/libpath:"$MSVC/lib/x64" /libpath:"$SDKL/ucrt/x64" /libpath:"$SDKL/um/x64" psapi.lib user32.lib gdi32.lib ole32.lib advapi32.lib shell32.lib uuid.lib)
objects=({buffer,hook,hde64,trampoline,console,input,spawn,flow,patterns,vehparts,events,menuapi,hooks,crash,pipe,rpfmods,visehost,shvihost,ttpf,hidpad,audio,present,textlabel,bundle,radio,gamefields,keyclaims,entityowners,textures,pose,peddress,plate,updates,picture,catalog,gameatlas,thumbs,handling,overlay,trace}.obj)
lld-link /dll /Brepro /out:ViceHook.dll core.obj "${objects[@]}" "${libs[@]}"
# Separate offline executable. Never link the test's stand-in handlers into the DLL.
clang-cl "${flags[@]}" /std:c++17 /EHa "$here/tests/vicehook.cpp" /Foobserver-test.obj
lld-link /out:observer-test.exe observer-test.obj "${objects[@]}" "${libs[@]}"
