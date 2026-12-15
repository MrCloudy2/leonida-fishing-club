#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
source "${CLUB_ENV:-../larp-build/env.sh}"
sdk=${VICE_SDK:-../mod-dev/vicehook-0.9.0/SDK}
mkdir -p .build
clang-cl --target=x86_64-pc-windows-msvc /nologo /std:c++17 /O2 /MT /c /DNOMINMAX /DWIN32_LEAN_AND_MEAN \
  /I"$sdk/inc" $INC -Wno-nonportable-include-path /Fo.build/M01.obj capabilities/markers/demo.cpp
lld-link /dll /out:.build/M01.asi /libpath:"$MSVC/lib/x64" /libpath:"$SDKL/ucrt/x64" \
  /libpath:"$SDKL/um/x64" .build/M01.obj "$sdk/lib/ViceHook.lib" kernel32.lib
clang-cl --target=x86_64-pc-windows-msvc /nologo /std:c++17 /O2 /MT /W4 /c /DNOMINMAX /DWIN32_LEAN_AND_MEAN \
  /I"$sdk/inc" $INC -Wno-nonportable-include-path /Fo.build/M02-check.obj capabilities/markers/shop_check.cpp
