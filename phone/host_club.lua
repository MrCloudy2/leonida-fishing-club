-- SPDX-License-Identifier: GPL-3.0-only
-- P02 test driver. Runs the unchanged Club/main.lua against a real Club folder, so the
-- phone host and Lua exchange phone.txt and action.txt through the file system.
-- Usage: lua5.4 host_club.lua <Club folder> <Club/main.lua>. One command per stdin line,
-- answered with "ok". Synthetic clock and wallet only. No game, save or network.
local dir,main=arg[1],arg[2]
local time,frame,seq=0,nil,0
local calendar={YEAR=2026,MONTH=11,DAY_OF_MONTH=29,HOURS=11,MINUTES=30}
local wallet={["PLAYER::PLAYER_PED_ID"]=1,["INVENTORY::_INVENTORY_GET_INVENTORY_ID_FROM_PED"]=1,
    ["INVENTORY::_INVENTORY_GET_INVENTORY_ITEM_COUNT_WITH_ITEMID"]=1000}
local claim
local function path(n) return dir.."/"..n end
vh={ticks=function()return time end,session=function()return 999 end,
    read_file=function(n)
        local f=io.open(path(n),"rb")
        if not f then return nil end
        local t=f:read("a");f:close()
        return t
    end,
    write_file=function(n,v)local f=assert(io.open(path(n),"wb"));f:write(v);f:close()end,
    on_frame=function(fn)frame=fn end,log=function()end,notify=function()end,
    native=function(n)
        local c=n:match("GET_CLOCK_(.+)")
        if c then return calendar[c] end
        return wallet[n]
    end,
    page=function()return {action=function(_,_,fn)claim=fn end,clear=function()claim=nil end,info=function()end}end}
local function tick() time=time+300;frame() end
for line in io.lines() do
    local cmd,arg1=line:match("^(%S+)%s*(.*)$")
    if cmd=="launch" then dofile(main);tick()
    elseif cmd=="tick" then tick()
    elseif cmd=="catch" then
        seq=seq+1
        vh.write_file("landings.txt","999\n"..seq.." "..arg1.." 1.5 0\n")
        tick()
    elseif cmd=="claim" then assert(claim,"no claim offered")();tick()
    elseif cmd=="pay" then
        -- What the wallet bridge writes after a verified payment.
        local r,id,a,b=assert(vh.read_file("club.txt"):match("\nclaim (%d+) (%d+) (%d+) (%d+) %d+\n"))
        vh.write_file("receipt.txt",table.concat({r,id,a,b,"paid"}," ").."\n")
        tick()
    else error("unknown command "..line) end
    io.write("ok\n");io.flush()
end
