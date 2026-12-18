#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
d=$(mktemp -d)
trap 'rm -rf "$d"' EXIT
echo '{"home":[55,215,1],"shop":[100,200,3],"dealer9":[900,200,10],"dock":[60,210,1]}' > "$d/config"
echo '[{"name":"Stoplight Parrotfish","lure":"Small saltwater","x":1,"y":2},{"name":"Atlantic Spanish Mackerel","lure":"Small saltwater","x":3,"y":4}]' > "$d/atlas"
SCRIPTS_ONLY=1 python capabilities/trip/build.py "$d/pkg" "$d/atlas" "$d/config"
lua5.4 capabilities/trip/test.lua "$d/pkg/mods/scripts/Club"
