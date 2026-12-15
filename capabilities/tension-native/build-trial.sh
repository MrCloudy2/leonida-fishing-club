#!/usr/bin/env bash
# F05b opt-in Windows build for a later trial. Offline: it builds files under .build/ only.
#  - tension-native.obj: the ViceHook draw sink, compiled against the 0.9.0 SDK headers.
#    No link step, so no .asi or .dll exists to install.
#  - tension-native-tool.exe: the headless preview tool. If Wine is present it renders the
#    golden frames, which must match the Linux hashes, and its views must match Python.
# Same toolchain as capabilities/reeling/build-trial.sh: clang-cl, lld-link, CLUB_ENV, VICE_SDK.
set -euo pipefail
cd "$(dirname "$0")/../.."
source "${CLUB_ENV:-../larp-build/env.sh}"
sdk=${VICE_SDK:-../mod-dev/vicehook-0.9.0/SDK}
out=.build/tension-native/win
mkdir -p "$out"
common=(--target=x86_64-pc-windows-msvc /nologo /std:c++17 /O2 /MT /fp:precise /W4 /WX /DNOMINMAX
        /DWIN32_LEAN_AND_MEAN -Wno-nonportable-include-path -Wno-msvc-not-found /D_CRT_SECURE_NO_WARNINGS)
# shellcheck disable=SC2086
clang-cl "${common[@]}" /c /I"$sdk/inc" $INC /Fo"$out/tension-native.obj" capabilities/tension-native/sink.cpp
# shellcheck disable=SC2086
clang-cl "${common[@]}" -fuse-ld=lld /EHsc $INC /Fe"$out/tension-native-tool.exe" /Fo"$out/" capabilities/tension-native/tool.cpp \
  /link /libpath:"$MSVC/lib/x64" /libpath:"$SDKL/ucrt/x64" /libpath:"$SDKL/um/x64"
echo "built $out/tension-native.obj and $out/tension-native-tool.exe (nothing to install)"
if command -v wine >/dev/null && [[ -f .build/tension-native/synthetic.ops ]]; then
  # A private prefix under .build, so the user's own Wine prefix is never touched.
  WINEPREFIX="$PWD/$out/wineprefix" WINEDLLOVERRIDES="mscoree,mshtml=" WINEDEBUG=-all \
    wine "$out/tension-native-tool.exe" preview --ops .build/tension-native/synthetic.ops \
    --out "$out/golden" --no-png >/dev/null 2>&1
  tr -d '\r' < "$out/golden/hashes.txt" | diff -u capabilities/tension-native/golden-frames.txt -
  echo "Windows build renders the golden frames"
  # The same views as Python from the Windows build (MSVC runtime), on a few streams.
  printf '#!/usr/bin/env bash\nWINEPREFIX="%s" WINEDLLOVERRIDES="mscoree,mshtml=" WINEDEBUG=-all wine "%s" "$@" 2>/dev/null | tr -d "\\r"\n' \
    "$PWD/$out/wineprefix" "$PWD/$out/tension-native-tool.exe" > "$out/tool-wine"
  chmod +x "$out/tool-wine"
  python3 -B capabilities/tension-native/differential.py --seeds 2 --tool "$out/tool-wine"
fi
