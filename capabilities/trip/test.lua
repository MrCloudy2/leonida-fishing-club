-- Packaged phone, ledger, XInput counter and marker replay with synthetic locations.
local dir=...
local pristine={}
for _,name in ipairs({"main.lua","supplier.lua","shopview.lua","dot.lua","quest.lua","shop.lua","ledger.lua",
    "counter.lua","registry.lua","sites.lua","desk.lua","markers.lua","sitehooks.lua","species.txt","guide.txt","locations.txt",
    "club.txt","shop-anchor.txt","career.lua","fishinfo.lua"}) do
    local f=assert(io.open(dir.."/"..name)); pristine[name]=f:read("a"); f:close()
end
-- The private spawn map is present only in the owner preview package.
do local f=io.open(dir.."/habitat.txt"); if f then pristine["habitat.txt"]=f:read("a"); f:close() end end
local files,now,pad,frame,callbacks,texts,logs,writes,adds,removes,styles,natives
local pos   -- {x,y,z,h (degrees), water}
local mission,spawns=false,0
local waypoint   -- the player's map waypoint {x,y}
local drawn={}   -- overlay texts drawn this frame
local cash,lures,claims=1000,0,0
pages={}
local function launch(session)
    files={}
    for k,v in pairs(pristine) do files[k]=v end
    -- UI01: the checks below were written for the Classic look; the Leonida block switches theme.
    files["theme.txt"]=files["theme.txt"] or "Classic\n"
    files["locations.txt"]=pristine["locations.txt"]
    return function(keep)
        if keep then for k,v in pairs(keep) do files[k]=v end end
        now,pad,callbacks,logs,writes,adds,removes,styles,natives=0,{},{},{},0,{},0,{},{}
        vh={
            session=function() return session end,ticks=function() return now end,
            log=function(...) local l=table.concat({...}," "); assert(not l:match("^Counter stopped"),l); logs[#logs+1]=l end,
            flow_state=function() return {running=true,busy=false,ticking=not mission} end,notify=function(t) logs[#logs+1]=t end,on_frame=function(fn) frame=fn end,on=function(n,fn) callbacks[n]=fn end,
            page=function(title)
                local p={title=title,actions={},infos={}}
                p.clear=function() p.actions,p.infos={},{} end
                p.info=function(_,t) p.infos[#p.infos+1]=t end
                p.action=function(_,label,fn) p.actions[#p.actions+1]={label=label,fn=fn} end
                p.toggle=function(_,label,v,fn) p.actions[#p.actions+1]={label=label,fn=function() fn(not v) end,toggle=true} end
                p.link=function(_,label,other) p.actions[#p.actions+1]={label=label,link=other} end
                pages[title]=p
                return p
            end,
            read_file=function(n) return files[n] end,perf=function() return 1.25,4 end,
            write_file=function(n,v) if n=="club.txt" then writes=writes+1 end files[n]=v end,
            mouse=function() return {x=0,y=0} end,pad=function() return pad end,
            key_down=function() return false end,key_pressed=function() return false end,block_input=function() end,
            text_width=function(t,size) return #t*size*0.3 end,
            screen=function() return 1920,1080 end,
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
            draw={rect=function() end,line=function() end,outline=function() end,
                poly=function(p) assert(#p>=6 and #p%2==0 and #p<=128,"poly points") end,
                text=function(t) texts[#texts+1]=t; drawn[#drawn+1]=t end},
            native=function(n,a,b,c,d)
                -- The player's waypoint (navigation): set, read and cleared by the phone's Track buttons.
                if n=="TASK::_0x43D5F41AED047FF0" then assert(math.type(a)=="float" and d==0); waypoint={x=a,y=b}; return end
                if n=="HUD::IS_WAYPOINT_ACTIVE" then return waypoint~=nil end
                if n=="MAP::_GET_WAYPOINT_COORDS" then return waypoint and {x=waypoint.x,y=waypoint.y,z=0} end
                if n=="HUD::SET_WAYPOINT_OFF" then waypoint=nil; return end
                if n=="PATHFIND::GET_GPS_BLIP_ROUTE_FOUND" then return waypoint~=nil end
                if n=="PATHFIND::GET_GPS_BLIP_ROUTE_LENGTH" then return waypoint and 1200 or 0 end
                if n=="MAP::BLIP_ADD_FOR_RADIUS" then assert(PREVIEW or c==25);return 1234 end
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
                local clock={YEAR=2026,MONTH=5,DAY_OF_MONTH=10,HOURS=12,MINUTES=0,DAY_OF_WEEK=2}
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

local PARROT,MACK,PORGY,GRUNT="55583DCC6F7F4F4D","C70D3751ADB2F360","4B600D7CC43F914B","20A01E0A3DFB74DF"
local HOG,YELLOW,SNAPPER="F9E6D0D00315F95F","16F688DD327AB1AF","150551C453EA7AF1"
-- Owner preview (capabilities/trip/preview.sh): the private atlas, places and spawn map, rendered
-- to .build/trip-preview only. TRIP_PREVIEW="home x,y,z;shop x,y,z;dealer x,y,z".
local PREVIEW
if os.getenv("TRIP_PREVIEW") then
    PREVIEW={}
    local i=0
    for x,y,z in os.getenv("TRIP_PREVIEW"):gmatch("([%d.-]+),([%d.-]+),([%d.-]+)") do
        i=i+1
        PREVIEW[({"home","shop","dealer"})[i]]={x=tonumber(x),y=tonumber(y),z=tonumber(z)}
    end
    assert(PREVIEW.dealer,"TRIP_PREVIEW needs three places")
end
pos=PREVIEW and {x=PREVIEW.home.x,y=PREVIEW.home.y,z=PREVIEW.home.z,h=270} or {x=60,y=200,z=3,h=270}
launch(4242)({["trip.on"]="practice"})
settle(12)
local function press(id)
    local phone=files["phone.txt"]
    local cmd=assert(phone:match("!%+?([^\n|+]+ "..id..")|"),phone.." missing "..id)
    files["action.txt"]=cmd
    settle(3)
end
local function has(id) return files["phone.txt"]:match("!%+?([^\n|+]+ "..id..")|")~=nil end
local landed=0
local function land(key,lb)
    landed=landed+1
    files["landings.txt"]=(files["landings.txt"] or (vh.session().."\n"))..landed.." "..key.." "..(lb or 1.5).." "..landed.."\n"
    settle(3)
end
local function tab(name)
    local t="\n"..files["phone.txt"]
    return t:match("\n@"..name.."\n(.-)\n@") or t:match("\n@"..name.."\n(.*)$")
end
local function sell(x,y,z) walk(x,y,z,270);settle();tap("right");tap("a");tap("up");tap("a");tick(nil,400) end
local function confirm() tap("a");see("RECEIPT");tap("a");tap("b");settle() end
local T=vh.club_trip
local function st() return T.state() end
-- Phone snapshots for the render test (phone/host_test.rs reads .build/trip-phone/*.txt).
local function snap(name)
    local dir=os.getenv("TRIP_PHONE_OUT")
    if not dir then return end
    local f=assert(io.open(dir.."/"..name..".txt","w")); f:write(files["phone.txt"]); f:close()
end
snap("start")
if PREVIEW then
    local P=PREVIEW
    local function snapLog(name)
        local dir=os.getenv("TRIP_PHONE_OUT")
        local f=assert(io.open(dir.."/"..name..".txt","w")); f:write(files["logbook.txt"]); f:close()
    end
    local function catchAll(r,skip)
        for i,f in ipairs(r.fish) do
            for n=1,f.count do
                if not (skip and i==1 and n==1) then land(f.key,1.2+n*0.35);press("legal") end
            end
        end
    end
    T.gridStep(1e9)
    settle(3)
    snap("p1-start")
    press("take_legal")
    local L=T.career.recipes[st().orders.legal.recipe]
    land(L.fish[1].key,1.6);press("legal")
    snap("p2-order")
    catchAll(L,true)
    sell(P.shop.x+1,P.shop.y,P.shop.z);confirm()
    for _=1,1600 do tick(nil,200) end
    walk(P.home.x,P.home.y,P.home.z,0)
    press("take_legal")
    catchAll(T.career.recipes[st().orders.legal.recipe])
    sell(P.shop.x+1,P.shop.y,P.shop.z);confirm()
    walk(P.home.x,P.home.y,P.home.z,0)
    assert(T.career:marketOpen(st()))
    press("take_dealer")
    local D=T.career.recipes[st().orders.dealer.recipe]
    land(D.fish[1].key,2.1);press("dealer")
    land(PARROT,1.9);press("legal")
    land(MACK,3.4)
    snap("p3-market")
    press("release")
    snapLog("log-p3")
    print("Trip preview snapshots written")
    os.exit(0)
end

-- The player phone: five tabs, no debug actions, nothing spawns on its own.
local tabs={}
for name in files["phone.txt"]:gmatch("\n?@(%w+)") do tabs[#tabs+1]=name end
assert(table.concat(tabs,",")=="Overview,Orders,Cooler,Licence,Catalogue",table.concat(tabs,","))
for _,bad in ipairs({" fast|"," fastpick|"," lure|"," recover|"," scan|"," look|","Sonar","Squalo","Spawn","Borrow","sonar"}) do
    assert(not files["phone.txt"]:find(bad,1,true),"debug action on the phone: "..bad)
end
assert(spawns==0,"no automatic test spawn")
walk(60,211,1,0);settle(20);assert(spawns==0,"no automatic loaner near the dock")
-- Fishing Debug is a separate ViceMenu page and opt-in, linked from the Club page (ViceHook 0.18+ lists
-- only a mod's first page).
local dbg=assert(pages["Fishing Debug"])
local linked=false
for _,x in ipairs(pages["Leonida Fishing Club"].actions) do if x.link==dbg then linked=true end end
assert(linked,"Fishing Debug linked from the Club page")
assert(#dbg.actions==1 and dbg.actions[1].toggle)
dbg.actions[1].fn();assert(#dbg.actions>4 and logged("Fishing Debug enabled"))
for _,a in ipairs(dbg.actions) do if a.label:match("^Spawn Dinghy") then a.fn() end end
assert(spawns==1 and logged("Trip fast boat Dinghy 1002"))
dbg.actions[1].fn();assert(#dbg.actions==1)

-- Bite panel (lure out, phase 8) and reel panel (fight, phase 9), drawn in the upper right.
do
    local function fight(phase,tension,line)
        files["fight.txt"]=("%s %d %d 0 %.3f 0.2 0 %.1f 0.5 -1.000 0 0 0 0 90199B638F00EACB\n"):format(vh.session(),now,phase,tension,line)
    end
    local function drawnText() return table.concat(drawn," | ") end
    local parrot="55583DCC6F7F4F4D"
    fight(8,0,0)
    files["spawns.txt"]=("%s %d %s %f %f\n"):format(vh.session(),now,parrot,pos.x+5,pos.y+5):rep(2)
    for _=1,15 do drawn={}; fight(8,0,0); tick(nil,100) end
    local t=drawnText()
    assert(t:find("BITING HERE",1,true) and t:find("AROUND YOUR LURE",1,true),t)
    assert(t:find("Stoplight Parrotfish",1,true) and t:find("SMALL  ·  SALT",1,true),t)
    assert(t:find("$",1,true),"club price tag: "..t)
    assert(logged("Trip: lure Small saltwater (rod)"),"lure read from the rod")
    assert(not t:find("SWITCH LURE",1,true),"other lures are not listed")
    for k=1,10 do drawn={}; fight(9,0.1*k,20-k); tick(nil,60) end
    t=drawnText()
    assert(t:find("LINE TENSION",1,true) and t:find("FISH STAMINA",1,true) and t:find("LINE OUT",1,true),t)
    assert(t:find("EASE OFF",1,true) or t:find("REEL IN",1,true),t)
    assert(not logged("Trip fight readout stopped"),"overlay error")
    files["fight.txt"]=nil;files["spawns.txt"]=nil;tick(nil,1200)
end

-- UI01: the phone's Theme button switches the panels to Leonida and back, saved in theme.txt.
do
    assert(has("theme"),"Theme card on the phone")
    press("theme")
    assert(files["theme.txt"]=="Leonida\n","Leonida saved")
    local function lure() files["fight.txt"]=("%s %d 8 0 0.000 0.2 0 0.0 0.5 -1.000 0 0 0 0 90199B638F00EACB\n"):format(vh.session(),now) end
    files["spawns.txt"]=("%s %d %s %f %f\n"):format(vh.session(),now,"55583DCC6F7F4F4D",pos.x+5,pos.y+5):rep(2)
    for _=1,15 do drawn={}; lure(); tick(nil,100) end
    local t=table.concat(drawn," | ")
    assert(t:find("BITING HERE",1,true) and t:find("SMALL LURE",1,true) and t:find("Store for the Clubhouse",1,true),t)
    assert(t:find("Stoplight Parrotfish",1,true) and t:find("$",1,true),t)
    files["fight.txt"]=nil;files["spawns.txt"]=nil;tick(nil,1200)
    press("theme")
    assert(files["theme.txt"]=="Classic\n","Classic saved")
end

-- A Track press also sets the game waypoint (GPS route); Hide clears it only while it is ours.
press("go_shop")
assert(logged("Trip: nav set sent") and waypoint and logged("Trip track shop"))
settle(10)
assert(logged("Trip: nav check active=true error=0.0 route=true length=1200"))
press("hide");assert(waypoint==nil and logged("Trip: nav cleared true"))
press("go_shop");waypoint={x=1,y=2}   -- the player moves the waypoint: Hide leaves theirs alone
press("hide");assert(waypoint and waypoint.x==1);waypoint=nil

-- Starter prices: legal list = guide x6 for tier 1. The dealer pays 125 % for endangered fish and
-- for legal fish its job takes, and a fence rate (80 % of list) for an ordinary poached fish.
-- +$2 per whole pound.
assert(T.price(PARROT,24,true)==74 and T.price(PARROT,24,false)==59,T.price(PARROT,24,false))
assert(T.price(PARROT,24,true,"market")==92)
assert(T.price(PARROT,33,true)==72+4+18)                      -- challenge weight premium kept
assert(T.price(HOG,0,true)==32*8*3//2 and T.price(YELLOW,0,false)==18*8*125//100*130//100)
-- Card format: every panel is a card; the catalogue shows tier colours and the lure.
assert(tab("Catalogue"):find("\n*t1|"..PARROT.."|Stoplight Parrotfish|Common\n:Small saltwater|Club $72",1,true),tab("Catalogue"))
for line in files["phone.txt"]:gmatch("[^\n]+") do
    if line:sub(1,1)=="*" then assert(select(2,line:gsub("|",""))==3,"card header: "..line) end
    assert(not line:find("  /  ",1,true),"old slash layout: "..line)
end
assert(files["phone.txt"]:find("\n%head $1,000\n",1,true))

-- The black market is locked until two club orders are done: no dealer offer, no poaching.
-- A licensed catch gets the Store prompt (0); an endangered one gets no prompt at all (1).
local o=tab("Orders")
assert(o:find(":Club order|New",1,true) and o:find("*lock|market|Black market|Locked",1,true),o)
local ctx=T.ctx({level=1},st())
assert(not T.career:offer(st(),"dealer",ctx))
land(PARROT,1.5);assert(files["trip-offer.txt"]:match(" 0 0\n$"),files["trip-offer.txt"])
assert(not has("dealer") and has("legal"));press("release")
land(YELLOW,1.5);assert(files["trip-offer.txt"]:match(" 1 0\n$") and logged("Endangered: black market locked"))
assert(not has("dealer") and not has("legal") and tab("Overview"):find("*warn|catch|",1,true));press("release")
-- Cooler Throw out: one discard revision frees the slot and moves no money.
land(PARROT,1.2);press("legal")
local before_=T.lastState
local tossed=before_.cooler[#before_.cooler]
local n0,p0=#before_.cooler,before_.pending
assert(tab("Cooler"):find("Throw out this fish",1,true),tab("Cooler"))
press("toss_"..tossed.id)
local after_=T.lastState
assert(#after_.cooler==n0-1 and after_.pending==p0,#after_.cooler)
for _,e in ipairs(after_.cooler) do assert(e.id~=tossed.id) end
assert(logged("Trip discard  "..tossed.id),table.concat(logs,"\n"))
assert(not has("toss_"..tossed.id))
local legalOffer=T.career:offer(st(),"legal",ctx)
assert(legalOffer.stage==1)
assert(tab("Orders"):find("Skip for another (free once)",1,true),tab("Orders"))
press("skip_legal")
-- The free skip is used: the next one would refuse the order and wait.
assert(tab("Orders"):find("Refuse  ·  next offer in 5:00",1,true),tab("Orders"))
local second=T.career:offer(st(),"legal",ctx)
assert(second.id~=legalOffer.id,"skip gives another recipe at once")
press("take_legal")
local s1=st()
assert(s1.orders.legal.recipe==second.id)
assert(tab("Overview"):find(":Catch ",1,true),tab("Overview"))
local L=T.career.recipes[second.id]
-- Catch the club order, all as native Store presses, and sell it at the Clubhouse.
for _,f in ipairs(L.fish) do for _=1,f.count do land(f.key,1.5);press("legal") end end
snap("landing")
assert(#vh.club_trip.lines()>0)
local legalBonus=s1.orders.legal.bonus
assert(legalBonus==40*T.career:total(L)*(100+25*(#L.fish-1))//100)
local before=cash
sell(99,200,3);see("count toward");see("bonus +$"..legalBonus);see("into your wallet")
confirm()
local legalCash=0
for _,f in ipairs(L.fish) do legalCash=legalCash+f.count*T.price(f.key,24,true) end
assert(cash==before+legalCash+legalBonus,cash-before)
local s2=st()
assert(not s2.orders.legal.recipe and s2.orders.legal["until"]>s2.clock and #s2.done==1)
assert(tab("Orders"):find("Next order in",1,true) and tab("Orders"):find("Finish 1 more club order to unlock",1,true))
-- Active play time runs the cooldown down; the second club order opens the black market.
local left=s2.orders.legal["until"]-s2.clock
for _=1,(left//200)+40 do tick(nil,200) end
assert(tab("Orders"):find(":Club order|New",1,true),tab("Orders"))
local third=T.career:offer(st(),"legal",T.ctx({level=1},st()))
assert(third.id~=second.id)
press("take_legal")
local L2=T.career.recipes[third.id]
for _,f in ipairs(L2.fish) do for _=1,f.count do land(f.key,1.5);press("legal") end end
sell(99,200,3);confirm()
assert(#st().done==2 and T.career:marketOpen(st()))
assert(tab("Orders"):find(":Black market order|New",1,true),tab("Orders"))
local dealerOffer=T.career:offer(st(),"dealer",T.ctx({level=1},st()))
assert(dealerOffer.stage==1)
press("take_dealer")
assert(st().orders.dealer.recipe==dealerOffer.id)
local D=T.career.recipes[dealerOffer.id]
land(D.fish[1].key,1.5)
press("dealer")
snap("orders")
-- The dealer order took one fish of its first species: a partial delivery.
before=cash
sell(898,200,10);see("1 fish count toward "..D.name);confirm()
assert(cash==before+T.price(D.fish[1].key,24,false))
assert(st().orders.dealer.progress[1]==1 and #st().deliver==1)
-- Restart: partial progress, cooldown, receipts and the paid bonus survive. Nothing repeats.
local saved=files;launch(4243)(saved);settle(8)
T=vh.club_trip
local s3=st()
assert(s3.orders.dealer.progress[1]==1 and s3.orders.legal["until"]>0 and #s3.done==2,files["club.txt"])
assert(cash==before+T.price(D.fish[1].key,24,false) and claims==3,claims)
-- The catch journal keeps time and place for the cooler and the log, never positions.
assert(files["trip-journal.txt"]:match("^4242 1 "..PARROT.." 24 Tue 06:05 Isla pier\n"),files["trip-journal.txt"])
assert(not files["trip-journal.txt"]:find("%d+%.%d"))
assert(files["logbook.txt"]:find("@Species\n%head ",1,true) and files["logbook.txt"]:find("\n@Recent\n",1,true))
landed,files["landings.txt"]=0,nil

-- Protected and endangered fish: permits and tags gate legal keeps; anything else is poached
-- (Poach prompt, lock 4) once the black market is open. A Hogfish without a Coastal permit and a
-- tag is poached for the dealer.
land(HOG,2)
assert(logged("Trip offer 1 "..HOG.." 32 lock 4 mode poach"),table.concat(logs,"\n"))
assert(files["trip-offer.txt"]:match(" 4 0\n$") and not has("legal") and has("dealer"))
assert(tab("Overview"):find("*market|catch|",1,true) and tab("Overview"):find("Poach",1,true))
press("release")
for _,k in ipairs({PORGY,GRUNT,MACK}) do land(k,1);press("release") end
-- Regular was first reached before the restart (the released Yellowtail counts as a species).
assert(T.rank()==2)
land(YELLOW,2);assert(files["trip-offer.txt"]:match(" 4 0\n$") and logged("Endangered: Poach for the black market"))
assert(tab("Overview"):find("*danger|catch|",1,true))
press("dealer")
land(HOG,2);assert(files["trip-offer.txt"]:match(" 4 0\n$"))
-- Save sales for a Hogfish tag: the dealer sale pays it, the rest goes to the wallet.
assert(tab("Licence"):find("*pass2|permit2|Coastal permit|$4,000",1,true),tab("Licence"))
press("buy_tag:"..HOG)
assert(st().reserve[1].item=="tag:"..HOG and tab("Licence"):find("Hogfish tag",1,true))
press("dealer")
local tagCost=T.career:tagCost(HOG)
before=cash
sell(898,200,10);see("Pays saved Hogfish tag");confirm()
local sold=T.price(YELLOW,32,false)+T.price(HOG,32,false)
assert(st().tags[HOG]==1 and cash==before+sold-tagCost,cash-before)
-- With the tag and a Coastal permit, a Hogfish can be kept legally and spends the tag once.
press("buy_permit2")
assert(st().reserve[1].item=="permit2")
-- Poached Hogfish (fence rate) fill the saving trips; the dealer's Yellowtail job stays partial.
for _=1,6 do land(HOG,2);press("dealer") end
assert(tab("Overview"):find("Cooler full",1,true))
land(PORGY,1);assert(files["trip-offer.txt"]:match(" 1 0\n$") and logged("Cooler full"));press("release")
-- The first trip is saved toward the $4,000 permit, not paid out: nothing owed, nothing lost.
before=cash
local six=6*T.price(HOG,32,false)
sell(898,200,10);see("saved for Coastal permit");confirm()
assert(cash==before and files["club.txt"]:match("^v1 %d+ %d+ %d+ "..six.." "),files["club.txt"]:sub(1,60))
assert(tab("Licence"):find("of $4,000",1,true) and tab("Overview"):find(":Saving for Coastal permit|",1,true))
-- Later trips complete it; the remainder pays out at once. The pass is permanent.
local trips=1
repeat
    for _=1,6 do land(HOG,2);press("dealer") end
    sell(898,200,10);confirm()
    trips=trips+1
until files["club.txt"]:find("\nmember 2 ",1,true) or trips>4
assert(cash==before+trips*six-4000 and files["club.txt"]:find("\nmember 2 ",1,true),cash-before)
assert(tab("Licence"):find("*pass2|permit2|Coastal permit|OWNED",1,true) and tab("Licence"):find("*pass3|permit3|Offshore permit|$10,000",1,true))
assert(tab("Licence"):find("Lasts|Permanent",1,true) and tab("Licence"):find(":Yours for good",1,true))
-- A protected Hogfish now keeps legally and spends exactly one tag; without one it is poached.
land(HOG,2);assert(files["trip-offer.txt"]:match(" 0 0\n$"));press("legal")
assert((st().tags[HOG] or 0)==0 and files["club.txt"]:find("\nkept "..HOG.." 32 1",1,true))
land(HOG,2);assert(files["trip-offer.txt"]:match(" 4 0\n$") and logged("Needs a Hogfish tag"));press("release")

-- Wallet cap: pay up to $20,000, keep the rest unpaid and safe, pay it later.
cash=19900
before=claims
local legalHog=T.price(HOG,32,true,"club")
sell(99,200,3);confirm()
assert(cash==20000 and claims==before+1 and files["club.txt"]:match("^v1 %d+ %d+ %d+ "..(legalHog-100).." "),files["club.txt"]:sub(1,80))
assert(files["phone.txt"]:find("Wallet full at $20,000",1,true))
cash=5000;settle(12)
press("payout");settle(5)
assert(cash==5000+legalHog-100 and files["club.txt"]:match("^v1 %d+ %d+ %d+ 0 "))
-- Abandon needs the phone's second press and clears only that order's partial progress.
assert((st().orders.dealer.progress[1] or 0)>=1)   -- Yellowtail sold since then also count
press("drop_dealer")
assert(not st().orders.dealer.recipe and #st().deliver==0 and st().orders.dealer.prev==D.id)
-- Abandoning refuses the job: the dealer track waits before the next offer.
assert(tab("Orders"):find(":Next order in 3:00",1,true) and tab("Orders"):find("Order refused",1,true),tab("Orders"))
assert(st().orders.dealer.free==2)
-- Restart keeps tags, permit, receipts and the done orders; no payment repeats.
local paid=claims
saved=files;launch(4244)(saved);settle(8);T=vh.club_trip
assert(claims==paid and files["club.txt"]:find("\nmember 2 ",1,true) and #st().done==2 and st().rank==2)
assert(files["phone.txt"]:find("Coastal permit",1,true))
snap("late")
-- Dealer acceptance: poached fish in the cooler fill a job before any licensed one is taken.
do
    local job={{key=HOG,left=2}}
    local missing=T.career.missing
    T.career.missing=function() return job end
    local site=T.accept
    T.buyer("port_gellhorn")
    local fish={{id="a",key=HOG,legal=false},{id="b",key=HOG,legal=false},{id="c",key=HOG,legal=true},{id="d",key=HOG,legal=true}}
    local seen={}
    for i,e in ipairs(fish) do assert(T.accept(e,seen,fish)==(i<=2),e.id) end
    fish={fish[1],fish[3],fish[4]}; seen={}
    assert(T.accept(fish[1],seen,fish) and T.accept(fish[2],seen,fish) and not T.accept(fish[3],seen,fish))
    T.career.missing=missing
end
-- The Catch Log reads the permits held, not the starter level.
do
    local recs={[HOG]={count=1,biggest=32,latest=32}}
    assert(T.logbook(recs,1):find("Needs ",1,true))
    assert(not T.logbook(recs,3):find("Needs ",1,true))
end
-- UI01: a missing theme file is a first run; anything but "Leonida" is Classic and left alone.
do
    local kept=files["theme.txt"]
    local function load(text) files["theme.txt"]=text; T.loadTheme(); return T.themeName,files["theme.txt"] end
    local n,f=load(nil); assert(n=="Leonida" and f=="Leonida\n",n)
    for _,v in ipairs({"Classic\n","leonida\n","Leonidas\n","nonsense",""}) do n,f=load(v); assert(n=="Classic" and f==v,v) end
    assert(load("Leonida\n")=="Leonida")
    load(kept)
end
-- The ViceMenu switch works every time, and the phone's card follows it.
for _,want in ipairs({"Leonida","Classic","Leonida"}) do
    local entry
    for _,a in ipairs(pages["Leonida Fishing Club"].actions) do if a.label:match("^Theme: ") then entry=a end end
    assert(entry,"Theme entry on the Club page"); entry.fn(); settle(3)
    assert(files["theme.txt"]==want.."\n",want)
    assert(files["phone.txt"]:find("*gold|theme|Theme|"..want,1,true),"phone follows "..want)
end
-- A lost fight drops straight back to phase 8: its card stays in place of the bite panel. A new
-- cast (the line left the water) clears it.
do
    local function fight(phase,frames)
        for _=1,frames do
            drawn={}
            files["fight.txt"]=("%s %d %d 0 0.300 0.2 0 10.0 0.5 -1.000 0 0 0 0 90199B638F00EACB\n"):format(vh.session(),now,phase)
            tick(nil,100)
        end
        return table.concat(drawn," | ")
    end
    fight(9,5)
    local t=fight(8,10)
    assert(t:find("FISH GOT AWAY",1,true) and not t:find("BITING HERE",1,true),t)
    fight(5,3)
    t=fight(8,10)
    assert(t:find("BITING HERE",1,true) and not t:find("FISH GOT AWAY",1,true),t)
    -- The Leonida panel: ORDER on a wanted "can also catch" species, all four fish of a long
    -- order, and the tag key.
    local spawnable,wanted,summary=T.spawnable,T.wanted,T.orderSummary
    T.spawnable=function() return {[MACK]=2,[PORGY]=1} end
    T.wanted=function() return true end
    T.orderSummary=function()
        local fish={}
        for _,name in ipairs({"Fish one","Fish two","Fish three","Fish four"}) do fish[#fish+1]={name=name,have=0,need=1} end
        return {{name="Chef's Table",bonus=1,market=true,fish=fish}}
    end
    fight(5,20); t=fight(8,20)
    assert(t:find("THIS LURE CAN ALSO CATCH",1,true) and t:find("ORDER",1,true),t)
    assert(t:find("Fish four",1,true) and t:find("POACH Dealer 9",1,true),t)
    T.spawnable,T.wanted,T.orderSummary=spawnable,wanted,summary
    files["fight.txt"]=nil; tick(nil,1200)
end
-- Dealer 9 in Leonida: its own name on the approach card, and a read-only Jobs tab.
do
    walk(900,200,10,270); settle(10)
    see("DEALER 9"); absent("CLUBHOUSE")
    tap("right"); settle(2)
    see("SELL FISH"); see("JOBS"); absent("LICENCES")
    tap("right"); settle(2)
    see("YOUR JOB"); see("JOB STAGES"); see("Accept and skip jobs on your phone.")
    see("Hog Box"); see("BIDS 160%")
    local before=cash
    tap("a"); settle(2); assert(cash==before); see("JOB STAGES")
    tap("right"); settle(2); absent("JOB STAGES")
    tap("b"); settle()
    files["theme.txt"]="Classic\n"; T.loadTheme(); settle(10)
    tap("right"); settle(2); see("LICENCES"); absent("JOBS")
    tap("b"); settle()
end
-- ViceHook 0.27's vh.perf: the Club's own frame time, logged once a minute.
assert(not logged("Club perf"))
for _=1,250 do tick(nil,250) end
assert(logged("Club perf 1.25 4.00"))
print("LOOP2 career trip passed: phone, debug page, orders, partial delivery, skip, cooldown, tags, permits, wallet cap, restart, perf log")
