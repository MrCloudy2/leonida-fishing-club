#!/usr/bin/env bash
# Private offline package for the verified V01 build. Never installs.
set -euo pipefail
cd "$(dirname "$0")/../../.."
source "${CLUB_ENV:-../larp-build/env.sh}"
release=$(realpath "${V01_BUILD:-.build/release}")
sdk=$release/vicehook
[[ $(git -C "$sdk" rev-parse HEAD) == 01ab1838b89446963f27db5faad2a047b6cb1138 ]]
[[ -z $(git -C "$sdk" status --porcelain) ]]
dir=capabilities/counter/dock-trial
out=.build/dock
pkg=$out/package
mkdir -p "$out"
if [[ ! -f $out/lua.tar.gz ]]; then
    curl -fsSL https://www.lua.org/ftp/lua-5.4.7.tar.gz -o "$out/lua.tar.gz"
fi
echo "9fbf5e28ef86c69858f6d3d34eccc32e911c1a28b4120ff3e84aaa70cfbf1e30  $out/lua.tar.gz" | sha256sum -c -
rm -rf "$out/obj" "$out/lua-5.4.7" "$pkg"
mkdir -p "$out/obj" "$pkg/mods" "$pkg/notices"
tar xzf "$out/lua.tar.gz" -C "$out"
lua=$out/lua-5.4.7/src
python3 - > "$out/embedded.h" <<'PY'
from pathlib import Path
for name in ['capabilities/counter/dock-trial/dock.lua', 'capabilities/counter/counter.lua',
             'capabilities/counter/trial/ledger.lua', 'capabilities/shop/shop.lua',
             'Club/species.txt', 'Club/guide.txt']:
    p = Path(name)
    print(f'static constexpr char {p.stem}[] = R"DOCK({p.read_text()})DOCK";')
PY
# Link only the core and base, math, table and string libraries.
flags=(--target=x86_64-pc-windows-msvc /nologo /O2 /MT /c /utf-8 /DNOMINMAX /DWIN32_LEAN_AND_MEAN
       /D_CRT_SECURE_NO_WARNINGS /I"$sdk/sdk/inc" /I"$lua" /I"$out" $INC -Wno-nonportable-include-path)
clang-cl "${flags[@]}" /Fo"$out/obj/" "$lua"/{lapi,lcode,lctype,ldebug,ldo,ldump,lfunc,lgc,llex,lmem,lobject,lopcodes,lparser,lstate,lstring,ltable,ltm,lundump,lvm,lzio,lauxlib,lbaselib,lmathlib,lstrlib,ltablib}.c
clang-cl "${flags[@]}" /std:c++17 /W4 /Fo"$out/obj/dock.obj" "$dir/dock.cpp"
lld-link /dll /Brepro /implib:"$out/DockTrial.lib" /out:"$pkg/mods/DockTrial.asi" /libpath:"$MSVC/lib/x64" /libpath:"$SDKL/ucrt/x64" \
    /libpath:"$SDKL/um/x64" "$out"/obj/*.obj "$release/out/ViceHook.lib" kernel32.lib user32.lib
cp "$release/out/ViceHook.dll" "$release/ViceMenu.asi" "$pkg/mods/"
cp "$sdk"/{LICENSE,NOTICE.md,data/LICENSE-nativedb} "$pkg/notices/"
cp "$release/minhook/LICENSE.txt" "$pkg/notices/MinHook.txt"
cp LICENSE "$pkg/notices/Club-LICENSE"
cp "$dir/NOTICE.md" "$pkg/Dock-NOTICE.md"
cd "$pkg"
echo '3f203942c196f65012a1913bc7b6eb3b5594a0301e9e4b2f963881d15238d044  mods/ViceHook.dll
659bb6c4c77180221fc17cf387d4f323c910ef39299521c6c76aab950f0f8ee7  mods/ViceMenu.asi' | sha256sum -c -
diff -u <(printf '%s\n' DockTrial.asi ViceHook.dll ViceMenu.asi) <(find mods -mindepth 1 -printf '%P\n' | LC_ALL=C sort)
sha256sum mods/* > SHA256SUMS
sha256sum -c SHA256SUMS
