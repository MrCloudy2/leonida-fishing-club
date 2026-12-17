#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
d=$(mktemp -d)
trap 'rm -rf -- "$d"' EXIT
base=capabilities/storefront
"${CXX:-c++}" -std=c++17 -Wall -Wextra -Werror "$base/test.cpp" -o "$d/host"
"$d/host"
SCRIPTS_ONLY=1 "$base/package.sh" "$d/shop" 1 2 3
lua5.4 capabilities/counter/supplier/test.lua "$d/shop/mods/scripts/Club" "" native
N01_BENCH=1 SCRIPTS_ONLY=1 "$base/package.sh" "$d/bench" 1 2 3
lua5.4 "$base/test.lua" "$d/bench/mods/scripts/Club"
