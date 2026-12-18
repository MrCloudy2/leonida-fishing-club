-- Packaged phone, ledger, XInput counter and marker replay with synthetic locations.
local dir=...
local pristine={}
for _,name in ipairs({"main.lua","supplier.lua","shopview.lua","dot.lua","quest.lua","shop.lua","ledger.lua",
    "counter.lua","registry.lua","sites.lua","desk.lua","markers.lua","sitehooks.lua","species.txt","guide.txt","locations.txt",
    "club.txt","shop-anchor.txt","career.lua"}) do
    local f=assert(io.open(dir.."/"..name)); pristine[name]=f:read("a"); f:close()
end
local files,now,pad,frame,callbacks,texts,logs,writes,adds,removes,styles,natives
local pos   -- {x,y,z,h (degrees), water}
local mission,spawns=false,0
local cash,lures,claims=1000,0,0
pages={}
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
            page=function(title)
                local p={title=title,actions={},infos={}}
                p.clear=function() p.actions,p.infos={},{} end
                p.info=function(_,t) p.infos[#p.infos+1]=t end
                p.action=function(_,label,fn) p.actions[#p.actions+1]={label=label,fn=fn} end
                p.toggle=function(_,label,v,fn) p.actions[#p.actions+1]={label=label,fn=function() fn(not v) end,toggle=true} end
                pages[title]=p
                return p
            end,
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

local PARROT,MACK,PORGY,GRUNT="55583DCC6F7F4F4D","C70D3751ADB2F360","4B600D7CC43F914B","20A01E0A3DFB74DF"
local HOG,YELLOW,SNAPPER="F9E6D0D00315F95F","16F688DD327AB1AF","150551C453EA7AF1"
pos={x=60,y=200,z=3,h=270}
launch(4242)({["trip.on"]="practice"})
settle(12)
local function press(id)
    local phone=files["phone.txt"]
    local cmd=assert(phone:match("!([^\n|]+ "..id..")|"),phone.." missing "..id)
    files["action.txt"]=cmd
    settle(3)
end
local function has(id) return files["phone.txt"]:match("!([^\n|]+ "..id..")|")~=nil end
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

-- The player phone: five tabs, no debug actions, nothing spawns on its own.
local tabs={}
for name in files["phone.txt"]:gmatch("\n?@(%w+)") do tabs[#tabs+1]=name end
assert(table.concat(tabs,",")=="Overview,Orders,Cooler,Licence,Catalogue",table.concat(tabs,","))
for _,bad in ipairs({" fast|"," fastpick|"," lure|"," recover|"," scan|"," look|","Sonar","Squalo","Spawn","Borrow","sonar"}) do
    assert(not files["phone.txt"]:find(bad,1,true),"debug action on the phone: "..bad)
end
assert(spawns==0,"no automatic test spawn")
walk(60,211,1,0);settle(20);assert(spawns==0,"no automatic loaner near the dock")
-- Fishing Debug is a separate ViceMenu page and opt-in.
local dbg=assert(pages["Fishing Debug"])
assert(#dbg.actions==1 and dbg.actions[1].toggle)
dbg.actions[1].fn();assert(#dbg.actions>4 and logged("Fishing Debug enabled"))
for _,a in ipairs(dbg.actions) do if a.label:match("^Spawn Dinghy") then a.fn() end end
assert(spawns==1 and logged("Trip fast boat Dinghy 1002"))
dbg.actions[1].fn();assert(#dbg.actions==1)

-- Starter prices: legal list = guide x6 for tier 1, dealer 125 %. +$2 per whole pound.
assert(T.price(PARROT,24,true)==74 and T.price(PARROT,24,false)==92,T.price(PARROT,24,false))
assert(T.price(PARROT,33,true)==72+4+18)                      -- challenge weight premium kept
assert(T.price(HOG,0,true)==32*8*3//2 and T.price(YELLOW,0,false)==18*8*125//100*130//100)
assert(tab("Catalogue"):find("Small saltwater  /  Free to keep",1,true))

-- Both order tracks offer a reachable starter recipe; accept both.
local o=tab("Orders")
assert(o:find("# LEGAL OFFER",1,true) and o:find("# DEALER OFFER",1,true),o)
local ctx=T.ctx({level=1},st())
local legalOffer,dealerOffer=T.career:offer(st(),"legal",ctx),T.career:offer(st(),"dealer",ctx)
assert(legalOffer.stage==1 and dealerOffer.stage==1)
press("skip_legal")
local second=T.career:offer(st(),"legal",ctx)
assert(second.id~=legalOffer.id,"skip gives another recipe at once")
press("take_legal");press("take_dealer")
local s1=st()
assert(s1.orders.legal.recipe==second.id and s1.orders.dealer.recipe==dealerOffer.id)
assert(tab("Overview"):find("Need ",1,true),tab("Overview"))
local L=T.career.recipes[second.id]
local D=T.career.recipes[dealerOffer.id]
-- Catch the legal order and one fish of the dealer order, all as native Store presses.
for _,f in ipairs(L.fish) do for _=1,f.count do land(f.key,1.5);press("legal") end end
land(D.fish[1].key,1.5)
snap("landing")
press("dealer")
snap("orders")
assert(#vh.club_trip.lines()>0)
local legalBonus=s1.orders.legal.bonus
assert(legalBonus==40*T.career:total(L)*(100+25*(#L.fish-1))//100)
-- Clubhouse: the confirm screen shows the order and the bonus before the sale.
local before=cash
sell(99,200,3);see("count toward");see("bonus +$"..legalBonus);see("into your wallet")
confirm()
local legalCash=0
for _,f in ipairs(L.fish) do legalCash=legalCash+f.count*T.price(f.key,24,true) end
assert(cash==before+legalCash+legalBonus,cash-before)
local s2=st()
assert(not s2.orders.legal.recipe and s2.orders.legal["until"]>s2.clock and #s2.done==1)
assert(tab("Orders"):find("Next order in",1,true))
-- The dealer order took one fish of its first species: a partial delivery.
before=cash
sell(898,200,10);see("1 fish count toward "..D.name);confirm()
assert(cash==before+T.price(D.fish[1].key,24,false))
assert(st().orders.dealer.progress[1]==1 and #st().deliver==1)
-- Restart: partial progress, cooldown, receipts and the paid bonus survive. Nothing repeats.
local saved=files;launch(4243)(saved);settle(8)
T=vh.club_trip
local s3=st()
assert(s3.orders.dealer.progress[1]==1 and s3.orders.legal["until"]>0 and #s3.done==1,files["club.txt"])
assert(cash==before+T.price(D.fish[1].key,24,false) and claims==2,claims)
-- Active play time runs the early cooldown down; the next legal offer is a fresh recipe.
landed,files["landings.txt"]=0,nil
local left=s3.orders.legal["until"]-s3.clock
for _=1,(left//200)+40 do tick(nil,200) end
assert(tab("Orders"):find("# LEGAL OFFER",1,true),tab("Orders"))
assert(T.career:offer(st(),"legal",T.ctx({level=1},st())).id~=second.id)

-- Protected and prohibited fish: rank gates the dealer, permits and tags gate legal keeps.
land(HOG,2);assert(logged("Trip offer 1 "..HOG.." 32 lock 1"),table.concat(logs,"\n"))
assert(files["trip-offer.txt"]:match(" 1\n$") and not has("legal") and not has("dealer"))
press("release")
for _,k in ipairs({PORGY,GRUNT,MACK}) do land(k,1);press("release") end
assert(T.rank()==2 and logged("Career rank Regular first reached"))
land(YELLOW,2);assert(files["trip-offer.txt"]:match(" 2\n$") and logged("No legal tag exists: X Off-book"))
press("dealer")
land(HOG,2);assert(files["trip-offer.txt"]:match(" 2\n$"))
-- Save sales for a Hogfish tag: the dealer sale pays it, the rest goes to the wallet.
assert(tab("Licence"):find("Coastal permit $2,500",1,true))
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
claims=claims
for _=1,6 do land(YELLOW,2);press("dealer") end
assert(tab("Overview"):find("Cooler full",1,true))
land(PORGY,1);assert(files["trip-offer.txt"]:match(" 1\n$") and logged("Cooler full"));press("release")
-- The first trip is saved toward the $2,500 permit, not paid out: nothing owed, nothing lost.
before=cash
local six=6*T.price(YELLOW,32,false)
sell(898,200,10);see("saved for Coastal permit");confirm()
assert(cash==before and files["club.txt"]:match("^v1 %d+ %d+ %d+ "..six.." "),files["club.txt"]:sub(1,60))
assert(tab("Licence"):find("of $2,500",1,true) and tab("Overview"):find("(saving)",1,true))
-- The second trip completes it; the remainder pays out at once.
for _=1,6 do land(YELLOW,2);press("dealer") end
sell(898,200,10);see("Pays saved Coastal permit");confirm()
assert(cash==before+2*six-2500 and files["club.txt"]:find("\nmember 2 ",1,true),cash-before)
assert(tab("Licence"):find("Coastal permit: legal tier 1-2",1,true) and tab("Licence"):find("Offshore permit $6,000",1,true))
-- A protected Hogfish now keeps legally and spends exactly one tag.
land(HOG,2);assert(files["trip-offer.txt"]:match(" 0\n$"));press("legal")
assert((st().tags[HOG] or 0)==0 and files["club.txt"]:find("\nkept "..HOG.." 32 1",1,true))
land(HOG,2);assert(files["trip-offer.txt"]:match(" 2\n$") and logged("Needs a Hogfish tag"));press("release")
-- Wallet cap: pay up to $20,000, keep the rest unpaid and safe, pay it later.
cash=19900
before=claims
local legalHog=T.price(HOG,32,true)
sell(99,200,3);confirm()
assert(cash==20000 and claims==before+1 and files["club.txt"]:match("^v1 %d+ %d+ %d+ "..(legalHog-100).." "),files["club.txt"]:sub(1,80))
assert(files["phone.txt"]:find("Wallet full at $20,000",1,true))
cash=5000;settle(12)
press("payout");settle(5)
assert(cash==5000+legalHog-100 and files["club.txt"]:match("^v1 %d+ %d+ %d+ 0 "))
-- Abandon needs the phone's second press and clears only that order's partial progress.
assert(st().orders.dealer.progress[1]==1)
press("drop_dealer")
assert(not st().orders.dealer.recipe and #st().deliver==0 and st().orders.dealer.prev==D.id)
assert(tab("Orders"):find("# DEALER OFFER",1,true))
-- Restart keeps tags, permit, receipts and the done orders; no payment repeats.
local paid=claims
saved=files;launch(4244)(saved);settle(8);T=vh.club_trip
assert(claims==paid and files["club.txt"]:find("\nmember 2 ",1,true) and #st().done==1 and st().rank==2)
assert(files["phone.txt"]:find("Coastal permit",1,true))
snap("late")
print("LOOP2 career trip passed: phone, debug page, orders, partial delivery, skip, cooldown, tags, permits, wallet cap, restart")
