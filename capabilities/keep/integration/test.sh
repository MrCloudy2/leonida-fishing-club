#!/usr/bin/env bash
# E01c offline regression suite: C++17, Lua 5.4 and Python 3, from a clean checkout. Every output
# (binaries, Club folders, E01b fixtures) goes to one new temporary folder that is removed on exit.
set -euo pipefail
cd "$(dirname "$0")/../../.."
work=$(mktemp -d "${TMPDIR:-/tmp}/e01c-test.XXXXXX")
trap 'rm -rf "$work"' EXIT
mkdir "$work/fixtures" "$work/club" "$work/lua"
CXX=${CXX:-c++}
# E01b fixtures from the merged trial test, replayed with the merged replay.py.
"$CXX" -std=c++17 -O2 capabilities/keep/trial/test.cpp -o "$work/trial"
KEEP_TRIAL_FIXTURES="$work/fixtures" "$work/trial" >/dev/null
python3 -B capabilities/keep/integration/bridge.py synthetic "$work/fixtures" >"$work/bridge.txt"
lua5.4 capabilities/keep/integration/test.lua "$work/lua" "$work/bridge.txt"
"$CXX" -std=c++17 -O2 -Wall -Wextra -Werror capabilities/keep/integration/native.cpp -o "$work/native"
"$work/native" test "$work/club"
grep '^E01C missing' "$work/bridge.txt"
