#!/usr/bin/env bash
# QUEST01 tests, scripted walkthrough and a piped interactive session. Lua 5.4, any directory.
# Outputs go to a fresh temporary folder that is removed on exit.
set -euo pipefail
cd "$(dirname "$0")/../.."
out="$(mktemp -d)"
trap 'rm -rf "$out"' EXIT
lua5.4 capabilities/quest/test.lua
lua5.4 capabilities/quest/demo.lua > "$out/demo.txt"
grep -q "NOTICE Quest complete: First delivery. Unlocked: Dot's tide chart" "$out/demo.txt"
test "$(grep -c "Quest complete" "$out/demo.txt")" -eq 1
printf 'land\nphone\nb\na\nquit\n' | lua5.4 capabilities/quest/demo.lua -i > "$out/interactive.txt"
grep -q "NOTICE New Club quest: First delivery" "$out/interactive.txt"
git diff --quiet -- Club capabilities/shop capabilities/counter
echo "Quest walkthrough OK"
