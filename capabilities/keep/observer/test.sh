#!/usr/bin/env bash
# E01d one-command test (C++17 with threads, Python 3, Lua 5.4). All output goes to one new temporary folder.
#   E01D_LIVE=<private keep-trial.log>   also re-run a live E01b capture through the watcher path (never committed)
#   E01D_BUILD=1                         also cross-build the .asi against the V02 pin and load it under Wine
#                                        (needs CLUB_ENV's toolchain, Wine, and VICEHOOK_SRC or network for the pin)
set -euo pipefail
cd "$(dirname "$0")/../../.."
work=$(mktemp -d "${TMPDIR:-/tmp}/e01d-test.XXXXXX")
trap 'rm -rf "$work"' EXIT
mkdir "$work/fixtures" "$work/lua"
"${CXX:-c++}" -std=c++17 -O2 -Wall -Wextra -Werror -pthread capabilities/keep/observer/test.cpp -o "$work/test"
"$work/test" "$work/fixtures" ${E01D_LIVE:+"$E01D_LIVE"}
python3 -B capabilities/keep/observer/test_observer.py "$work/fixtures"
python3 -B capabilities/keep/integration/bridge.py synthetic "$work/fixtures" > "$work/bridge.txt"
lua5.4 capabilities/keep/observer/test_connect.lua "$work/lua" "$work/bridge.txt"
if [[ ${E01D_BUILD:-} == 1 ]]; then
    KEEP_OBSERVER_BUILD="$work/build" capabilities/keep/observer/build.sh | tail -3
    KEEP_OBSERVER_BUILD="$work/build2" capabilities/keep/observer/build.sh >/dev/null
    cmp "$work/build/package/mods/ClubKeepObserver.asi" "$work/build2/package/mods/ClubKeepObserver.asi"
    echo "ok  reproducible .asi"
    capabilities/keep/observer/wintest.sh "$work/build"
fi
