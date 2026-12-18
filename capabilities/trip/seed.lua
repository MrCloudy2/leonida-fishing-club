local dir=...
local shop=dofile(dir.."/shop.lua")
local L=assert(loadfile(dir.."/ledger.lua"))(shop)
local store=L.files(dir)
local cat=assert(shop.parse_catalogue(store.read("species.txt"),store.read("guide.txt")))
assert(not store.read("club.txt") and not store.read("shop-anchor.txt"))
store.replace("club.txt","v1 777 0 0 0 1 0 - 0\nPractice only\nidle\nserial 0\nmember 1 9999999999 0 0 -\ncapacity 6\n")
assert(L.import(store,cat,{owner="loop1",session="777",verified=true}))
