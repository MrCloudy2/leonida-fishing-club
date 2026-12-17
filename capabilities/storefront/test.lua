-- Exercise the optional keyboard bench without a controller. Player movement is
-- measured separately from placement, and an outstanding quote must disappear.
local folder=...
local files={}
for _,name in ipairs({"main.lua","supplier.lua","dot.lua","quest.lua","shop.lua","ledger.lua","counter.lua","registry.lua","sites.lua","desk.lua","markers.lua","sitehooks.lua",
    "storefront.lua","species.txt","guide.txt","club.txt","shop-anchor.txt"}) do
    local f=assert(io.open(folder.."/"..name))
    files[name]=f:read("a")
    f:close()
end
local now,x,key,body,reply=1000,10
local frames,callbacks={},{}
vh={
    session=function() return 1024 end,ticks=function() return now end,
    log=function(...) assert(...~="Counter stopped",table.concat({...}," ")) end,
    notify=function() end,on_frame=function(fn) frames[#frames+1]=fn end,
    on=function(n,fn) callbacks[n]=fn end,
    ui={window=function(_,_,_,_,draw) assert(not body);draw() end,label=function() end,focus=function() end},
    page=function() return {clear=function() end,info=function() end,action=function() end} end,
    read_file=function(n) return files[n] end,write_file=function(n,s) files[n]=s end,
    mouse=function() return {} end,pad=function() end,
    key_pressed=function(k) return key==k end,key_down=function(k) return key==k end,
    block_input=function(k) assert(k:match("^[UOYHPB]$")) end,
    native=function(n)
        if n=="PLAYER::PLAYER_PED_ID" then return 42 end
        if n=="ENTITY::GET_ENTITY_COORDS" then return {x=x,y=10,z=2} end
        if n:find("^CAM::") then return true end
        if n:find("^PED::") then return false end
        return assert(({YEAR=2026,MONTH=5,DAY_OF_MONTH=10,HOURS=12,MINUTES=0})[n:match("CLOCK::GET_CLOCK_(.*)")])
    end,
    emit=function(n,s)
        assert(n=="Club.Page.v1")
        local token,text=s:match("^(key_lento:%d+:%d+:)%d+:(.*)$")
        assert(token)
        reply,body=token.."ok",text~="" and text or nil
        return true
    end,
}
assert(load(files["main.lua"]))()
local function frame(k)
    key,now=k,now+100
    if reply then callbacks["Club.Page.reply.v1"]("",reply); reply=nil end
    for _,fn in ipairs(frames) do fn() end
end
local function press(k) frame(k);frame();frame() end
press("PAGEDOWN");press("PAGEDOWN")
local before=files["club.txt"]
press("Y");assert(body:find("[SELL FISH]",1,true))
press("Y");assert(body:find("Buy Shore"))
press("P");assert(body:find("P   Confirm"))
local old=reply
x=15;press("P")
assert(not body and before==files["club.txt"])
x=10;press();press("Y");frame("Y")
assert(body:find("Buy Shore"))
reply=nil;frame()
reply=old;frame("P")
assert(body:find("Buy Shore") and not body:find("Confirm"))
frame();press("B");assert(not body and files["club.txt"]==before)
print("Keyboard fixture: placement, native quote, distance, stale reply and release OK")
