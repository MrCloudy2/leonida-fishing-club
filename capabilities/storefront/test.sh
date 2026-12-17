#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
d=$(mktemp -d)
trap 'rm -rf -- "$d"' EXIT
base=capabilities/storefront
"${CXX:-c++}" -std=c++17 -Wall -Wextra -Werror "$base/test.cpp" -o "$d/host"
"$d/host"
N01_ALERT=1 SCRIPTS_ONLY=1 "$base/package.sh" "$d/shop" 1 2 3
lua5.4 capabilities/counter/supplier/test.lua "$d/shop/mods/scripts/Club" "" native
N01_ALERT=1 N01_BENCH=1 SCRIPTS_ONLY=1 "$base/package.sh" "$d/bench" 1 2 3
lua5.4 "$base/test.lua" "$d/bench/mods/scripts/Club"
# N04 drawn storefront: the default fixture package (no alert client), pad, keyboard and rebinds.
SCRIPTS_ONLY=1 "$base/package.sh" "$d/drawn" 1 2 3
lua5.4 "$base/drawn.lua" "$d/drawn/mods/scripts/Club"
# N05: the same package with a private locations.txt: door facing, second site, markers, restart.
lua5.4 "$base/sites.lua" "$d/drawn/mods/scripts/Club"
# The same layout over synthetic ledgers, rasterised at 720p and 1080p for both input styles.
lua5.4 "$base/preview.lua" > "$d/scenes.jsonl"
if python3 -c "import PIL" 2>/dev/null; then
    python3 "$base/render.py" "$d/scenes.jsonl" "$d/preview" --check
else
    echo "Pillow missing: preview rasterisation skipped"
fi
# With the pinned ViceHook checkout, draw every scene inside its own offline Lua host.
if [[ -n ${VICEHOOK_SRC:-} ]]; then
    [[ $(git -C "$VICEHOOK_SRC" rev-parse HEAD) == 253970c86cd931351a26370b34de96e5970820dd ]]
    mkdir "$d/pinned" "$d/pinned/ShopPreview"
    lua5.4 "$base/preview.lua" views > "$d/pinned/views.json"
    lua5.4 "$base/pinned.lua" "$VICEHOOK_SRC/template-lua/tools" "$d/pinned"
fi
