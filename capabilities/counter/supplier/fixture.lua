-- Build-time only. Make a separate, pre-linked test Club with two verified sample keeps.
local dir,x,y,z=table.unpack(arg)
local shop=dofile(dir.."/shop.lua")
local L=assert(loadfile(dir.."/ledger.lua"))(shop)
local store=L.files(dir)
local cat=assert(shop.parse_catalogue(store.read("species.txt"),store.read("guide.txt")))
local function coordinate(n)
    n=tonumber(n)
    assert(n and math.abs(n)<1e7,"expected trial x y z")
    return n
end
local setup=([[
-- Disposable supplier fixture. Refuse an ordinary or missing Club.
assert((vh.read_file("shop-anchor.txt") or ""):match("^anchor v1 fixture "))
assert((vh.read_file("club.txt") or ""):match("^[^\n]+\n[^\n]+\nidle\n"))
vh.club_fixture=true
vh.club_evidence={identity=function() return {owner="fixture",verified=true} end,
    mission=function() return false end}
vh.club_supplier={x=%.12g,y=%.12g,z=%.12g}
]]):format(coordinate(x),coordinate(y),coordinate(z))
assert(not store.read("club.txt") and not store.read("shop-anchor.txt"))
local id={owner="fixture",session="777",verified=true}
store.replace("club.txt","v1 777 26 26 400 1 0 - 0\nFixture only\nidle\nserial 0\nmember 1 60 0 0 -\ncapacity 6\n")
local v=assert(L.import(store,cat,id))
for i,key in ipairs({"7EFE132328B8A025","F2ECFE4F3DADC788"}) do
    local catch={session=id.session,landing=i,key=key,oz=8+i,verified=true}
    local ctx={owner=id.owner,session=id.session,minute=1,area={session=id.session,landing=i,permitted=true}}
    v=assert(L.keep(store,cat,v,catch,ctx,catch))
end
store.replace("main.lua",setup..store.read("main.lua"))
