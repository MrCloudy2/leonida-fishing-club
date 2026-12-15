#!/usr/bin/env bash
# E01b opt-in trial build. Offline: writes only under .build/keep-trial/. Installs and launches nothing.
# Same toolchain and pinned sources as scripts/build-release.sh and build.sh (clang-cl, lld-link, CLUB_ENV).
# The result is the Club's ViceHook with the passive keep trial observer, plus the Club Lua files and an
# opt-in keep-trial.on whose first line selects a synthetic informational lock (lock=no-pass by default).
set -euo pipefail
cd "$(dirname "$0")/../../.."
here=$PWD
source "$(realpath "${CLUB_ENV:-../larp-build/env.sh}")"
top=.build/keep-trial
src=$top/src
get_source() {
    local path="$src/$1" upstream="$2" commit="$3"
    if [[ ! -e "$path" ]]; then
        git init -q "$path"
        git -C "$path" fetch -q --depth 1 "https://github.com/$upstream.git" "$commit"
        git -C "$path" checkout -q --detach FETCH_HEAD
    fi
    if [[ $(git -C "$path" rev-parse HEAD) != "$commit" || -n $(git -C "$path" status --porcelain) ]]; then
        echo "Expected clean $upstream at $commit in $path" >&2
        exit 1
    fi
}
mkdir -p "$src"
get_source vicehook 0x000NULL/vicehook c4f35328796b0b5119c0e2b1412a7839b10870fe
get_source minhook TsudaKageyu/minhook 9fbd087432700d73fc571118d6a9697a36443d88
rm -rf "$top/out" "$top/package"
mkdir -p "$top/out"
cd "$top/out"
# Root prepare.py reads ../vicehook and ../minhook relative to out/.
ln -sfn src/vicehook ../vicehook
ln -sfn src/minhook ../minhook
python3 "$here/capabilities/keep/trial/prepare.py"
flags=(--target=x86_64-pc-windows-msvc /nologo /Brepro /c /O2 /MT /DNOMINMAX /DWIN32_LEAN_AND_MEAN /I../minhook/include /I../minhook/src
       /I../vicehook/src /I"$here/capabilities/keep/trial" /I"$here" $INC -Wno-nonportable-include-path -Wno-ignored-attributes)
clang-cl "${flags[@]}" ../minhook/src/{buffer,hook,hde/hde64}.c trampoline.c
clang-cl "${flags[@]}" /std:c++17 /EHa ../vicehook/src/{core,console,input,spawn,flow,patterns,vehparts}.cpp
clang-cl "${flags[@]}" /std:c++17 /EHa overlay.cpp trace.cpp
lld-link /dll /Brepro /out:ViceHook.dll /libpath:"$MSVC/lib/x64" /libpath:"$SDKL/ucrt/x64" /libpath:"$SDKL/um/x64" *.obj \
  psapi.lib user32.lib gdi32.lib ole32.lib advapi32.lib shell32.lib uuid.lib
cd "$here"
pkg=$top/package
mkdir -p "$pkg/mods/scripts/Club" "$pkg/notices"
cp "$top/out/ViceHook.dll" "$pkg/mods/"
cp Club/{main.lua,manifest.ini,species.txt,guide.txt} "$pkg/mods/scripts/Club/"
printf '%s\n' "${KEEP_TRIAL_LOCK:-lock=no-pass}" > "$pkg/mods/scripts/Club/keep-trial.on"
cp LICENSE "$pkg/notices/Club-LICENSE"; cp NOTICE.md "$pkg/notices/Club-NOTICE.md"
cp "$src/vicehook/LICENSE" "$pkg/notices/ViceHook-LICENSE"; cp "$src/vicehook/NOTICE.md" "$pkg/notices/ViceHook-NOTICE.md"
cp "$src/vicehook/data/LICENSE-nativedb" "$pkg/notices/"
cp "$src/minhook/LICENSE.txt" "$pkg/notices/MinHook.txt"
(cd "$pkg" && find mods -type f -print0 | sort -z | xargs -0 sha256sum > SHA256SUMS)
echo "built $pkg (nothing installed)"
cat "$pkg/SHA256SUMS"
