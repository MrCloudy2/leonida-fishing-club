#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
d=$(mktemp -d)
trap 'rm -rf "$d"' EXIT
"${CXX:-c++}" -std=c++17 capabilities/trip/close-test.cpp -o "$d/close-test"
"$d/close-test"
echo '{"home":[55,215,1],"shop":[100,200,3],"dealer9":[900,200,10],"dock":[60,210,1]}' > "$d/config"
echo '[{"name":"Stoplight Parrotfish","radius":25,"lure":"Small saltwater","x":1,"y":2},{"name":"Atlantic Spanish Mackerel","radius":25,"lure":"Small saltwater","x":3,"y":4}]' > "$d/atlas"
# LOOP2 supersedes the keyless paid-lead replay: every package carries the open catalogue.
sed -i 's/"name":"Stoplight/"key":"55583DCC6F7F4F4D","guide":"Bay","name":"Stoplight/;s/"name":"Atlantic/"key":"C70D3751ADB2F360","guide":"Sea","name":"Atlantic/' "$d/atlas"
SCRIPTS_ONLY=1 python capabilities/trip/build.py "$d/open" "$d/atlas" "$d/config"
mkdir -p .build/trip-phone
TRIP_PHONE_OUT=$PWD/.build/trip-phone lua5.4 capabilities/trip/test.lua "$d/open/mods/scripts/Club"
lua5.4 capabilities/trip/career_test.lua
python3 capabilities/trip/balance.py --check
lua5.4 - <<'LUA'
local reveal=dofile("capabilities/trip/reveal.lua")
assert(not pcall(reveal,error,"default"))
local count,refresh=0,0
local step=reveal(function(name,p,id)
    assert(id==0x36548962)
    if name=="MAP::_SET_MINIMAP_FOW_SHOULD_UPDATE" then
        assert(p==true and count==573*733)
        refresh=refresh+1
    else
        assert(name=="HUD::SET_MINIMAP_FOW_REVEAL_COORDINATE")
        assert(p.x==-10500+count%573*25 and p.y==-8700+count//573*25 and p.z==0)
        count=count+1
    end
end,"disposable-map-test")
repeat
    local before=count
    local sent,done=step()
    assert(sent==count and count-before<=128)
until done
assert(step()==573*733 and refresh==1)
print("Map grid replay passed",count)
LUA
