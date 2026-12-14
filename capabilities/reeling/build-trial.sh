#!/usr/bin/env bash
# F02 opt-in read-only fight trial probe. Same toolchain and SDK as build-observer.sh.
set -euo pipefail
cd "$(dirname "$0")/../.."
source "${CLUB_ENV:-../larp-build/env.sh}"
sdk=${VICE_SDK:-../mod-dev/vicehook-0.9.0/SDK}
mkdir -p .build
clang-cl --target=x86_64-pc-windows-msvc /nologo /std:c++17 /EHa /O2 /MT /c /DNOMINMAX /DWIN32_LEAN_AND_MEAN \
  /I"$sdk/inc" $INC -Wno-nonportable-include-path /Fo.build/F02.obj capabilities/reeling/trial.cpp
lld-link /dll /out:.build/F02.asi /libpath:"$MSVC/lib/x64" /libpath:"$SDKL/ucrt/x64" \
  /libpath:"$SDKL/um/x64" .build/F02.obj "$sdk/lib/ViceHook.lib" kernel32.lib
