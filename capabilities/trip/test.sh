#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
d=$(mktemp -d)
trap 'rm -rf "$d"' EXIT
"${CXX:-c++}" -std=c++17 capabilities/trip/close-test.cpp -o "$d/close-test"
"$d/close-test"
echo '{"home":[55,215,1],"shop":[100,200,3],"dealer9":[900,200,10],"dock":[60,210,1]}' > "$d/config"
echo '[{"name":"Stoplight Parrotfish","radius":25,"lure":"Small saltwater","x":1,"y":2},{"name":"Atlantic Spanish Mackerel","radius":25,"lure":"Small saltwater","x":3,"y":4}]' > "$d/atlas"
SCRIPTS_ONLY=1 python capabilities/trip/build.py "$d/pkg" "$d/atlas" "$d/config"
lua5.4 capabilities/trip/test.lua "$d/pkg/mods/scripts/Club"

sed -i 's/"name":"Stoplight/"key":"55583DCC6F7F4F4D","guide":"Bay","name":"Stoplight/;s/"name":"Atlantic/"key":"C70D3751ADB2F360","guide":"Sea","name":"Atlantic/' "$d/atlas"
SCRIPTS_ONLY=1 python capabilities/trip/build.py "$d/open" "$d/atlas" "$d/config"
lua5.4 capabilities/trip/test.lua "$d/open/mods/scripts/Club"
