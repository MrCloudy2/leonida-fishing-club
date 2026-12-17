#!/usr/bin/env bash
# N03 location registry, marker lifecycle and multi-site walkthrough. Lua 5.4, any directory.
set -euo pipefail
cd "$(dirname "$0")/../.."
out="$(mktemp -d)"
trap 'rm -rf "$out"' EXIT
lua5.4 capabilities/locations/test.lua
lua5.4 capabilities/locations/walkthrough.lua > "$out/walk.txt"
grep -q "Talk intent at the lake -> Dot stays at Key Lento" "$out/walk.txt"
grep -q "late commit: refused (quote from another site)" "$out/walk.txt"
grep -q "notice: Left Key Lento landing. Nothing was sold or bought" "$out/walk.txt"
grep -q "5.6 m east of the jetty: Port Gellhorn pier" "$out/walk.txt"
grep -q "our blips left: 0  foreign kept: true" "$out/walk.txt"
grep -q "waypoint-style markers created: 0" "$out/walk.txt"
test "$(grep -c '^   r:777:' "$out/walk.txt")" -eq 2
echo "Location walkthrough OK"
