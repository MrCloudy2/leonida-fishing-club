-- Packaged phone, ledger, XInput counter and marker replay with synthetic locations.
local dir=...
local pristine={}
for _,name in ipairs({"main.lua","supplier.lua","shopview.lua","dot.lua","quest.lua","shop.lua","ledger.lua",
    "counter.lua","registry.lua","sites.lua","desk.lua","markers.lua","sitehooks.lua","species.txt","guide.txt","locations.txt",
    "club.txt","shop-anchor.txt"}) do
    local f=assert(io.open(dir.."/"..name)); pristine[name]=f:read("a"); f:close()
end
local files,now,pad,frame,callbacks,texts,logs,writes,adds,removes,styles,natives
local pos   -- {x,y,z,h (degrees), water}
local mission,spawns=false,0
local cash,lures,claims=1000,0,0
local function launch(session)
    files={}
    for k,v in pairs(pristine) do files[k]=v end
    files["locations.txt"]=pristine["locations.txt"]
    return function(keep)
        if keep then for k,v in pairs(keep) do files[k]=v end end
        now,pad,callbacks,logs,writes,adds,removes,styles,natives=0,{},{},{},0,{},0,{},{}
        vh={
            session=function() return session end,ticks=function() return now end,
            log=function(...) local l=table.concat({...}," "); assert(not l:match("^Counter stopped"),l); logs[#logs+1]=l end,
            flow_state=function() return {running=true,busy=false,ticking=not mission} end,notify=function(t) logs[#logs+1]=t end,on_frame=function(fn) frame=fn end,on=function(n,fn) callbacks[n]=fn end,
            page=function() return {clear=function() end,info=function() end,action=function() end} end,
            read_file=function(n) return files[n] end,
            write_file=function(n,v) if n=="club.txt" then writes=writes+1 end files[n]=v end,
            mouse=function() return {x=0,y=0} end,pad=function() return pad end,
            key_down=function() return false end,key_pressed=function() return false end,block_input=function() end,
            text_width=function(t,size) return #t*size*0.3 end,
            spawn_vehicle=function(key) assert(key==0x1894B0C683E7E218 or key==0x5D1); spawns=spawns+1; return key==0x5D1 and 1002 or 1001 end,
            model_key=function(e) return e==1002 and 0x5D1 or 0x1894B0C683E7E218 end,
            find_model=function(n) assert(n=="dinghy"); return 0x5D1,"vehicle" end,
            give_weapon=function(ped,item) assert(ped==7 and item==0x145128D1); lures=lures+1; return true end,
            buffer=function() return {v=0,set_i32=function(b,_,v) b.v=v end,i32=function(b) return b.v end,set_f32=function(b,_,v) b.v=v end,f32=function(b) return b.v end} end,
            joaat=function(n) return #n end,
            marker_add=function(p,style)
                assert(style~="waypoint" and style~=0x85C4987B,"never a waypoint")
                adds[#adds+1]={x=p.x,y=p.y,z=p.z}; styles[#styles+1]=style
                return 100+#adds
            end,
            marker_remove=function() removes=removes+1; return true end,
            ui={window=function(t,_,_,_,d) texts[#texts+1]=t; d() end,label=function(t) texts[#texts+1]=t end,focus=function() end},
            draw={rect=function() end,line=function() end,poly=function() end,
                text=function(t) texts[#texts+1]=t end},
            native=function(n,a,b,c)
                if n=="MAP::BLIP_ADD_FOR_RADIUS" then assert(c==25);return 1234 end
                if n=="MAP::BLIP_ADD_MODIFIER" then assert(a==1234);return true end
                if n=="HUD::REMOVE_BLIP" then assert(a.v==1234);a.v=0;return end
                if n=="WATER::GET_WATER_HEIGHT_NO_WAVES" then b.v=1;return true end
                if n=="ENTITY::DOES_ENTITY_EXIST" then return true end
                if n=="VEHICLE::GET_PED_IN_VEHICLE_SEAT" then return nil end
                if n=="ENTITY::SET_ENTITY_COORDS" then return end
                if n=="PLAYER::PLAYER_PED_ID" then return 7 end
                if n=="CLOCK::GET_CLOCK_HOURS" then return 6 end
                if n=="CLOCK::GET_CLOCK_MINUTES" then return 5 end
                if n=="INVENTORY::_INVENTORY_GET_INVENTORY_ID_FROM_PED" then assert(a==7); return 9 end
                if n=="INVENTORY::_INVENTORY_GET_INVENTORY_ITEM_COUNT_WITH_ITEMID" then
                    assert(a==9 and c==true)
                    if b==0x7C407083 then return cash end
                    if b~=0x145128D1 then return 1 end; return lures
                end
                if n=="ENTITY::GET_ENTITY_COORDS" then return {x=pos.x,y=pos.y,z=pos.z} end
                if n=="ENTITY::GET_ENTITY_HEADING" then return pos.h and math.rad(pos.h) end
                if n=="ENTITY::IS_ENTITY_IN_WATER" or n=="PED::IS_PED_SWIMMING" then return pos.water==true end
                if n=="PED::IS_PED_IN_ANY_VEHICLE" then return false end
                if n=="PED::IS_PED_RUNNING_MOBILE_PHONE_TASK" then return false end
                if n=="MAP::_BLIP_ADD_STYLE" then natives[#natives+1]=n.." "..a.." "..b; return true end
                if n=="GRAPHICS::GET_SCREEN_COORD_FROM_WORLD_COORD" then b.v,c.v=0.5,0.45; return true end
                if n:match("^INTERIOR::") then return 0 end
                local clock={YEAR=2026,MONTH=5,DAY_OF_MONTH=10,HOURS=12,MINUTES=0}
                return assert(clock[n:match("CLOCK::GET_CLOCK_(.*)")],n)
            end,
        }
        assert(load(files["main.lua"]))()
    end
end
-- wallet.inc: one claim on line 3 of club.txt, paid by the game's credit, answered in receipt.txt.
local function bridge()
    local club=files["club.txt"] or ""
    local run,id,amount,before=club:match("^[^\n]+\n[^\n]+\nclaim (%d+) (%d+) (%d+) (%d+) %d+\n")
    if not run or (files["receipt.txt"] or ""):match("^"..run.." "..id.." ") then return end
    assert(tonumber(before)==cash)
    cash=cash+tonumber(amount); claims=claims+1
    files["receipt.txt"]=run.." "..id.." "..amount.." "..before.." paid\n"
end
local function tick(button,ms)
    bridge()
    texts,pad={},{}
    if button then pad[button]=true end
    now=now+(ms or 100)
    frame()
end
local function tap(b) tick(b); tick(nil,200) end
local function shown() return table.concat(texts," | ") end
local function see(t) assert(shown():find(t,1,true),shown().."\n  missing: "..t) end
local function absent(t) assert(not shown():find(t,1,true),shown().."\n  unexpected: "..t) end
local function settle(n) for _=1,n or 8 do tick(nil,200) end end
local function logged(t) for _,l in ipairs(logs) do if l:find(t,1,true) then return true end end end
-- Walks in 10 m steps (never "travel") to a point.
local function walk(x,y,z,h)
    while true do
        local dx,dy,dz=x-pos.x,y-pos.y,z-pos.z
        local d=math.sqrt(dx*dx+dy*dy+dz*dz)
        if d<=10 then pos={x=x,y=y,z=z,h=h}; tick(nil,200); return end
        pos={x=pos.x+dx/d*10,y=pos.y+dy/d*10,z=pos.z+dz/d*10,h=h}
        tick(nil,200)
    end
end

pos={x=60,y=200,z=3,h=270}
launch(4242)({["trip.on"]="practice"})
settle(12)
local function press(id)
    local phone=files["phone.txt"]
    local cmd=assert(phone:match("!([^\n|]+ "..id..")|"),phone.." missing "..id)
    files["action.txt"]=cmd
    settle(3)
end
local function land(n)
    files["landings.txt"]=(files["landings.txt"] or "4242\n")..n.." 55583DCC6F7F4F4D 1.5 "..n.."\n"
    settle(3)
end
if files["phone.txt"]:find("@Catalogue") then
    assert(files["phone.txt"]:find("Small saltwater") and files["phone.txt"]:find("Mark location"))
    press("area_1");assert(logged("Trip radius area_1"))
    press("area_2");assert(logged("Trip radius area_2"))
    press("hide")
    -- Guide $12 x 6 = $72, +$2 per whole pound, +$18 above the 2 lb challenge, dealer +25%.
    assert(vh.club_trip.price("55583DCC6F7F4F4D",32,true)==76)
    assert(vh.club_trip.price("55583DCC6F7F4F4D",33,true)==94)
    assert(vh.club_trip.price("55583DCC6F7F4F4D",24,false)==92)
    assert(files["phone.txt"]:find("$72 legal / $90 dealer",1,true) and files["phone.txt"]:find("# CASH ON YOU\n$1000",1,true) and files["phone.txt"]:find("0 of 6 fish",1,true))
    local loaners=spawns;press("fast");assert(spawns==loaners+1 and logged("Trip fast boat Dinghy 1002"))
    press("fast");assert(spawns==loaners+1)   -- an empty fast boat is moved, never duplicated
    press("lure");assert(files["lure-request.txt"]:match("^4242 %d+\n$"));lures=1;settle(12);assert(logged("Trip lure count 0 1"))
    -- Fight readout: calm, then a struggle, then a snapped line; then a landed fight.
    local function rod(phase,flags,t,pull,line) files["fight.txt"]=("4242 %d %d %d %.3f %.4f 0 %.3f 1 0.470 -1200 31000 255\n"):format(now,phase,flags,t,pull,line) end
    rod(9,0,0.05,0.07,30);tick(nil,60);see("REEL");see("LINE TENSION");see("FISH ENERGY");absent("STOP REELING")
    rod(9,8,0.30,0.14,29);tick(nil,60);see("STOP REELING");see("Fish is fighting");see("snaps at 100%")
    rod(9,0,0.10,0.07,28);tick(nil,60);see("next fight")
    rod(9,8,0.30,0.126,27);tick(nil,60);see("90%")
    for i=0,5 do rod(9,8,0.60+i*0.02,0.126,27);tick(nil,60) end;see("Line snaps in ~");see("70%")
    rod(10,0,0,0,0);tick(nil,60);rod(10,2,0,0,0);for _=1,12 do tick(nil,60) end;see("LINE SNAPPED")
    assert(files["fights.txt"]:match(" snapped %d+ 2 0.70 0.140 30.0\n$"),files["fights.txt"])
    rod(9,0,0.05,0.07,20);tick(nil,60);rod(11,0,0,0,0);tick(nil,60);see("LANDED")
    assert(files["catch-context.txt"]:match(" landed 06:05 [%d.-]+ [%d.-]+\n$"),files["catch-context.txt"])
    assert(select(2,files["fights.txt"]:gsub("\n",""))==2)
    files["fight.txt"]=nil;settle(30);absent("LANDED");absent("LINE TENSION")
    -- Lure out: the fish the script spawned nearby, most first; far or old spawns are left out.
    -- Spawn map: a circle around the angler allows Hogfish and Snook; Bluegill lies outside it.
    files["habitat.txt"]=("habitat v1 2\nS %f %f %f %f\nC %f %f 50\nF shallow 8B19306E7F81E808:1 F9E6D0D00315F95F:1\nF reef 14DD6EE78894DBED:0.0667\nS 9000 9000 9100 9100\nP 9000,9000 9100,9000 9100,9100\nF shallow 7EFE132328B8A025\n"):format(
        pos.x-50,pos.y-50,pos.x+50,pos.y+50,pos.x,pos.y)
    rod(8,0,0,0,25);tick(nil,60);see("BITING ON YOUR LURE");see("No fish spawned yet")
    files["spawns.txt"]=("4242 %d 55583DCC6F7F4F4D %.1f %.1f 0\n4242 %d 55583DCC6F7F4F4D %.1f %.1f 0\n4242 %d C70D3751ADB2F360 %.1f %.1f 0\n4242 %d C70D3751ADB2F360 9999 9999 0\n4141 %d C70D3751ADB2F360 %.1f %.1f 0\n"):format(
        now,pos.x+5,pos.y,now,pos.x,pos.y+8,now,pos.x-3,pos.y,now,now,pos.x,pos.y)
    files["spawns.txt"]=("4242 %d C70D3751ADB2F360 %.1f %.1f 0\n"):format(now-30000,pos.x,pos.y)..files["spawns.txt"]
    -- Ambient fish of another lure class nearby; a far one and a same-class one are left out.
    files["sonar.txt"]=("4242 %d\n8B19306E7F81E808 %.1f %.1f 0\n8D8BB9C60CC63D76 9999 9999 0\n55583DCC6F7F4F4D %.1f %.1f 0\n"):format(now,pos.x+20,pos.y,pos.x,pos.y)
    for _=1,7 do rod(8,0,0,0,25);files["sonar.txt"]=files["sonar.txt"]:gsub("^4242 %d+","4242 "..now);tick(nil,200) end
    see("2x  Stoplight Parrotfish");see("1x  Atlantic Spanish Mackerel");see("Small saltwater");absent("2x  Atlantic Spanish Mackerel")
    see("ALSO HERE, SWITCH LURE");see("Common Snook");see("Medium saltwater");absent("Permit")
    see("SPAWN MAP HERE");see("Hogfish");see("Cobia (rare)");absent("Hogfish (rare)");absent("Bluegill");assert(select(2,shown():gsub("Common Snook",""))==1)
    files["fight.txt"]=nil;files["spawns.txt"]=nil;files["sonar.txt"]=nil;settle(30);absent("BITING ON YOUR LURE")
    for n=1,6 do land(n);press("legal") end
    walk(99,200,3,270);settle();tap("right");tap("a");tap("up");tap("a");see("CONFIRM");see("UNPAID CASH");see("Sell 6 fish for $444")
    tick(nil,400);tap("a");see("RECEIPT");tap("a");tap("b");settle()
    -- Six 1 lb 8 oz fish at $74: one claim pays $444 into the wallet and clears the balance.
    assert(claims==1 and cash==1444,cash)
    assert(files["phone.txt"]:find("SOLD  $444   /   UNPAID  $0",1,true) and files["phone.txt"]:find("0 of 6"))
    assert(files["club.txt"]:match("^[^\n]+\n[^\n]+\nidle\n") and logged("Club paid $444 into your wallet"))
    -- One off-book fish at the dealer: $74 x 1.25 = $92, paid by a second claim.
    land(7);press("dealer")
    walk(898,200,10,0);settle(8);tap("right");tap("a");tap("up");tap("a");tick(nil,400);tap("a");see("RECEIPT");tap("a");tap("b");settle()
    assert(claims==2 and cash==1536,cash)
    local saved=files; launch(4243)(saved);settle()
    assert(claims==2 and cash==1536 and files["phone.txt"]:find("SOLD  $536   /   UNPAID  $0",1,true) and files["phone.txt"]:find("0 of 6"))
    print("Catalogue, fast boat, lure and six-fish cash sale passed");return
end
assert(spawns==1)
assert(files["phone.txt"]:find(" boat|") and files["phone.txt"]:find(" home|"))
press("recover");assert(spawns==1)
press("hide");assert(removes>0)
files["sonar.txt"]="4242 "..now.."\n55583DCC6F7F4F4D 65.0 200.0 0.0\n"
press("scan");settle(5);assert(#natives>0);absent("SONAR")
local before=removes
settle(20);assert(removes>before);press("scan")
press("free")
walk(1,2,3,0);settle();absent("CAST");absent("Parrotfish");press("hide")
land(1);press("release")
land(2);absent("KEEP /")
files["trip-input.txt"]="4242 2 "..now.." 1"
tick()
assert(not files["trip-close.txt"])
files["trip-input.txt"]="4242 1 "..now.." 1 77 10 20\n"
tick()
assert(not files["trip-close.txt"])
files["trip-input.txt"]="4242 2 "..now.." 1 77 10 20\n"
tick()
assert(files["trip-close.txt"]==files["trip-input.txt"])
tick()
land(3);press("dealer")
assert(files["phone.txt"]:find("2 of 6"))
walk(99,200,3,270);settle(8);tap("right")
see("Wrong buyer")
tap("a");tap("up");tap("a");see("CONFIRM");tap("b")
assert(not files["club.txt"]:find("receipt"))
tap("a");tick(nil,400);tap("a");see("RECEIPT")
tap("a");tap("b");press("buy")
assert(not files["phone.txt"]:find(" buy|",1,true))
local balance=files["club.txt"]
settle(5);assert(balance==files["club.txt"])
walk(898,200,10,0);settle(8);tap("right");tap("a");tap("up");tap("a");tick(nil,400);tap("a");see("RECEIPT")
land(4);press("legal")
local saved=files; launch(4243)(saved);settle(8)
assert(files["phone.txt"]:find("$316",1,true),files["phone.txt"])
press("paid")
assert(files["phone.txt"]:find("1 of 6") and files["phone.txt"]:find("SOLD  $391",1,true))
assert(claims==0 and cash==1000)   -- the legacy paid-lead replay keeps Club credit
files["landings.txt"]="4243\n"
mission=true; land(1); mission=false; settle()
assert(not files["phone.txt"]:find(" legal|",1,true))
land(2); settle(460)
assert(not files["phone.txt"]:find(" legal|",1,true))
for n=3,7 do land(n);press("dealer") end
walk(880,200,10,0);settle();land(8);assert(files["phone.txt"]:find("Cooler full"))
assert(files["phone.txt"]:find("6 of 6") and not files["phone.txt"]:find(" dealer|",1,true))
print("Trip passed")
