-- Only prepended by the disposable builder. No production evidence provider or stow.
local points=...
assert((vh.read_file("shop-anchor.txt") or ""):match("^anchor v1 loop1 "))
-- Line 3 may hold an unsettled wallet claim. main.lua settles it or stops for review.
assert((vh.read_file("club.txt") or ""):match("^[^\n]+\n[^\n]+\n[^\n]+\n"))
local T={cost=75}
local session=tostring(vh.session())
local cat,site,pos,boat
local target="home"
local lastPos,marker
local sonar,echoes=false,{}
local clear,valid=false,nil
-- Flow lookup walks the script heaps. Sample on decisions, not on every phone poll.
local function freeRoam()
    local flow=vh.flow_state()
    return flow~=nil and flow.running==true and flow.ticking==true and flow.busy==false
end
local initial=vh.read_file("landings.txt")
local function distance(p)
    return math.sqrt((p.x-pos.x)^2+(p.y-pos.y)^2)
end
-- Radius handles are native-owned, outside ViceHook's point marker registry.
local areaHandle,areaTarget
-- Area with a centre icon, plain area or radar-only radius.
local looks={0x4B0BA4D4,"blip_style_area","blip_style_radius"}
local look=1
local function removeArea()
    if not areaHandle then return true end
    local b=vh.buffer(8)
    b:set_i32(0,areaHandle)
    vh.native("HUD::REMOVE_BLIP",b)
    if b:i32(0)~=0 and vh.native("HUD::DOES_BLIP_EXIST",areaHandle) then return false end
    areaHandle,areaTarget=nil,nil
    return true
end
local function track(id)
    if not removeArea() then return vh.log("Trip area removal pending") end
    local p=points[id]
    if p and p.radius then
        local style=looks[look]
        if type(style)=="string" then style=vh.joaat(style) end
        local handle=vh.native("MAP::BLIP_ADD_FOR_RADIUS",style,p,p.radius,false)
        if handle and handle~=0 then
            areaHandle,areaTarget=handle,id
            local purple=vh.native("MAP::BLIP_ADD_MODIFIER",handle,0x518C57F4)
            vh.log("Trip radius",id,handle,p.radius,tostring(purple))
        else vh.log("Trip radius unavailable",id) end
    end
    target=id
    marker=nil
    vh.log("Trip track",id or "hidden")
end
-- In-game GPS: an explicit Track/Mark press also sets the player's waypoint, so the route shows at once.
-- TASK::_0x43D5F41AED047FF0 is the waypoint setter (x, y, z, 0) on 1.0.2.1 (research in the PR). Automatic
-- re-targeting after a keep never touches the waypoint; Hide clears it only while it is still ours.
local nav={}
local function call(name,...)
    local ok,v=pcall(vh.native,name,...)
    if ok then return v end
end
local function ours()
    if not nav.x or call("HUD::IS_WAYPOINT_ACTIVE")~=true then return false end
    local w=call("MAP::_GET_WAYPOINT_COORDS")
    return type(w)=="table" and type(w.x)=="number" and (w.x-nav.x)^2+(w.y-nav.y)^2<=4
end
local function navigate(p)
    if not p then
        if ours() then
            local ok=pcall(vh.native,"HUD::SET_WAYPOINT_OFF")
            vh.log("Trip: nav cleared",tostring(ok))
        end
        nav={}
        return
    end
    local ok,err=pcall(vh.native,"TASK::_0x43D5F41AED047FF0",p.x+0.0,p.y+0.0,(p.z or 0)+0.0,0)
    nav={x=p.x,y=p.y,due=vh.ticks()+1500}
    vh.log("Trip: nav set",ok and "sent" or tostring(err))
end
-- Logged once after a set: waypoint active, distance from the request and whether a route exists.
function T.navCheck()
    if not nav.due or vh.ticks()<nav.due then return end
    nav.due=nil
    local w=call("HUD::IS_WAYPOINT_ACTIVE")==true and call("MAP::_GET_WAYPOINT_COORDS")
    local err=type(w)=="table" and type(w.x)=="number" and math.sqrt((w.x-nav.x)^2+(w.y-nav.y)^2)
    vh.log("Trip: nav check","active="..tostring(w and true or false),"error="..(err and string.format("%.1f",err) or "-"),
        "route="..tostring(call("PATHFIND::GET_GPS_BLIP_ROUTE_FOUND")),"length="..tostring(call("PATHFIND::GET_GPS_BLIP_ROUTE_LENGTH")))
end
local PLACE={shop="Clubhouse",dealer9="Dealer 9",home="Home",dock="Dock",boat="Boat",near="Fishing spot"}
local function go(id)
    track(id)
    navigate(id and points[id])
    if T.themeName=="Leonida" and id and points[id] then
        vh.notify("Waypoint set  ·  "..(PLACE[id] or points[id].guide or "Fishing spot"))
    end
end
function T.markers()
    local wanted={}
    if target and target~=areaTarget then
        local p=points[target]
        if not marker or (p.x-marker.x)^2+(p.y-marker.y)^2>400 then marker=p end
        wanted[1]={id=target,position=marker,colour=({shop="light_blue",dealer9="red",home="white",dock="white",near="pink"})[target]}
    end
    if sonar and clear then
        for i=1,math.min(3,#echoes) do
            wanted[#wanted+1]={id="fish"..i,position=echoes[i],style="fishing"}
        end
    end
    return wanted
end
-- LOOP2 career (career.lua): permits, harvest tags, variety ranks and two order tracks. Prices
-- come from there and must match capabilities/trip/balance.py.
local Career=assert(load(assert(vh.read_file("career.lua")),"=career.lua","t"))()
T.base={}
T.cash=true   -- every sale is paid into story cash
-- The committed ledger lines, set by main.lua. The rank is read from them on every quote.
T.lines=function() return {} end
local function careerState()
    local st=T.career:parse(T.lines() or {})
    st.clock=math.max(st.clock,T.now())
    return st
end
T.state=function() return careerState() end
-- Every price on every phone page asks for the rank: parse the ledger lines only when they change.
local rankText,rankValue
function T.rank()
    local text=table.concat(T.lines() or {},"\n")
    if text~=rankText then rankText,rankValue=text,T.career:rank(T.career:parse(T.lines() or {}).distinct) end
    return rankValue
end
function T.listed(key) return T.career and T.career:list(key) or 0 end
-- buyer "club" or "market"; nil means the counter the player stands at (the dealer pays dealer
-- rates for a legal fish its job takes).
function T.price(key,oz,legal,buyer)
    return T.career:price(key,oz,legal,T.rank(),buyer or (site=="port_gellhorn" and "market" or nil))
end
-- Lure classes the player can use. Small and medium saltwater are proven live (LOOP1 catches).
-- Others count only when the inventory read shows the lure, so no order needs missing gear.
local LURE_IDS={["small freshwater"]=0xFDFF976A,["medium freshwater"]=0xD6BB7C59,
    ["large saltwater"]=0x145128D1,candy=0x4FFA2A05}
local gearAt,gear=-1e9,nil
function T.lures()
    local now=vh.ticks()
    if gear and now-gearAt<10000 then return gear end
    gear={["small saltwater"]=true,["medium saltwater"]=true}
    local ped=vh.native("PLAYER::PLAYER_PED_ID")
    local inv=ped and vh.native("INVENTORY::_INVENTORY_GET_INVENTORY_ID_FROM_PED",ped)
    if inv and inv~=0 then
        for class,id in pairs(LURE_IDS) do
            local n=vh.native("INVENTORY::_INVENTORY_GET_INVENTORY_ITEM_COUNT_WITH_ITEMID",inv,id,true)
            if type(n)=="number" and n>0 then gear[class]=true end
        end
    end
    gearAt=now
    return gear
end
function T.ctx(base,st)
    return {rank=st.rankNow,level=base.level,lures=T.lures()}
end
-- Active play time for cooldowns: advances only on frames in free roam, at most 1 s per frame,
-- so pauses, menus and missions never run a cooldown down. Saved with the Club about once a minute.
local active={ms=nil,last=nil,saved=0}
function T.now()
    if not active.ms then
        active.ms=T.career and T.career:parse(T.lines() or {}).clock or 0
        active.saved=active.ms
    end
    return active.ms
end
function T.tick()
    local now=vh.ticks()
    T.now()
    if active.last and clear then
        local d=now-active.last
        if d>0 and d<=1000 then active.ms=active.ms+d end
    end
    active.last=now
    -- The phone's coverage grid, built in small slices (about 120 samples per frame).
    if T.gridStep then T.gridStep(120) end
    if T.pinsDue and T.pinsDue() then T.clearPins() end
    T.navCheck()
end
function T.clockDue() return T.now()-active.saved>=60000 end
function T.held(pending)
    return math.min(pending,T.career:reserved(careerState()))
end
-- Counter preview: what this sale does to the orders and any saved purchase, before confirming.
function T.saleLines(q,state)
    local st=careerState()
    local byId={}
    for _,e in ipairs(state and state.cooler or {}) do byId[e.id]=e end
    local items={}
    for _,it in ipairs(q.items or {}) do
        local e=byId[it.id]
        if e then items[#items+1]={id=e.id,key=e.key,legal=e.legal,track=T.saleTrack()} end
    end
    local delivered,bonus=T.career:preview(st,items)
    local out={}
    if delivered>0 then
        local o=st.orders[T.saleTrack()]
        out[#out+1]=delivered.." fish count toward "..T.career.recipes[o.recipe].name
    end
    if bonus>0 then out[#out+1]="Order complete: bonus +"..T.money(bonus) end
    local pending=(state and state.pending or 0)+(q.credit or 0)+bonus
    local copy=T.career:parse(T.career:lines(st))
    local ctx={level=state and state.level or 1}
    local debit=T.career:fund(copy,ctx,pending)
    for _,b in ipairs(copy.buys) do
        local seen=false
        for _,old in ipairs(st.buys) do if old.n==b.n then seen=true end end
        if not seen then out[#out+1]="Pays saved "..T.career:itemName(b.item).." -"..T.money(b.cost) end
    end
    local held=math.min(pending-debit,T.career:reserved(copy))
    if held>0 then out[#out+1]="Keeps "..T.money(held).." saved for "..T.career:itemName(copy.reserve[1].item) end
    local pay,cash=pending-debit-held,T.wallet()
    local room=cash and math.max(0,20000-cash) or pay
    out[#out+1]="Then pays "..T.money(math.min(pay,room)).." into your wallet"
    if pay>room then out[#out+1]="Wallet cap $20,000: "..T.money(pay-room).." stays unpaid" end
    return out
end
function T.configure(c)
    cat=c
    cat.trip=T
    local seen={}
    for i,p in ipairs(points.areas) do
        assert(cat.fish[p.key] and not seen[p.key])
        seen[p.key]=true
        points["area_"..i]=p
        if cat.fish[p.key]=="Stoplight Parrotfish" then points.free=p end
        if cat.fish[p.key]=="Atlantic Spanish Mackerel" then points.paid=p end
    end
    -- The career prices from the guide dollars and real tiers. The shop sees the legal list.
    local guide={}
    for key,g in pairs(cat.guide) do
        T.base[key]=T.base[key] or g.price
        guide[key]={tier=g.tier,price=T.base[key],lure=g.lure,spot=g.spot}
    end
    T.career=Career.new({fish=cat.fish,guide=guide})
    cat.trip.career=T.career
    for key,g in pairs(cat.guide) do g.price=T.career:list(key) end
end
function T.buyer(id)
    if site==id then return end
    site=id
end
-- seen: per-listing counts, so the dealer never takes more legal fish than its job still needs.
function T.accept(e,seen,cooler)
    if e.id:match("^legacy:") then return false end
    if site=="key_lento" then return e.legal==true end
    if site~="port_gellhorn" then return false end
    if not e.legal then return true end
    seen=seen or {}
    -- Poached fish of this species can only be sold here, and count toward the job first.
    if not seen[e.key] then
        local n=0
        for _,f in ipairs(cooler or {}) do if f.key==e.key and not f.legal then n=n+1 end end
        seen[e.key]=n
    end
    for _,m in ipairs(T.career:missing(careerState(),"dealer")) do
        if m.key==e.key and seen[e.key]<m.left then
            seen[e.key]=seen[e.key]+1
            return true
        end
    end
    return false
end
function T.why(e)
    if site=="port_gellhorn" and e.legal then return "Club fish: only for the dealer's job" end
    if site=="key_lento" and not e.legal then return "Poached: black market only" end
    return "Not bought here"
end
function T.saleTrack() return site=="port_gellhorn" and "dealer" or "legal" end
function T.owned(lines)
    for _,line in ipairs(lines) do if line=="trip lead "..T.cost then return true end end
end
-- main.lua rebuilds club.txt from its own fields. Career lines are carried over from the
-- committed revision unchanged, except the active clock and the highest rank seen.
function T.copyLead(view,lines)
    if not view then return end
    if T.owned(view.club) then lines[#lines+1]="trip lead "..T.cost end
    local st=T.career:parse(view.club)
    local distinct=0
    for _,line in ipairs(lines) do if line:match("^fish %x+ ") then distinct=distinct+1 end end
    local rank=T.career:rank(distinct)
    if rank>st.rank then
        local r=Career.RANKS[rank]
        vh.log("Career rank",r.name,"first reached",distinct,"species, dealer bid",r.dealer.."%","dealer tier",r.dealerTier)
        vh.notify("Rank up: "..r.name..". Dealer bids now "..r.dealer.."% of list")
        st.rank=rank
    end
    st.clock=math.max(st.clock,T.now())
    active.saved=st.clock
    for _,line in ipairs(T.career:lines(st)) do lines[#lines+1]=line end
end

-- Require one fresh, contiguous journal event. A backlog at mod load never creates stock.
function T.inspect(text,seq)
    valid=nil
    if text==initial then return end
    local prev
    for line in text:gmatch("[^\n]+") do
        if prev then
            local n,key,lb,tag=line:match("^(%d+) (%x+) (%S+) (%d+)$")
            n=tonumber(n)
            if not n or (prev>0 and n~=prev+1) or #key~=16 or not tonumber(lb)
                or tonumber(lb)<=0 or tonumber(lb)>2000 then return end
            prev=n
        else prev=0 end
    end
    if prev==seq+1 then clear=freeRoam(); if clear then valid=prev end end
end
vh.club_evidence={
    identity=function() return {owner="loop1",verified=true} end,
    mission=function() return not clear end,
    landing_owner=function(id)
        if valid==id and clear then return {owner="loop1",session=session,landing=id,verified=true} end
    end
}
-- The rod is Equipment 3/3 on the tested checkpoint. Neither spawned hull supplies one.
-- Never move a story vehicle. Only a trial spawn may be recalled at Isla.
local model=0x1894B0C683E7E218 -- Squalo
local function moor()
    local dock=points.dock
    if not clear or not pos or distance(dock)>85 or not freeRoam() then return vh.notify("Return to the starting pier") end
    if distance(dock)<9 then return vh.notify("Move clear of the mooring") end
    local buf=vh.buffer(32)
    buf:set_f32(0,-999)
    if not vh.native("WATER::GET_WATER_HEIGHT_NO_WAVES",dock,buf) or
        not (math.abs(buf:f32(0)-dock.z)<2) then return vh.log("Trip water check failed") end
    if boat and vh.native("ENTITY::DOES_ENTITY_EXIST",boat) then
        if vh.model_key(boat)~=model then return end
        for seat=-1,6 do
            if vh.native("VEHICLE::GET_PED_IN_VEHICLE_SEAT",boat,seat) then return vh.notify("Boat occupied") end
        end
        vh.native("ENTITY::SET_ENTITY_COORDS",boat,dock,false,false,false,false,0.0)
    else
        boat=vh.spawn_vehicle(model,dock,0.0)
    end
    vh.log("Trip loaner",tostring(boat),buf:f32(0))
    if boat then
        points.boat=vh.native("ENTITY::GET_ENTITY_COORDS",boat,true)
        track("boat")
    end
end
-- Fast boat: one trial spawn at a time, in open water ahead of the player. Never a story vehicle.
local fastModels={{"dinghy","Dinghy"},{"speeder700gt","Speeder 700 GT"}}
local fast,fastPick=nil,1
local function wallet()
    local ped=vh.native("PLAYER::PLAYER_PED_ID")
    local inv=ped and vh.native("INVENTORY::_INVENTORY_GET_INVENTORY_ID_FROM_PED",ped)
    if not inv or inv==0 then return nil end
    return vh.native("INVENTORY::_INVENTORY_GET_INVENTORY_ITEM_COUNT_WITH_ITEMID",inv,0x7C407083,true)
end
T.wallet=wallet
local function spawnFast()
    local ped=vh.native("PLAYER::PLAYER_PED_ID")
    if not ped or not pos or not clear or not freeRoam() then return vh.notify("Free roam required") end
    if vh.native("PED::IS_PED_IN_ANY_VEHICLE",ped,false,false,false) then return vh.notify("Step out of the vehicle first") end
    local h=math.rad(vh.native("ENTITY::GET_ENTITY_HEADING",ped) or 0)
    local at
    for _,d in ipairs({12,18,25}) do
        local p={x=pos.x-math.sin(h)*d,y=pos.y+math.cos(h)*d,z=pos.z}
        local buf=vh.buffer(32)
        buf:set_f32(0,-999)
        if vh.native("WATER::GET_WATER_HEIGHT_NO_WAVES",p,buf) and buf:f32(0)>-50 and math.abs(buf:f32(0)-pos.z)<6 then
            p.z=buf:f32(0)+0.5; at=p; break
        end
    end
    if not at then return vh.notify("Face open water within 25 m") end
    local name,label=table.unpack(fastModels[fastPick])
    local key=vh.find_model(name)
    if not key then return vh.log("Trip fast boat model missing",name) end
    if fast and vh.native("ENTITY::DOES_ENTITY_EXIST",fast) and vh.model_key(fast)==key then
        for seat=-1,6 do
            if vh.native("VEHICLE::GET_PED_IN_VEHICLE_SEAT",fast,seat) then return vh.notify("Boat occupied") end
        end
        vh.native("ENTITY::SET_ENTITY_COORDS",fast,at,false,false,false,false,0.0)
    else
        fast=vh.spawn_vehicle(key,at,h)
    end
    vh.log("Trip fast boat",label,tostring(fast))
    vh.notify(fast and (label.." ready ahead") or "Boat unavailable")
end
-- Large saltwater lure. The catalogue item, its unlock and the fishing script's lure wheel all use
-- 0x145128D1 (catalog_sp item, catalog_unlocks_sp, award 0xE4F1B0A5 that grants it, quantity 1).
-- 0x4F815757 (joaat of item_lure_l_salt_water) is only a category tag on another item: granting
-- it changed nothing. The count of every lure is logged before and two seconds after a grant.
local LURE=0x145128D1
local LURES={{0xFDFF976A,"small fresh"},{0xD6BB7C59,"medium fresh"},{0x0FD29421,"small salt"},
    {0x7ADE4A3F,"medium salt"},{0x145128D1,"large salt"},{0x4FFA2A05,"candy cane"}}
local lureCheck
local function lureCount(item)
    local ped=vh.native("PLAYER::PLAYER_PED_ID")
    local inv=ped and vh.native("INVENTORY::_INVENTORY_GET_INVENTORY_ID_FROM_PED",ped)
    if not inv or inv==0 then return nil end
    return vh.native("INVENTORY::_INVENTORY_GET_INVENTORY_ITEM_COUNT_WITH_ITEMID",inv,item or LURE,true)
end
local function lureCounts()
    local out={}
    for _,l in ipairs(LURES) do out[#out+1]=l[2].."="..tostring(lureCount(l[1])) end
    return table.concat(out," ")
end
local function giveLure()
    if not clear or not freeRoam() then return vh.notify("Free roam required") end
    local before=lureCount()
    -- The trial DLL gives one with an explicit count (fight.inc). give_weapon's usual quantity gave none.
    vh.write_file("lure-request.txt",session.." "..vh.ticks().."\n")
    vh.log("Trip lure request",tostring(before),lureCounts())
    lureCheck={before=before,at=vh.ticks()+2000}
end
local nextUpdate,lastFlow,nextFlow,nextCool,nextCash,lastCash=0,nil,0,0,0,nil
local nextScan=0
local themeDirty=false   -- set by T.setTheme; T.poll then refreshes the phone and Club page
local function scan(now)
    if not sonar or now<nextScan then return end
    nextScan=now+1000
    echoes={}
    local text=vh.read_file("sonar.txt") or ""
    local run,stamp=text:match("^(%d+) (%d+)\n")
    if run~=session or now<tonumber(stamp) or now-tonumber(stamp)>3000 then return end
    for key,x,y,z in text:gmatch("\n(%x+) ([%d.-]+) ([%d.-]+) ([%d.-]+)") do
        local p={x=tonumber(x),y=tonumber(y),z=tonumber(z),name=cat.fish[key]}
        if p.x and p.y and p.z and p.name and distance(p)<=80 then
            echoes[#echoes+1]=p
            if #echoes>=16 then break end
        end
    end
    table.sort(echoes,function(a,b) return distance(a)<distance(b) end)
end
function T.poll()
    if vh.ticks()>=nextFlow then
        clear=freeRoam()
        nextFlow=vh.ticks()+5000
    end
    if lastFlow~=clear then vh.log("Trip free roam",tostring(clear)); lastFlow=clear end
    local ped=vh.native("PLAYER::PLAYER_PED_ID")
    pos=ped and vh.native("ENTITY::GET_ENTITY_COORDS",ped,true)
    if not pos or (pos.x==0 and pos.y==0) then return end
    scan(vh.ticks())
    if themeDirty then themeDirty=false; return true end
    if lureCheck and vh.ticks()>=lureCheck.at then
        local after=lureCount()
        vh.log("Trip lure count",tostring(lureCheck.before),tostring(after),lureCounts())
        vh.notify(after and after>(lureCheck.before or 0) and "Large saltwater lure added. Check the lure wheel"
            or "Lure count unchanged ("..tostring(after)..")")
        lureCheck=nil
    end
    if boat and vh.native("ENTITY::DOES_ENTITY_EXIST",boat) and vh.model_key(boat)==model then
        points.boat=vh.native("ENTITY::GET_ENTITY_COORDS",boat,true)
    else
        boat,points.boat=nil,nil
        if target=="boat" then track("home") end
    end
    if target=="boat" and points.boat and distance(points.boat)<4 and distance(points.dock)<85
        and vh.native("PED::IS_PED_IN_ANY_VEHICLE",ped,false,false,false) then
        track("free")
    end
    -- Refresh the phone when the wallet changes (cash shown, payout room).
    if vh.ticks()>=nextCash then
        nextCash=vh.ticks()+2000
        local c=wallet()
        if c~=lastCash then lastCash=c; return true end
    end
    -- Refresh the phone while an order cooldown counts down, and once when it ends.
    if T.career and vh.ticks()>=nextCool then
        nextCool=vh.ticks()+5000
        local st=careerState()
        local waiting=false
        for _,o in pairs(st.orders) do if o["until"]>st.clock-5000 and o["until"]>0 then waiting=true end end
        if waiting then return true end
    end
    if vh.ticks()>=nextUpdate then
        nextUpdate=vh.ticks()+4000
        vh.log("Trip position",pos.x,pos.y,pos.z,points.boat and distance(points.boat) or -1)
        if not lastPos or distance(lastPos)>5 then lastPos=pos; return true end
    end
end
local function nav(id)
    local p=points[id]
    if not pos or not p then return "" end
    local deg=math.deg(math.atan(p.x-pos.x,p.y-pos.y))%360
    local dir=({"N","NE","E","SE","S","SW","W","NW"})[math.floor((deg+22.5)/45)%8+1]
    return ("  %.0fm %s %03d"):format(distance(p),dir,math.floor(deg))
end

-- Fight readout, drawn only while a fish is hooked (phase 9) or just after. Values come from
-- fight.txt (capabilities/trip/fight.inc). F02 found struggles about every 12 s, each burst's
-- pull 0.9x the last, tension (0..1) rising only while reeling into a struggle, and rod shake
-- above 0.5. Snap probe (f5bd56a, 18 Dec): the script set the broken flag the frame its own tension
-- reached 1.000, after climbing ~0.3/s while reeling flat out into a struggle. One earlier
-- break at 0.47 is unexplained (a second rule, or a spike between samples).
local F={next=0}
-- The lure on the rod (fight.inc: rod mode +0x30, key +0x38), named as the guide names lure classes.
local LURE_KEYS={["90199B638F00EACB"]="Small saltwater",["BCB496219FFA23DF"]="Medium saltwater",
    ["F60339BB710DD614"]="Large saltwater",["F353E14184C0EBA0"]="Small freshwater",
    ["FCC08681A5D84ECF"]="Medium freshwater",["8584D530592FA01F"]="Candy Cane"}
local function fightRead(now)
    local text=vh.read_file("fight.txt") or ""
    local run,ms,phase,rod,tension,pull,_,line,input=text:match("^(%d+) (%d+) (%-?%d+) (%d+) (%S+) (%S+) (%S+) (%S+) (%S+)[^\n]*\n")
    if run~=session or now-tonumber(ms)>1000 then return nil end
    local mode,key=text:match("^[^\n]* (%d+) (%x+)\n")
    return {ms=tonumber(ms),phase=tonumber(phase),rod=tonumber(rod),tension=tonumber(tension) or 0,
        pull=tonumber(pull) or 0,line=tonumber(line),input=tonumber(input) or 0,
        lure=mode=="0" and key and #key==16 and LURE_KEYS[key:upper()] or nil}
end
local function fightLog(f,outcome)
    local old=vh.read_file("fights.txt") or ""
    if #old>200000 then old="" end
    vh.write_file("fights.txt",old..("%d %s %d %d %.2f %.3f %.1f\n"):format(f.start,outcome,f.last-f.start,
        f.bursts,f.maxT,f.firstPull or 0,f.line0 or 0))
    vh.log("Trip fight",outcome,f.last-f.start,f.bursts,f.maxT,f.firstPull or 0)
    -- Weight-roll research: the game clock and where the fish was fought. The weight roll
    -- reads both (species hotspot and dawn/dusk windows, research/fish/README.md).
    local h,m=vh.native("CLOCK::GET_CLOCK_HOURS"),vh.native("CLOCK::GET_CLOCK_MINUTES")
    local ctx=vh.read_file("catch-context.txt") or ""
    if #ctx<200000 and pos then
        vh.write_file("catch-context.txt",ctx..("%s %d %s %02d:%02d %.1f %.1f\n"):format(session,f.start,outcome,
            tonumber(h) or -1,tonumber(m) or -1,pos.x,pos.y))
    end
end
-- Overlay kit for the bite and reel panels: rounded cards, pills, arcs and a fish glyph drawn with
-- vh.draw. Positions are fractions of the window; radii and thickness are fractions of its height,
-- widened by the window's aspect so circles stay round. Colours 0xRRGGBBAA, matching the phone.
local UI={ar=16/9,at=-1e9}
-- UI01 themes: Classic is the LOOP2 look unchanged, Leonida the sunset look. COL holds the active
-- one; Club/theme.txt stores the choice ("Leonida" or "Classic"), shared with the phone and counter.
local THEMES={
    Classic={card=0x0A141CE0,edge=0xFFFFFF14,text=0xF2F6F8FF,dim=0x9FB2BCFF,faint=0x5E7380FF,track=0x1E2E38FF,
        green=0x6EE7A0FF,amber=0xFFC857FF,orange=0xFF9B5BFF,red=0xFF4B4BFF,blue=0x5AB0FFFF,pink=0xFF78BEFF,
        club=0x6BEBCBFF,market=0xF05270FF,danger=0xFF8028FF,fresh=0x6EE7A0FF,ink=0x0A141CFF,redDim=0xB02828FF,radius=0.012,stamina=0x5AB0FFFF,
        tier={0xB0C0C4FF,0x70E28EFF,0x5CACFFFF,0xC084FFFF,0xFFCA5CFF}},
    Leonida={card=0x0A0B18D8,edge=0xFFFFFF1A,text=0xF4F1EAFF,dim=0xCFCDE0FF,faint=0x8E8CA3FF,track=0x22253AFF,
        green=0x36E2C4FF,amber=0xFFC65CFF,orange=0xFF8A4CFF,red=0xFF3E6CFF,blue=0x5AB0FFFF,pink=0xFF78BEFF,
        club=0x6FE38AFF,market=0xFF5C93FF,danger=0xFF8A4CFF,fresh=0x7BE08FFF,ink=0x0A0B18FF,redDim=0x9E2244FF,radius=0.018,stamina=0xFFB547FF,
        tier={0xC9D1E0FF,0x7BE08FFF,0x7DB8FFFF,0xC59BFFFF,0xFFC65CFF}},
}
local COL={}
T.themeName="Classic"
local function applyTheme(name)
    if not THEMES[name] then name="Classic" end
    T.themeName=name
    for k,v in pairs(THEMES[name]) do COL[k]=v end
end
-- Read once at load. A missing file is a first run: Leonida, written for the phone and counter.
-- Anything else that is not "Leonida" means Classic, as in the other two readers.
function T.loadTheme()
    local ok,text=pcall(vh.read_file,"theme.txt")
    if ok and text==nil then
        text="Leonida\n"
        pcall(vh.write_file,"theme.txt",text)
    end
    applyTheme(type(text)=="string" and text:match("^%s*Leonida%f[%A]") and "Leonida" or "Classic")
end
local function otherTheme() return T.themeName=="Leonida" and "Classic" or "Leonida" end
function T.setTheme(name)
    if not THEMES[name] or name==T.themeName then return end
    local ok=pcall(vh.write_file,"theme.txt",name.."\n")
    applyTheme(name)
    themeDirty=true
    vh.log("Club theme",name,ok and "saved" or "not saved")
end
applyTheme("Classic")
pcall(T.loadTheme)
local function aspect(now)
    if now-UI.at<2000 then return end
    UI.at=now
    local w,h=vh.screen and vh.screen()
    if w and h and h>0 then UI.ar=w/h end
end
local function arcPts(cx,cy,r,a0,a1,n)
    local pts={}
    for i=0,n do
        local a=a0+(a1-a0)*i/n
        pts[#pts+1]=cx+math.cos(a)*r/UI.ar; pts[#pts+1]=cy-math.sin(a)*r
    end
    return pts
end
local function rrect(x,y,w,h,r,c)
    r=math.min(r,h/2,w*UI.ar/2)
    local rx=r/UI.ar
    vh.draw.rect(x+rx,y,w-2*rx,h,c)
    if h>2*r then
        vh.draw.rect(x,y+r,rx,h-2*r,c)
        vh.draw.rect(x+w-rx,y+r,rx,h-2*r,c)
    end
    for _,k in ipairs({{x+rx,y+r,math.pi/2},{x+w-rx,y+r,0},{x+w-rx,y+h-r,-math.pi/2},{x+rx,y+h-r,math.pi}}) do
        local pts={k[1],k[2]}
        for _,v in ipairs(arcPts(k[1],k[2],r,k[3],k[3]+math.pi/2,5)) do pts[#pts+1]=v end
        vh.draw.poly(pts,c)
    end
end
-- A ring segment from angle a0 to a1 (radians, 0 = right, counter-clockwise).
local function arc(cx,cy,r,thick,a0,a1,c)
    local n=math.max(2,math.ceil(math.abs(a1-a0)/0.12))
    for i=0,n-1 do
        local t0,t1=a0+(a1-a0)*i/n,a0+(a1-a0)*(i+1)/n
        local ro,ri=r,r-thick
        vh.draw.poly({cx+math.cos(t0)*ro/UI.ar,cy-math.sin(t0)*ro,cx+math.cos(t1)*ro/UI.ar,cy-math.sin(t1)*ro,
            cx+math.cos(t1)*ri/UI.ar,cy-math.sin(t1)*ri,cx+math.cos(t0)*ri/UI.ar,cy-math.sin(t0)*ri},c)
    end
end
local function dot(cx,cy,r,c)
    local pts=arcPts(cx,cy,r,0,2*math.pi,14); pts[#pts-1],pts[#pts]=nil,nil
    vh.draw.poly(pts,c)
end
-- A small fish facing left (toward the rod), centred on cx,cy, h tall.
local function fishGlyph(cx,cy,h,c)
    local u=h/UI.ar
    vh.draw.poly({cx-1.1*u,cy, cx-0.5*u,cy-0.42*h, cx+0.5*u,cy-0.32*h, cx+0.9*u,cy,
        cx+0.5*u,cy+0.32*h, cx-0.5*u,cy+0.42*h},c)
    vh.draw.poly({cx+0.8*u,cy, cx+1.4*u,cy-0.45*h, cx+1.4*u,cy+0.45*h},c)
end
local function pill(x,y,w,h,c,text,tc,size,font)
    rrect(x,y,w,h,h/2,c)
    if text then vh.draw.text(text,x+w/2,y+(h-size)/2-size*0.12,size,tc,1,font or 2) end
end
local function card(x,y,w,h,accent)
    rrect(x,y,w,h,COL.radius,COL.card)
    if accent then rrect(x+0.006,y,w-0.012,0.004,0.002,accent) end
end
local function mix(a,b,t)   -- blend two 0xRRGGBBAA colours
    local out=0
    for sh=24,0,-8 do
        local ca,cb=(a>>sh)&255,(b>>sh)&255
        out=out|(math.floor(ca+(cb-ca)*t+0.5)<<sh)
    end
    return out
end
-- Panel column: the upper right, clear of the game's control prompts at the bottom.
local PX,PY,PW=0.772,0.15,0.205
-- Lure classes as the guide names them: "Small saltwater", "Small or large saltwater*", "Candy Cane".
local function lureKind(l)
    l=(l or ""):lower()
    if l:find("candy") then return "candy" elseif l:find("fresh") then return "fresh" else return "salt" end
end
local function lureColour(l) local k=lureKind(l); return k=="candy" and COL.pink or k=="fresh" and COL.fresh or COL.blue end
local function lureFits(fish,mine)
    if not fish or not mine then return false end
    if fish==mine then return true end
    local f,m=fish:lower(),mine:lower()
    if lureKind(f)~=lureKind(m) then return false end
    for _,size in ipairs({"small","medium","large"}) do
        if m:find(size) and f:find(size) then return true end
    end
    return false
end
T.lureFits=lureFits
local function lureChip(l)
    local k=lureKind(l)
    if k=="candy" then return "CANDY" end
    local size=(l or ""):lower():match("^(%a+)") or ""
    return size:upper().."  ·  "..(k=="fresh" and "FRESH" or "SALT")
end
-- What can bite here. The fishing script does not pick species from a table: it looks at the
-- ambient fish already swimming near the lure (GET_ENTITY_MODEL) and spawns more of those whose
-- lure class matches the lure in use (VI_CREATE_PED_ASYNC). So the spawns around the cast
-- (spawns.txt, fight.inc) are what bites now, and the other ambient fish nearby (sonar.txt,
-- sonar.inc) are what another lure would bring. Shown only while the lure is out.
local A={next=0,bite={},other={},map={},lure=nil,cast=0,seen=0}
local function near(x,y,r) return pos and (tonumber(x)-pos.x)^2+(tonumber(y)-pos.y)^2<=r^2 end
-- The game's ambient spawn map (research/spawn/habitat.py, private habitat.txt): which species
-- the population streamer may place in the water around a point, whatever the time of day.
local H
local function habitat()
    if H then return H end
    H={}
    local text=vh.read_file("habitat.txt") or ""
    if not text:match("^habitat v1 ") then return H end
    local s
    for kind,rest in text:gmatch("\n(%u) ([^\n]+)") do
        if kind=="S" then
            local a,b,c,d=rest:match("(%S+) (%S+) (%S+) (%S+)")
            s={box={tonumber(a),tonumber(b),tonumber(c),tonumber(d)},polys={},cyls={},fish={}}
            H[#H+1]=s
        elseif kind=="P" and s then
            local p={}
            for x,y in rest:gmatch("([%d.-]+),([%d.-]+)") do p[#p+1]=tonumber(x); p[#p+1]=tonumber(y) end
            s.polys[#s.polys+1]=p
        elseif kind=="C" and s then
            local x,y,r=rest:match("(%S+) (%S+) (%S+)")
            s.cyls[#s.cyls+1]={tonumber(x),tonumber(y),tonumber(r)}
        elseif kind=="F" and s then
            -- key:score, the expected share of spawner picks (1 = a dedicated spawner).
            for key,score in rest:gmatch("(%x+):?([%d.e-]*)") do
                if #key==16 then s.fish[key]=(s.fish[key] or 0)+(tonumber(score) or 1) end
            end
        end
    end
    vh.log("Trip habitat shapes",#H)
    return H
end
local function inPoly(p,x,y)
    local c,n=false,#p
    local jx,jy=p[n-1],p[n]
    for i=1,n,2 do
        local ix,iy=p[i],p[i+1]
        if (iy>y)~=(jy>y) and x<(jx-ix)*(y-iy)/(jy-iy)+ix then c=not c end
        jx,jy=ix,iy
    end
    return c
end
function T.spawnable(x,y)
    local out={}
    for _,s in ipairs(habitat()) do
        local b=s.box
        if x>=b[1] and x<=b[3] and y>=b[2] and y<=b[4] then
            local hit=false
            for _,c in ipairs(s.cyls) do if (x-c[1])^2+(y-c[2])^2<=c[3]^2 then hit=true end end
            for _,p in ipairs(s.polys) do if not hit and inPoly(p,x,y) then hit=true end end
            if hit then for key,score in pairs(s.fish) do out[key]=(out[key] or 0)+score end end
        end
    end
    return out
end
-- Coverage grid for the phone: the spawn map sampled every 250 m (cell centres), built a few
-- hundred cells per frame so the game never stalls. Counts become "found in N of M sections" and a
-- coarse north-up mini map. Only counts and run-length masks leave this file, never positions.
local G={step=250,dw=44}
function T.gridStep(budget)
    if G.done then return true end
    if not G.cols then
        local hab=habitat()
        if #hab==0 then G.done,G.none=true,true; return true end
        local x0,y0,x1,y1=math.huge,math.huge,-math.huge,-math.huge
        for _,sec in ipairs(hab) do
            local b=sec.box
            x0,y0,x1,y1=math.min(x0,b[1]),math.min(y0,b[2]),math.max(x1,b[3]),math.max(y1,b[4])
        end
        G.x0,G.y1=x0,y1
        G.cols=math.max(1,math.ceil((x1-x0)/G.step))
        G.rows=math.max(1,math.ceil((y1-y0)/G.step))
        -- The mini map frames the club's fishing areas and places (12 % margin), not the open sea.
        local a0,b0,a1,b1=math.huge,math.huge,-math.huge,-math.huge
        local spots={points.shop,points.home,points.dealer9}
        for _,p in ipairs(points.areas) do spots[#spots+1]=p end
        for _,p in ipairs(spots) do
            if p then a0,b0,a1,b1=math.min(a0,p.x),math.min(b0,p.y),math.max(a1,p.x),math.max(b1,p.y) end
        end
        if a0==math.huge then a0,b0,a1,b1=x0,y0,x1,y1 end
        local mx,my=(a1-a0)*0.12+500,(b1-b0)*0.12+500
        a0,b0,a1,b1=a0-mx,b0-my,a1+mx,b1+my
        G.dh=math.max(8,math.min(64,math.floor(G.dw*(b1-b0)/(a1-a0)+0.5)))
        G.cs=math.max((a1-a0)/G.dw,(b1-b0)/G.dh)
        G.mx0=(a0+a1)/2-G.cs*G.dw/2
        G.my1=(b0+b1)/2+G.cs*G.dh/2
        G.water,G.fish,G.total,G.next={},{},0,0
    end
    local n=G.cols*G.rows
    for _=1,budget or 400 do
        if G.next>=n then break end
        local i=G.next
        G.next=i+1
        local c,r=i%G.cols,i//G.cols
        local here=T.spawnable(G.x0+(c+0.5)*G.step,G.y1-(r+0.5)*G.step)
        local any=false
        for key in pairs(here) do
            any=true
            local list=G.fish[key]
            if not list then list={}; G.fish[key]=list end
            list[#list+1]=i
        end
        if any then G.water[i]=true; G.total=G.total+1 end
    end
    if G.next>=n then
        G.done=true
        vh.log("Trip map grid",G.cols.."x"..G.rows,"sections",G.total)
    end
    return G.done
end
local function cellOf(i) return i%G.cols,i//G.cols end
local function displayAt(p)
    if not p or not G.cs then return nil end
    local c=math.floor((p.x-G.mx0)/G.cs)
    local r=math.floor((G.my1-p.y)/G.cs)
    if c<0 or r<0 or c>=G.dw or r>=G.dh then return nil end
    return r*G.dw+c
end
-- A grid cell's mini map cell, computed once: the phone pages ask for it thousands of times.
local function displayIndex(c,r)
    local i=r*G.cols+c
    G.disp=G.disp or {}
    local d=G.disp[i]
    if d==nil then d=displayAt({x=G.x0+(c+0.5)*G.step,y=G.y1-(r+0.5)*G.step}) or false; G.disp[i]=d end
    return d or nil
end
local function rle(cells,n)
    local out,last,count={},nil,0
    for i=0,n-1 do
        local v=cells[i] or "."
        if v==last then count=count+1
        else
            if last then out[#out+1]=last..(count>1 and count or "") end
            last,count=v,1
        end
    end
    out[#out+1]=last..(count>1 and count or "")
    return table.concat(out)
end
-- Coverage for one species: cells, total, or nil while the grid is building or missing.
function T.cover(key)
    if not G.done or G.none then return nil end
    return #(G.fish[key] or {}),G.total
end
function T.mapBase()
    if not G.done or G.none then return nil end
    if not G.base then
        local cells={}
        for i in pairs(G.water) do local d=displayIndex(cellOf(i)); if d then cells[d]="w" end end
        G.base=G.dw.." "..G.dh.." "..rle(cells,G.dw*G.dh)
    end
    return G.base
end
-- Overlay for some species: f = spawns, h = club hotspot, p = you, t = the marker you follow.
-- Cached per species set until the player's or the marker's mini map cell changes: every phone
-- refresh draws one map per fish page, and building them all took tens of ms a refresh.
function T.mapFor(keys)
    if not G.done or G.none then return nil end
    local t=target and displayAt(points[target])
    local me=displayAt(pos)
    local sig=tostring(t).." "..tostring(me)
    if G.mapSig~=sig then G.mapSig,G.maps=sig,{} end
    local id=table.concat(keys," ")
    if G.maps[id] then return G.maps[id] end
    local cells={}
    for _,key in ipairs(keys) do
        for _,i in ipairs(G.fish[key] or {}) do local d=displayIndex(cellOf(i)); if d then cells[d]="f" end end
        for _,p in ipairs(points.areas) do
            if p.key==key then local d=displayAt(p); if d then cells[d]="h" end end
        end
    end
    if t then cells[t]="t" end
    if me then cells[me]="p" end
    G.maps[id]=G.dw.." "..G.dh.." "..rle(cells,G.dw*G.dh)
    return G.maps[id]
end
-- Selectable spots for one species: its club hotspot and up to `n` spawn sections spread over
-- its range (farthest-point picks, cached per species), nearest to the player first.
-- Each: {x=,y=,z=,cell=display index,hot=true for the hotspot}.
function T.spots(key,n)
    if not G.done or G.none then return {} end
    G.spread=G.spread or {}
    local picks=G.spread[key]
    if not picks then
        picks={}
        local cells=G.fish[key] or {}
        local xy={}
        for k,i in ipairs(cells) do
            local c,r=cellOf(i)
            xy[k]={G.x0+(c+0.5)*G.step,G.y1-(r+0.5)*G.step}
        end
        local cx,cy=0,0
        for _,q in ipairs(xy) do cx,cy=cx+q[1]/#xy,cy+q[2]/#xy end
        -- Farthest-point picks: the first nearest the centre, then each farthest from all picks so
        -- far. near[k] keeps each section's distance to its nearest pick (one pass per pick).
        local near={}
        for k,q in ipairs(xy) do near[k]=-((q[1]-cx)^2+(q[2]-cy)^2) end
        for _=1,math.min(8,#xy) do
            local far,fd=nil,-math.huge
            for k=1,#xy do if near[k]>fd then far,fd=k,near[k] end end
            if not far or (#picks>0 and fd<(G.step*3)^2) then break end
            local px,py=xy[far][1],xy[far][2]
            picks[#picks+1]={x=px,y=py,z=0}
            for k,q in ipairs(xy) do
                local d=(q[1]-px)^2+(q[2]-py)^2
                if #picks==1 or d<near[k] then near[k]=d end
            end
        end
        G.spread[key]=picks
    end
    local out={}
    for _,p in ipairs(points.areas) do
        if p.key==key then out[#out+1]={x=p.x,y=p.y,z=p.z or 0,hot=true,cell=displayAt(p)} end
    end
    local list={}
    for _,q in ipairs(picks) do list[#list+1]={x=q.x,y=q.y,z=0,cell=displayAt(q)} end
    if pos then table.sort(list,function(a,b) return (a.x-pos.x)^2+(a.y-pos.y)^2<(b.x-pos.x)^2+(b.y-pos.y)^2 end) end
    for _,q in ipairs(list) do if #out<(n or 6) and q.cell then out[#out+1]=q end end
    return out
end
-- The nearest spawn section of a species to the player, as a temporary marker point.
-- The pick is cached per species until the player moves 50 m; the distance is always fresh.
function T.nearest(key)
    if not G.done or G.none or not pos then return nil end
    local qx,qy=pos.x//50,pos.y//50
    if G.nearX~=qx or G.nearY~=qy then G.nearX,G.nearY,G.near=qx,qy,{} end
    local hit=G.near[key]
    if hit==nil then
        local cols,x0,y1,s,px,py=G.cols,G.x0,G.y1,G.step,pos.x,pos.y
        local bx,by,bd
        for _,i in ipairs(G.fish[key] or {}) do
            local x,y=x0+(i%cols+0.5)*s,y1-(i//cols+0.5)*s
            local d=(x-px)^2+(y-py)^2
            if not bd or d<bd then bx,by,bd=x,y,d end
        end
        hit=bx and {bx,by} or false
        G.near[key]=hit
    end
    if not hit then return nil end
    return {x=hit[1],y=hit[2],z=0},math.sqrt((hit[1]-pos.x)^2+(hit[2]-pos.y)^2)
end
-- Leonida Biting here, after the first canvas design: sunset stripe, eyebrow and big title, a
-- two-part lure chip, one tile per fish with a fish icon, where it sells and its price, ORDER
-- chips, and the active orders with progress pips at the bottom. Same data as the Classic panel.
local SUNSET={0xFF3E8AFF,0xFF8A4CFF,0xFFC65CFF}
local function biteLeonida(now,catch)
    -- Wider than the Classic column (the canvas panel was about 28 % of the screen); same right edge.
    local w=0.25
    local x,y=PX+PW-w,PY
    local u=1/UI.ar                         -- one height unit across
    local function tw(t,size) return vh.text_width and vh.text_width(t,size)*1.08 or #t*size*0.5*u end
    local orders=T.orderSummary and T.orderSummary() or {}
    local rowsH=math.max(1,#A.bite)*0.052
    local keyH=0.028
    local alsoH=#catch>0 and (0.03+#catch*0.03) or 0
    local ordH=0
    for i,o in ipairs(orders) do if i<=2 then ordH=ordH+0.034+#o.fish*0.024 end end
    if ordH>0 then ordH=ordH+0.016 end
    -- Keep the panel on screen: with long orders, fewer "can also catch" rows.
    while #catch>1 and PY+0.082+rowsH+alsoH+ordH+keyH+0.012>0.92 do
        table.remove(catch); alsoH=0.03+#catch*0.03
    end
    local h=0.082+rowsH+alsoH+ordH+keyH+0.012
    rrect(x,y,w,h,COL.radius,COL.card)
    for i,c in ipairs(SUNSET) do vh.draw.rect(x+0.008+(i-1)*(w-0.016)/3,y,(w-0.016)/3,0.004,c) end
    -- Header.
    vh.draw.text("AROUND YOUR LURE",x+0.012,y+0.015,0.012,COL.faint,0,2)
    vh.draw.text("BITING HERE",x+0.012,y+0.034,0.032,COL.text,0,2)
    if A.lure then
        local k=lureKind(A.lure)
        local size=k=="candy" and "CANDY" or (((A.lure or ""):lower():match("^(%a+)") or ""):upper().." LURE")
        local water=k=="candy" and "" or (k=="fresh" and "FRESH" or "SALT")
        local w1,w2=tw(size,0.012)+0.012,water~="" and tw(water,0.012)+0.012 or 0
        -- On the eyebrow line, top right: the big title below always has the full width.
        local cx,cy=x+w-0.012-w1-w2,y+0.011
        pill(cx,cy,w1+w2,0.022,mix(COL.card,COL.text,0.18))
        pill(cx,cy,w1,0.022,COL.text,size,COL.ink,0.012,2)
        if water~="" then vh.draw.text(water,cx+w1+w2/2,cy+0.005,0.012,lureColour(A.lure),1,2) end
    end
    -- Fish around the lure: one tile each.
    local ty=y+0.08
    if #A.bite==0 then
        vh.draw.text("Fish are gathering"..("."):rep((now//400)%4),x+0.014,ty+0.016,0.0175,COL.dim,0,3)
        ty=ty+0.052
    end
    for _,e in ipairs(A.bite) do
        local tag,tc=T.keepTag and T.keepTag(e.key)
        local want=T.wanted and T.wanted(e.key)
        rrect(x+0.006,ty,w-0.012,0.046,0.01,want and mix(COL.card,COL.amber,0.14) or mix(COL.card,COL.text,0.045))
        rrect(x+0.012,ty+0.008,0.03*1.45*u,0.03,0.008,mix(COL.card,COL.text,0.08))
        fishGlyph(x+0.012+0.015*1.45*u,ty+0.023,0.016,COL.tier[e.tier or 1])
        local nx=x+0.016+0.03*1.45*u+0.004
        local name=(e.count>1 and (e.count.."×  ") or "")..e.name
        vh.draw.text(name,nx,ty+0.006,0.0175,COL.text,0,2)
        local meta=tag==nil and "" or tag=="POACH" and "Poach · Dealer 9" or tag=="ENDANGERED" and "Endangered · Dealer 9 only"
            or tag=="RELEASE" and "No buyer yet · release" or "Store for the Clubhouse"
        vh.draw.text(meta,nx,ty+0.027,0.0125,COL.faint,0,3)
        if want then
            local nw=tw(name,0.0175)
            if nx+nw+0.006+0.034<x+w-0.07 then pill(nx+nw+0.006,ty+0.008,0.034,0.016,COL.amber,"ORDER",COL.ink,0.0105,2) end
        end
        if tag=="RELEASE" then
            local rw=tw(tag,0.013)+0.014
            vh.draw.rect(x+w-0.014-rw,ty+0.012,rw,0.0015,COL.faint); vh.draw.rect(x+w-0.014-rw,ty+0.0335,rw,0.0015,COL.faint)
            vh.draw.text(tag,x+w-0.014-rw/2,ty+0.015,0.013,COL.dim,1,2)
        elseif tag=="POACH" or tag=="ENDANGERED" then
            vh.draw.text(tag,x+w-0.014,ty+0.014,0.0145,tc or COL.market,2,2)
        elseif tag then
            vh.draw.text(tag,x+w-0.014,ty+0.004,0.022,tc or COL.club,2,2)
            vh.draw.text("+$2/lb",x+w-0.014,ty+0.029,0.011,COL.faint,2,3)
        end
        ty=ty+0.052
    end
    -- What else this lure can catch here: compact rows.
    if #catch>0 then
        vh.draw.rect(x+0.012,ty+0.004,w-0.024,0.0012,COL.edge)
        vh.draw.text("THIS LURE CAN ALSO CATCH",x+0.012,ty+0.012,0.012,COL.faint,0,2)
        ty=ty+0.03
        for _,e in ipairs(catch) do
            local tag,tc=T.keepTag and T.keepTag(e.key)
            dot(x+0.017,ty+0.01,0.0042,e.rare and COL.faint or COL.tier[e.tier or 1])
            local name=e.name..(e.rare and "  (rare)" or "")
            local want=not e.rare and T.wanted and T.wanted(e.key)
            vh.draw.text(name,x+0.027,ty,0.0155,e.rare and COL.dim or COL.text,0,3)
            if want then
                local nw=tw(name,0.0155)
                if 0.027+nw+0.006+0.034<w-0.05 then pill(x+0.027+nw+0.006,ty+0.002,0.034,0.016,COL.amber,"ORDER",COL.ink,0.0105,2) end
            end
            if tag then vh.draw.text(tag,x+w-0.014,ty+0.001,0.0145,tc or COL.dim,2,2) end
            ty=ty+0.03
        end
    end
    -- Active orders: name, bonus and a pip per fish still to deliver.
    if ordH>0 then
        ty=ty+0.006
        vh.draw.rect(x+0.012,ty,w-0.024,0.0012,COL.edge)
        ty=ty+0.01
        for i,o in ipairs(orders) do
            if i>2 then break end
            vh.draw.text(o.name:upper(),x+0.012,ty,0.0175,COL.text,0,2)
            vh.draw.text("+"..T.money(o.bonus),x+w-0.012,ty,0.0175,o.market and COL.market or COL.amber,2,2)
            ty=ty+0.03
            for _,f in ipairs(o.fish) do
                vh.draw.text(f.name,x+0.012,ty,0.0135,COL.dim,0,3)
                vh.draw.text(f.have.."/"..f.need,x+w-0.012,ty,0.0135,COL.faint,2,3)
                local pw,gap=0.016,0.003
                local n=math.min(f.need,5)
                local px=x+w-0.04-n*(pw+gap)
                for j=1,n do rrect(px+(j-1)*(pw+gap),ty+0.006,pw,0.006,0.003,j<=f.have and (o.market and COL.market or COL.green) or COL.track) end
                ty=ty+0.024
            end
            ty=ty+0.004
        end
    end
    -- Key to the tags, so a new player can read the panel without the phone.
    local ky=y+h-keyH+0.002
    vh.draw.rect(x+0.012,ky-0.006,w-0.024,0.0012,COL.edge)
    vh.draw.text("$ club",x+0.012,ky,0.013,COL.club,0,3)
    vh.draw.text("POACH Dealer 9",x+0.012+w*0.28,ky,0.013,COL.market,0,3)
    vh.draw.text("RELEASE no buyer",x+w-0.012,ky,0.013,COL.dim,2,3)
end
function T.around(now)
    -- A new cast starts when the panel was not drawn for a while: only its own spawns count.
    if now-A.seen>1500 then A.cast=now; A.next=0 end
    A.seen=now
    if now>=A.next then
        A.next=now+1000
        local counts,order,classes={},{},{}
        for run,ms,key,x,y in (vh.read_file("spawns.txt") or ""):gmatch("(%d+) (%d+) (%x+) ([%d.-]+) ([%d.-]+)") do
            if run==session and cat.fish[key] and tonumber(ms)>=A.cast-2000 and near(x,y,100) then
                if not counts[key] then counts[key]=0; order[#order+1]=key end
                counts[key]=counts[key]+1
                local g=cat.guide[key]
                if g then classes[g.lure]=(classes[g.lure] or 0)+1 end
            end
        end
        table.sort(order,function(a,b) return counts[a]>counts[b] end)
        -- The lure on the rod when the readout has it, else the lure class most fish around it share.
        local was=A.lure
        A.lure,A.sure=F.r and F.r.lure,F.r and F.r.lure~=nil
        if not A.lure then
            for lure,n in pairs(classes) do if not A.lure or n>classes[A.lure] then A.lure=lure end end
        end
        if A.lure and A.lure~=was then vh.log("Trip: lure",A.lure,A.sure and "(rod)" or "(spawns)") end
        A.bite={}
        for i=1,math.min(5,#order) do
            local key=order[i]
            A.bite[i]={key=key,name=cat.fish[key],count=counts[key],tier=T.info and T.info.TIERS[cat.fish[key]] or 1}
        end
        -- Ambient fish nearby of another lure class, one line per species.
        A.other={}
        local text=vh.read_file("sonar.txt") or ""
        local run,stamp=text:match("^(%d+) (%d+)\n")
        if run==session and now>=tonumber(stamp) and now-tonumber(stamp)<=3000 then
            local seen={}
            for key,x,y in text:gmatch("\n(%x+) ([%d.-]+) ([%d.-]+) [%d.-]+") do
                local g=cat.guide[key]
                if cat.fish[key] and g and not counts[key] and not seen[key] and g.lure~=A.lure and near(x,y,80) then
                    seen[key]=true
                    A.other[#A.other+1]={name=cat.fish[key],lure=g.lure}
                end
            end
            table.sort(A.other,function(a,b) return a.lure<b.lure or a.lure==b.lure and a.name<b.name end)
            while #A.other>4 do table.remove(A.other) end
        end
        -- Species the game's spawn map allows here, yours first. Covers fish not swimming by yet.
        A.map={}
        if pos then
            local shown={}
            for _,e in ipairs(A.bite) do shown[e.name]=true end
            for _,e in ipairs(A.other) do shown[e.name]=true end
            for key,score in pairs(T.spawnable(pos.x,pos.y)) do
                local g=cat.guide[key]
                if cat.fish[key] and g and not shown[cat.fish[key]] then
                    -- Under half a dedicated spawner: a member of a mixed set, seldom seen.
                    A.map[#A.map+1]={key=key,name=cat.fish[key],lure=g.lure,mine=lureFits(g.lure,A.lure),score=score,rare=score<0.5,tier=T.info and T.info.TIERS[cat.fish[key]] or 1}
                end
            end
            -- Common before rare, then your lure first, then the most likely.
            table.sort(A.map,function(a,b)
                if a.rare~=b.rare then return b.rare end
                if a.mine~=b.mine then return a.mine end
                if a.score~=b.score then return a.score>b.score end
                return a.name<b.name end)
            while #A.map>6 do table.remove(A.map) end
        end
    end
    -- Draw: what spawned around the lure, then what else this lure can catch here.
    aspect(now)
    local x,y,w=PX,PY,PW
    local catch={}
    for _,e in ipairs(A.map) do if e.mine then catch[#catch+1]=e end end
    while #catch>5 do table.remove(catch) end
    if T.themeName=="Leonida" then return biteLeonida(now,catch) end
    local rows=math.max(1,#A.bite)+(#catch>0 and #catch or 0)
    local h=0.072+rows*0.03+(#catch>0 and 0.034 or 0)
    local lc=A.lure and lureColour(A.lure) or COL.faint
    card(x,y,w,h,lc)
    vh.draw.text("BITING HERE",x+0.012,y+0.016,0.021,COL.text,0,2)
    if A.lure then
        local chip=lureChip(A.lure)
        local cw=vh.text_width and math.max(0.05,vh.text_width(chip,0.014)*1.05+0.016) or 0.075
        pill(x+w-cw-0.01,y+0.016,cw,0.022,lc,chip,COL.ink,0.014,2)
    end
    local ty=y+0.052
    local function row(e,label,right,rc,muted)
        dot(x+0.017,ty+0.011,0.0045,muted and COL.faint or COL.tier[e.tier or 1])
        vh.draw.text(label,x+0.027,ty,0.0175,muted and COL.dim or COL.text,0,3)
        if right then vh.draw.text(right,x+w-0.012,ty+0.001,0.0155,rc or COL.dim,2,2) end
        ty=ty+0.03
    end
    vh.draw.text("AROUND YOUR LURE",x+0.012,ty,0.0135,COL.faint,0,2)
    ty=ty+0.022
    if #A.bite==0 then
        local dots=("."):rep((now//400)%4)
        vh.draw.text("Fish are gathering"..dots,x+0.027,ty,0.0175,COL.dim,0,3)
        ty=ty+0.03
    end
    for _,e in ipairs(A.bite) do
        local tag,tc=T.keepTag and T.keepTag(e.key)
        row(e,(e.count>1 and (e.count.."×  ") or "")..e.name,tag,tc)
    end
    if #catch>0 then
        ty=ty+0.006
        vh.draw.text("THIS LURE CAN ALSO CATCH",x+0.012,ty,0.0135,COL.faint,0,2)
        ty=ty+0.022
        for _,e in ipairs(catch) do
            local tag,tc=T.keepTag and T.keepTag(e.key)
            row(e,e.name..(e.rare and "  (rare)" or ""),tag,tc,e.rare)
        end
    end
end
function T.frame()
    local now=vh.ticks()
    if now>=F.next then
        F.next=now+50
        local r=fightRead(now)
        F.r=r
        local f=F.fight
        if r and r.phase==9 then
            if not f then
                f={start=now,last=now,bursts=0,maxT=0,line0=r.line,burst=false}
                F.fight=f
            end
            local struggle=r.rod&8~=0
            if struggle and not f.burst then f.bursts=f.bursts+1; f.onset=now; f.peak=0 end
            if struggle then
                f.peak=math.max(f.peak or 0,r.pull)
                if f.bursts==1 then f.firstPull=math.max(f.firstPull or 0,r.pull) end
            end
            f.burst=struggle
            -- Rise rate for the snap countdown, smoothed over the 50 ms samples.
            if f.lastT and r.ms>f.lastMs then
                local rate=(r.tension-f.lastT)*1000/(r.ms-f.lastMs)
                f.rate=(f.rate or 0)*0.7+rate*0.3
            end
            f.lastT,f.lastMs=r.tension,r.ms
            f.maxT=math.max(f.maxT,r.tension)
            f.last=now
            f.broken=f.broken or r.rod&2~=0
        elseif f then
            -- The broken flag (rod bit 2) and phase 10 can follow the end of phase 9 by a few
            -- frames, so collect for 600 ms before naming the outcome. Phase 11 is a landing.
            f.endAt=f.endAt or now
            if r then
                f.broken=f.broken or r.rod&2~=0 or r.phase==10
                f.landed=f.landed or r.phase==11
            end
            if f.landed or now-f.endAt>=600 then
                local outcome=f.landed and "landed" or f.broken and "snapped" or "lost"
                fightLog(f,outcome)
                F.done={outcome=outcome,until_=now+4000}
                F.idle=false
                F.fight=nil
            end
        end
    end
    local r,f=F.r,F.fight
    -- A lost fight drops back to phase 8 with the line still out, so phase 8 alone is not a new cast:
    -- the line must have left the water first. Until then the result card stands in for the bite
    -- panel (A.seen keeps the current cast's spawns).
    if not (r and r.phase>=8 and r.phase<=10) then F.idle=true end
    if F.done and (now>=F.done.until_ or F.idle and r and r.phase==8 and not f) then F.done=nil end
    if r and r.phase==8 and not f then
        if F.done then A.seen=now else T.around(now) end
    end
    aspect(now)
    if F.done and now<F.done.until_ and not f then
        local o=F.done.outcome
        local c=o=="landed" and COL.green or COL.red
        local t=o=="landed" and "LANDED" or o=="snapped" and "LINE SNAPPED" or "FISH GOT AWAY"
        local fade=math.min(1,(F.done.until_-now)/600)
        pill(PX,PY,PW,0.05,mix(c&0xFFFFFF00,c,fade),t,COL.ink,0.03,2)
    end
    if not (r and f) then return end
    -- Reel panel: the cue, a tension gauge, fish stamina and how much line is out.
    local x,y,w=PX,PY,PW
    local struggle=r.rod&8~=0
    -- Owner play and logs: struggles every ~11.7 s, ~5 s long. The one break came while reeling
    -- through most of a struggle at only 0.43 tension, so the cue follows the struggle, not tension.
    local snapIn=f.rate and f.rate>0.05 and r.tension>=0.4 and (1-r.tension)/f.rate
    local danger=r.tension>=0.8 or (snapIn and snapIn<1.5)
    local cue,cc
    if danger then cue,cc="EASE OFF",(now//250)%2==0 and COL.red or COL.redDim
    elseif struggle then cue,cc="STOP REELING",COL.orange
    else cue,cc="REEL IN",COL.green end
    local h=0.335
    card(x,y,w,h,cc)
    pill(x+0.012,y+0.016,w-0.024,0.05,cc,cue,COL.ink,0.032,2)
    local status=snapIn and ("Line snaps in %.1f s"):format(snapIn) or struggle and "The fish is fighting"
        or ("Calm"..(f.onset and ("  ·  next fight in ~%d s"):format(math.max(0,(f.onset+12000-now)//1000)) or ""))
    vh.draw.text(status,x+w/2,y+0.074,0.0165,danger and COL.red or COL.dim,1,3)
    -- Tension gauge: a half ring from slack (left) to snap (right), red past 80 %.
    local t=math.max(0,math.min(1,r.tension))
    local gx,gy,gr,gt=x+w/2,y+0.19,0.075,0.016
    local A0,A1=math.pi,0
    local function at(v) return A0+(A1-A0)*v end
    local tc=t>=0.8 and COL.red or t>=0.5 and COL.orange or t>=0.3 and COL.amber or COL.green
    if T.themeName=="Leonida" then
        -- Canvas gauge: a tick ring outside the arc, coloured zones (slack, safe, careful, snap from
        -- 80 %), the filled part in the tension colour and a bright marker riding the ring.
        local function polar(a,r) return gx+math.cos(a)*r/UI.ar,gy-math.sin(a)*r end
        for k=0,30 do
            local a=at(k/30)
            local x1,y1=polar(a,gr+0.006)
            local x2,y2=polar(a,gr+(k%5==0 and 0.017 or 0.011))
            vh.draw.line(x1,y1,x2,y2,0.0018,mix(COL.track,COL.text,k%5==0 and 0.75 or 0.4))
        end
        arc(gx,gy,gr,gt,at(0),at(0.2),mix(COL.track,COL.blue,0.45))
        arc(gx,gy,gr,gt,at(0.2),at(0.67),mix(COL.track,COL.green,0.45))
        arc(gx,gy,gr,gt,at(0.67),at(0.8),mix(COL.track,COL.amber,0.45))
        arc(gx,gy,gr,gt,at(0.8),at(1),mix(COL.track,COL.red,0.55))
        if t>0.005 then arc(gx,gy,gr,gt*0.45,at(0),at(t),tc) end
        local x1,y1=polar(at(t),gr+0.01)
        local x2,y2=polar(at(t),gr-gt-0.006)
        vh.draw.line(x1,y1,x2,y2,0.007,COL.ink)
        vh.draw.line(x1,y1,x2,y2,0.0045,COL.text)
        vh.draw.text(("%d%%"):format(math.floor(t*100+0.5)),gx,gy-0.062,0.038,tc,1,2)
        vh.draw.text("LINE TENSION",gx,gy-0.019,0.0115,COL.faint,1,2)
        vh.draw.text("SLACK",gx-(gr+0.004)/UI.ar,gy+0.008,0.012,COL.dim,0,2)
        vh.draw.text("SNAP 100%",gx+(gr+0.004)/UI.ar,gy+0.008,0.012,COL.red,2,2)
    else
        arc(gx,gy,gr,gt,at(0),at(0.5),mix(COL.track,COL.green,0.25))
        arc(gx,gy,gr,gt,at(0.5),at(0.8),mix(COL.track,COL.amber,0.25))
        arc(gx,gy,gr,gt,at(0.8),at(1),mix(COL.track,COL.red,0.35))
        if t>0.005 then arc(gx,gy,gr,gt,at(0),at(t),tc) end
        local na=at(t)
        vh.draw.line(gx,gy,gx+math.cos(na)*(gr-gt*0.3)/UI.ar,gy-math.sin(na)*(gr-gt*0.3),0.004,COL.text)
        dot(gx,gy,0.006,COL.text)
        vh.draw.text(("%d%%"):format(math.floor(t*100+0.5)),gx,gy-0.058,0.03,tc,1,2)
        vh.draw.text("LINE TENSION",gx,gy+0.008,0.013,COL.faint,1,2)
        vh.draw.text("slack",gx-gr/UI.ar,gy+0.008,0.012,COL.faint,1,3)
        vh.draw.text("snap",gx+gr/UI.ar,gy+0.008,0.012,COL.faint,1,3)
    end
    -- Fish stamina: ten cells, from the pull of the latest fight against the first.
    local energy=f.firstPull and f.firstPull>0 and (f.peak and f.bursts>1 and f.peak/f.firstPull or 1) or 1
    energy=math.max(0,math.min(1,energy))
    local sy=y+0.228
    vh.draw.text("FISH STAMINA",x+0.012,sy,0.0135,COL.faint,0,2)
    vh.draw.text(f.bursts>0 and (f.bursts==1 and "1 fight" or f.bursts.." fights") or "",x+w-0.012,sy,0.0135,COL.dim,2,2)
    local cells,gap=10,0.003
    local cw=(w-0.024-gap*(cells-1))/cells
    local lit=math.ceil(energy*cells-0.001)
    for k=1,cells do
        rrect(x+0.012+(k-1)*(cw+gap),sy+0.022,cw,0.012,0.004,k<=lit and (struggle and COL.orange or COL.stamina) or COL.track)
    end
    -- Line out: the fish swims toward the rod as you reel.
    local ly=y+0.275
    vh.draw.text("LINE OUT",x+0.012,ly,0.0135,COL.faint,0,2)
    vh.draw.text(r.line and ("%.1f m"):format(r.line) or "?",x+w-0.012,ly,0.0135,COL.text,2,2)
    local left,right=x+0.03,x+w-0.03
    local frac=f.line0 and f.line0>0 and r.line and math.max(0,math.min(1,r.line/f.line0)) or 1
    local fx=left+(right-left)*frac
    local my=ly+0.034
    vh.draw.line(left,my,right,my,0.002,COL.track)
    vh.draw.line(left,my,fx,my,0.003,mix(COL.dim,tc,0.5))
    vh.draw.line(left-0.008,my-0.012,left-0.008,my+0.012,0.004,COL.dim)   -- the rod tip
    fishGlyph(fx+0.004,my,0.016,struggle and COL.orange or COL.text)
end
-- Share the phone's single-use choices. Never suppress the game's throw-back button.
local quick
function T.choice(offer,blocked)
    local q=quick
    local now=vh.ticks()
    if not q or q.offer~=offer or now>=q.untilTick then quick=nil; return end
    local input=vh.read_file("trip-input.txt") or ""
    if input==q.last then return end
    q.last=input
    local run,id,t,legal=input:match("^(%d+) (%d+) (%d+) ([01]) %d+ %d+ %d+\n$")
    if run~=session or tonumber(id)~=offer.landing or now<tonumber(t) or now-tonumber(t)>500 then return end
    local why=q.reason or (legal=="1" and q.legalWhy or legal=="0" and q.dealerWhy)
    if blocked or not clear or why then return vh.notify(why or "Free roam required") end
    quick=nil
    local commit=legal=="1" and q.legal or q.dealer
    return function() commit(input) end
end

-- Player phone ---------------------------------------------------------------------------------
local function money(n)
    local s=tostring(math.floor(n))
    while true do
        local a,b=s:gsub("^(%d+)(%d%d%d)","%1,%2")
        s=a
        if b==0 then return "$"..s end
    end
end
T.money=money
local function weight(oz)
    if oz<16 then return oz.." oz" end
    return (oz//16).." lb "..(oz%16).." oz"
end
local SHORT={["Atlantic Spanish Mackerel"]="Spanish Mackerel",["Stoplight Parrotfish"]="Parrotfish",
    ["Northern Red Snapper"]="Red Snapper",["Littlehead Porgy"]="Porgy",["Bluestriped Grunt"]="Grunt",
    ["Spotted Moray Eel"]="Moray Eel",["Yellowtail Snapper"]="Yellowtail",["Atlantic Spadefish"]="Spadefish"}
local function fishList(list,short)
    local out={}
    for _,f in ipairs(list) do
        local name=cat.fish[f.key]
        out[#out+1]=(f.left or f.count).." "..(short and SHORT[name] or name)
    end
    local text=table.concat(out," + ")
    if not short and #text>34 then return fishList(list,true) end
    return text
end
local function clockText(ms)
    local sec=math.max(0,ms//1000)
    return ("%d:%02d"):format(sec//60,sec%60)
end
-- How this catch can be kept now: "store" (licensed, for the club), "poach" (endangered or no
-- licence, for the black market) or nil, with the reasons the other classes are refused.
local function keepMode(s,st,key)
    local ctx=T.ctx(s,st)
    local okL,legalWhy=T.career:keep(T.career:parse(T.career:lines(st)),key,true,ctx)
    if okL then return "store" end
    local okD,dealerWhy=T.career:keep(T.career:parse(T.career:lines(st)),key,false,ctx)
    if okD then return "poach",legalWhy end
    return nil,legalWhy,dealerWhy
end
-- The bite panel's tag per species: the club price when it may be stored, Poach when only the black
-- market takes it, Release otherwise. Uses the last phone state; refreshed at most once a second.
local tags={at=-1e9}
function T.keepTag(key)
    local s=T.lastState
    if not (s and key and T.career) then return nil end
    local now=vh.ticks()
    if now-tags.at>1000 or tags.theme~=T.themeName then tags={at=now,theme=T.themeName} end
    if tags[key]==nil then
        local ok,mode=pcall(keepMode,s,careerState(),key)
        if not ok then tags[key]=false
        elseif mode=="store" then tags[key]={money(T.price(key,0,true,"club")),COL.club}
        elseif mode=="poach" then tags[key]={T.career.prohibited[key] and "ENDANGERED" or "POACH",T.career.prohibited[key] and COL.danger or COL.market}
        else tags[key]={"RELEASE",COL.faint} end
    end
    local t=tags[key]
    if t then return t[1],t[2] end
end
-- Species an active club or dealer order still needs (bite panel ORDER tag), refreshed once a second.
local wanted={at=-1e9,set={}}
function T.wanted(key)
    local now=vh.ticks()
    if now-wanted.at>1000 then
        wanted={at=now,set={}}
        local ok,st=pcall(careerState)
        if ok and type(st)=="table" and st.orders and T.career then
            for _,track_ in ipairs(Career.TRACKS) do
                local okM,list=pcall(T.career.missing,T.career,st,track_)
                if okM and type(list)=="table" then
                    for _,m in ipairs(list) do wanted.set[m.key]=true end
                end
            end
        end
    end
    return key~=nil and wanted.set[key]==true
end
-- The game's Store prompt says Poach for an illegal keep: our own text label (ViceHook 0.16+).
local poachLabel
local function poach()
    if poachLabel==nil then
        poachLabel=0
        if vh.text_label and vh.joaat then
            local ok,set=pcall(vh.text_label,"LFC_POACH","Poach")
            if ok and set then poachLabel=vh.joaat("LFC_POACH") end
            local okS,store=pcall(vh.text_label_get or function() end,0x487E79D9)
            vh.log("Trip prompt labels: store",okS and tostring(store) or "?","poach",poachLabel~=0 and "set" or "unavailable")
        end
    end
    return poachLabel
end
-- Fishing Debug: a separate, opt-in ViceMenu page. Nothing here is reachable from the phone.
local debugPage,debugOn
local function debugBuild()
    if not debugPage then return end
    debugPage:clear()
    debugPage:info("Testing tools for the disposable trial. Not part of the player flow.")
    debugPage:toggle("Enable debug tools",debugOn==true,function(on)
        debugOn=on
        vh.log("Fishing Debug",on and "enabled" or "disabled")
        debugBuild()
    end)
    if not debugOn then return end
    local function act(label,fn)
        debugPage:action(label,function()
            local ok,err=pcall(fn)
            if not ok then vh.log("Fishing Debug failed",label,tostring(err)) end
            debugBuild()
        end)
    end
    act("Spawn "..fastModels[fastPick][2].." ahead",spawnFast)
    act("Switch quick boat to "..fastModels[fastPick%#fastModels+1][2],function() fastPick=fastPick%#fastModels+1 end)
    act(boat and "Recall empty Squalo to Isla" or "Borrow Squalo at Isla",moor)
    act("Large saltwater lure grant attempt (not a working unlock)",giveLure)
    act((sonar and "Hide" or "Show").." sonar fish pings",function()
        sonar=not sonar
        echoes,nextScan={},0
        vh.log("Trip sonar",tostring(sonar))
    end)
    act("Area marker style: "..({"Centre","Plain","Radar"})[look],function()
        look=look%#looks+1
        if areaTarget then track(areaTarget) end
    end)
    act("Track Isla pier",function() go("dock") end)
    if points.boat then act("Track Squalo",function() go("boat") end) end
end
function T.debug(parent)
    if not vh.page then return end
    if not debugPage then
        debugPage=vh.page("Fishing Debug")
        debugBuild()
    end
    -- ViceHook 0.18+ lists only a mod's first page under Lua mods: link it from the Club page, which
    -- main.lua rebuilds, so the link is added again after every rebuild.
    if parent and parent.link then parent:link("Fishing Debug",debugPage) end
    -- UI01: the theme switch on the player's Club page (main.lua rebuilds it, so the label follows).
    if parent and parent.action then
        parent:action("Theme: "..T.themeName.."  ·  switch to "..otherTheme(),function() T.setTheme(otherTheme()) end)
    end
end

-- Phone pages (card format, phone/sdk/lib.rs): every panel is a card that opens into its own page
-- with its actions. Club = legal track, Black market = dealer track.
local Info=assert(load(assert(vh.read_file("fishinfo.lua")),"=fishinfo.lua","t"))()
T.info=Info
local function short(key) local n=cat.fish[key] or "?"; return SHORT[n] or n end
-- Active orders for the Leonida bite panel: name, bonus and per-fish delivered counts. Once a second.
local orderSum={at=-1e9,list={}}
function T.orderSummary()
    local now=vh.ticks()
    if now-orderSum.at<1000 then return orderSum.list end
    orderSum={at=now,list={}}
    local ok,st=pcall(careerState)
    if not (ok and type(st)=="table" and st.orders and T.career) then return orderSum.list end
    for _,track_ in ipairs(Career.TRACKS) do
        local o=st.orders[track_]
        local r=o and o.recipe and T.career.recipes[o.recipe]
        if r then
            local fish={}
            for i,f in ipairs(r.fish) do
                local okN,n=pcall(short,f.key)
                fish[#fish+1]={name=okN and n or "?",have=(o.progress or {})[i] or 0,need=f.count or 1}
            end
            orderSum.list[#orderSum.list+1]={name=r.name,bonus=o.bonus or 0,market=track_=="dealer",fish=fish}
        end
    end
    return orderSum.list
end
-- The Dealer 9 counter's read-only Jobs tab (Leonida). Nil anywhere else. Jobs are accepted and
-- skipped on the phone.
local jobs={at=-1e9}
function T.jobs()
    if T.themeName~="Leonida" or T.saleTrack()~="dealer" then return nil end
    local now=vh.ticks()
    if jobs.view and now-jobs.at<1000 then return jobs.view end
    local ok,st=pcall(careerState)
    if not (ok and type(st)=="table" and st.orders and T.career) then return nil end
    local c=T.career
    local rank=Career.RANKS[T.rank()]
    local v={rank=rank.name,bid=rank.dealer,stages={}}
    for _,o in ipairs(T.orderSummary()) do if o.market then v.active=o end end
    local function orders(n) return n..(n==1 and " club order" or " club orders") end
    if not v.active then
        local owed,wait=c:clubOwed(st),st.orders.dealer["until"]-st.clock
        if not c:marketOpen(st) then v.state="Black market opens after "..orders(Career.MARKET_UNLOCK-c:clubDone(st))
        elseif owed>0 then v.state="Finish "..orders(owed).." first"
        elseif wait>0 then v.state=("Next job in %d:%02d"):format(wait//60000,wait//1000%60)
        else v.state="A job is waiting on your phone" end
    end
    local done=c:jobsDone(st)
    for stage,need in ipairs(Career.STAGES.dealer) do
        local names={}
        for _,r in ipairs(c.recipes.dealer) do if r.stage==stage then names[#names+1]=r.name end end
        v.stages[#v.stages+1]={stage=stage,names=table.concat(names,", "),left=math.max(0,need-done)}
    end
    jobs={at=now,view=v}
    return v
end
function T.sound(name)
    if vh.audio and vh.audio.play then pcall(vh.audio.play,name..".wav",{volume=0.55}) end
end
-- The phone's next step on the game's objective line for a few seconds when it changes.
local objective
function T.objective(text)
    if text==objective then return end
    objective=text
    if text and clear and vh.hud and vh.hud.objective then pcall(vh.hud.objective,text,12) end
end
-- Temporary game-map pins for one species (hotspot and spread spawn areas), three minutes of play.
local pins,pinsUntil={},nil
function T.clearPins()
    for _,id in ipairs(pins) do pcall(vh.marker_remove,id) end
    pins,pinsUntil={},nil
end
function T.showSpots(key)
    T.clearPins()
    if not vh.marker_add then return vh.notify("Map pins unavailable") end
    local named=vh.text_label and pcall(vh.text_label,"LFC_SPOT",short(key).." spot")
    for _,q in ipairs(T.spots(key,6)) do
        local id=vh.marker_add({x=q.x,y=q.y,z=q.z},"objective")
        if math.type(id)=="integer" and id~=0 then
            pins[#pins+1]=id
            if vh.marker_colour then pcall(vh.marker_colour,id,q.hot and "gold" or "pink") end
            if named and vh.marker_name then pcall(vh.marker_name,id,"LFC_SPOT") end
        end
    end
    pinsUntil=T.now()+180000
    vh.log("Trip map pins",key,#pins)
    vh.notify(#pins>0 and (#pins.." "..short(key).." spots on your map for 3 minutes. Pick one there.") or "No spots found yet")
end
function T.pinsDue() return pinsUntil and T.now()>=pinsUntil end
local function tierOf(key) return Info.TIERS[cat.fish[key]] or 1 end
local function clean(v) return (tostring(v):gsub("[\r\n|]"," ")) end
local function count(n)
    local s=tostring(math.floor(n))
    while true do
        local a,b=s:gsub("^(%d+)(%d%d%d)","%1,%2")
        s=a
        if b==0 then return s end
    end
end
local function needText(list)
    local out={}
    for _,f in ipairs(list) do out[#out+1]=(f.left or f.count).." "..short(f.key) end
    return table.concat(out,", ")
end
local function areaOf(key)
    for i,p in ipairs(points.areas) do if p.key==key then return i,p end end
end
-- "217 m S" or "1.4 km NE" from the player to a point.
local function heading(p)
    if not pos or not p then return nil end
    local deg=math.deg(math.atan(p.x-pos.x,p.y-pos.y))%360
    local dir=({"N","NE","E","SE","S","SW","W","NW"})[math.floor((deg+22.5)/45)%8+1]
    local d=distance(p)
    return (d>=1000 and ("%.1f km "):format(d/1000) or ("%.0f m "):format(d))..dir
end
-- Catch journal: when and where each landing happened, for the cooler and the log. No positions.
local journal
local DAYS={"Sun","Mon","Tue","Wed","Thu","Fri","Sat"}
local function journalRead()
    if journal then return journal end
    journal={}
    for line in (vh.read_file("trip-journal.txt") or ""):gmatch("[^\n]+") do
        local sess,land,key,oz,day,hm,place=line:match("^(%S+) (%d+) (%x+) (%d+) (%S+) (%S+) (.+)$")
        if sess then
            journal[#journal+1]={session=sess,landing=tonumber(land),key=key,oz=tonumber(oz),day=day,time=hm,place=place}
        end
    end
    return journal
end
local function placeName()
    if not pos then return "Unknown water" end
    local best,bd
    for _,n in ipairs({{points.home,"Home pier"},{points.shop,"Clubhouse"},{points.dealer9,"Dealer 9"},{points.dock,"Isla pier"}}) do
        if n[1] then
            local d=distance(n[1])
            if d<400 and (not bd or d<bd) then best,bd=n[2],d end
        end
    end
    if best then return best end
    for _,p in ipairs(points.areas) do
        local d=distance(p)
        if not bd or d<bd then best,bd=p.guide,d end
    end
    return best and (bd>800 and "Open water near "..best or best) or "Open water"
end
function T.journalAdd(key,oz,landing)
    local j=journalRead()
    for _,e in ipairs(j) do if e.session==session and e.landing==landing then return end end
    local h,m=tonumber((vh.native("CLOCK::GET_CLOCK_HOURS"))),tonumber((vh.native("CLOCK::GET_CLOCK_MINUTES")))
    local dow=tonumber((vh.native("CLOCK::GET_CLOCK_DAY_OF_WEEK")))
    j[#j+1]={session=session,landing=landing,key=key,oz=oz,day=DAYS[(dow or -1)+1] or "Day",
        time=h and ("%02d:%02d"):format(h,m or 0) or "--:--",place=placeName()}
    while #j>60 do table.remove(j,1) end
    local out={}
    for _,x in ipairs(j) do
        out[#out+1]=("%s %d %s %d %s %s %s"):format(x.session,x.landing,x.key,x.oz,x.day,x.time,clean(x.place))
    end
    vh.write_file("trip-journal.txt",table.concat(out,"\n").."\n")
end
local function journalFor(id)
    local sess,land=tostring(id):match("^(%S+):(%d+)$")
    local j=journalRead()
    for i=#j,1,-1 do
        if j[i].session==sess and j[i].landing==tonumber(land) then return j[i] end
    end
end
-- Club and black market terms for one species right now.
local function terms(key,st,level)
    local name=cat.fish[key]
    local club,market
    local endangered=T.career.prohibited[key]
    if endangered then club="Never: endangered"
    elseif T.career:tier(key)>math.max(1,level) then club="Needs "..Career.PERMITS[T.career:tier(key)].name
    else club=money(T.price(key,0,true,"club")).." + $2/lb" end
    if not T.career:marketOpen(st) then market="Locked"
    elseif endangered then market=money(T.price(key,0,false,"market")).." + $2/lb"
    elseif T.career:legalNow(st,key,level) then market="Only for its jobs"
    else market=money(T.price(key,0,false,"market")).." poached" end
    local tag=T.career:tagCost(key)
    local rule=endangered and "Endangered: poach only" or tag and ("Club keep needs a "..money(tag).." tag") or nil
    return club,market,rule,name
end
-- The lure strip under a fish: water (salt, fresh or candy) and the sizes that bite.
local function lureRow(lure)
    if not lure then return nil end
    if lure:match("^Candy") then return "%lure candy 0" end
    local water=lure:match("fresh") and "fresh" or "salt"
    local sizes={}
    for _,n in ipairs({{"Small",1},{"Medium",2},{"Large",3}}) do
        if lure:match("^"..n[1]) then sizes[#sizes+1]=n[2] end
    end
    if lure:match("^Small or large") then sizes={1} end
    return "%lure "..water.." "..(#sizes>0 and table.concat(sizes,",") or "0")
end
-- One fish page, shared by the cooler, the catalogue, orders and the catch log.
-- o: {catch=journal entry, oz=, legal=, order=, record={count,biggest,latest}}
-- spot(id, fn) registers a hidden phone action and returns its full id (main.lua button).
local function fishPage(add,key,o,st,level,spot)
    o=o or {}
    local name=cat.fish[key]
    add("%fish t"..tierOf(key).." "..(Info.SHAPES[name] or 0).." "..key)
    local lr=lureRow(cat.guide[key] and cat.guide[key].lure)
    if lr then add(lr) end
    local m=T.mapFor({key})
    if m then
        add("%map "..m)
        -- The full-screen map's selectable spots. Picking one marks it on the game map.
        if spot then
            for n,q in ipairs(T.spots(key,6)) do
                local h=heading(q)
                local id=spot("spot_"..key.."_"..n,function()
                    if q.hot then
                        local i=areaOf(key)
                        if i then go("area_"..i) end
                    else points.near={x=q.x,y=q.y,z=q.z}; go("near") end
                end)
                add("%spot "..id.."|"..(q.hot and "Club hotspot" or "Fishing spot")..(h and ("  ·  "..h) or "").."|"..q.cell)
            end
        end
    end
    local club,market,rule=terms(key,st,level)
    if o.oz and o.legal==nil and not o.catch then
        -- A fish on the line: its weight, then the species facts below.
        add("Weight|"..weight(o.oz))
    elseif o.oz then
        add("# THIS FISH")
        add("Weight|"..weight(o.oz))
        if o.catch then
            add("Caught|"..o.catch.day.." "..o.catch.time)
            add("Where|"..o.catch.place)
        end
        if o.legal~=nil then
            add("Kept as|"..(o.legal and "Licensed, for the club" or "Poached, black market"))
            add("Sells for|"..money(T.price(key,o.oz,o.legal,o.legal and "club" or "market")))
        end
        if o.order then add("Counts toward|"..o.order) end
        return
    end
    if o.oz then
        -- On the line: decide fast. No notes, no hotspot.
    elseif o.record then
        add("# YOUR RECORD")
        add("Landed|"..o.record.count..(o.record.count==1 and " fish" or " fish"))
        add("Personal best|"..weight(o.record.biggest))
        add("Most recent|"..weight(o.record.latest))
    else
        local about=Info.ABOUT[name]
        if about then add(about[1]); add(about[2]) end
    end
    local cells,total=T.cover(key)
    add("Difficulty|"..Info.TIER_NAMES[tierOf(key)]..(cells and ("  ·  "..count(cells).." of "..count(total).." sections") or ""))
    local i,p=areaOf(key)
    if p and not o.record and not o.oz then
        add("Hotspot|"..p.guide)
    end
    add("Club pays|"..club)
    add("Black market|"..market)
    -- The Endangered badge and "Poach only" face already say it for endangered fish.
    if rule and not o.record and not T.career.prohibited[key] then add("Rule|"..rule) end
end
-- Marker actions for one species: its club hotspot and the nearest spawn section.
local function fishMarks(button,key,label)
    local i,p=areaOf(key)
    if p then
        local id="area_"..i
        local h=heading(p)
        button(id,(areaTarget==id and "Marked: " or "Mark ")..(label or "hotspot")..(h and ("  ·  "..h) or ""),
            function() if areaTarget==id then go(nil) else go(id) end end,true)
    end
    if not label then
        button("pins_"..key,"Show spots on the game map",function() T.showSpots(key) end,true)
    end
    local near,d=T.nearest(key)
    if near and (not p or d<distance(p)-150) then
        button("near_"..key,"Nearest "..(label and short(key) or "spawn").."  ·  "..heading(near),function()
            local q=T.nearest(key)
            if q then points.near=q; go("near") end
        end,true)
    end
end

function T.phone(view,offer,minute,add,button,change,consume,payout)
    local s=view.state
    T.lastState=s
    local st=careerState()
    local rank=st.rankNow
    local R=Career.RANKS[rank]
    local cash=wallet()
    local held=math.min(s.pending,T.career:reserved(st))
    local market=T.career:marketOpen(st)
    local function act(op) return function() change(op) end end
    local function card(style,key,title,badge) add("*"..style.."|"..key.."|"..clean(title).."|"..clean(badge or "")) end
    -- Hidden action for a selectable map spot (main.lua registers it without a page button).
    local function spot(id,fn) return button(id,"",fn,true,true) end
    -- Sounds for a sale, a finished order and the black market opening (generated, see build.py).
    local last=s.receipts and s.receipts[#s.receipts]
    local lastDone=st.done[#st.done]
    local heard={receipt=last and last.id,done=lastDone and (lastDone.track..lastDone.serial) or "",market=market}
    if T.heard then
        if heard.done~=T.heard.done and heard.done~="" then T.sound("order")
        elseif heard.receipt~=T.heard.receipt and last and last.kind=="sell" then T.sound("sale") end
        if market and not T.heard.market then
            T.sound("market")
            vh.notify("Black market open: Dealer 9 buys endangered and poached fish")
        end
    end
    T.heard=heard
    local function face(a,b) add(":"..a..(b and ("|"..b) or "")) end
    local function off(label,reason) add("!|"..label.."|"..reason) end
    local function stylePoach(key) return T.career.prohibited[key] and "danger" or "market" end
    local function route(id,name)
        local h=heading(points[id])
        button("go_"..id,(target==id and "Following " or "Go to ")..name..(h and ("  ·  "..h) or ""),function() go(id) end,true)
    end
    local NAME={legal="Club order",dealer="Black market order"}
    local STYLE={legal="club",dealer="market"}
    local ROUTE={legal="shop",dealer="dealer9"}
    -- What each order needs and what the cooler already holds for it.
    local orders={}
    for _,track_ in ipairs(Career.TRACKS) do
        local o=st.orders[track_]
        local r=o.recipe and T.career.recipes[o.recipe]
        local entry={track=track_,o=o,r=r,missing=T.career:missing(st,track_)}
        if r then
            local have,need={},{}
            -- The dealer's job takes poached and legal fish; the club only legal ones.
            for _,e in ipairs(s.cooler) do
                if e.legal or track_=="dealer" then have[e.key]=(have[e.key] or 0)+1 end
            end
            for _,m in ipairs(entry.missing) do
                local left=math.max(0,m.left-(have[m.key] or 0))
                if left>0 then need[#need+1]={key=m.key,left=left} end
            end
            entry.need,entry.have=need,have
            local done=0
            for i=1,#r.fish do done=done+(o.progress[i] or 0) end
            entry.done,entry.total=done,T.career:total(r)
        else
            entry.offer,entry.why,entry.wait=T.career:offer(st,track_,T.ctx(s,st))
        end
        orders[track_]=entry
    end
    local legalValue,dealerValue,legalN,dealerN=0,0,0,0
    for _,e in ipairs(s.cooler) do
        if e.legal then legalValue=legalValue+T.price(e.key,e.oz,true,"club"); legalN=legalN+1
        else dealerValue=dealerValue+T.price(e.key,e.oz,false,"market"); dealerN=dealerN+1 end
    end
    local waiting=s.claim=="idle" and s.pending-held or 0
    local room=cash and math.max(0,20000-cash) or 0

    -- Home ---------------------------------------------------------------------------------
    add("%head "..(cash and money(cash) or "$?"))
    local base=T.mapBase()
    if base then add("%base "..base) end
    if offer then
        local mode,legalWhy,dealerWhy=keepMode(s,st,offer.key)
        local endangered=T.career.prohibited[offer.key]
        local function keep(legal,close)
            return function(request)
                consume()
                if not clear or not freeRoam() or not minute or vh.ticks()>=offer.untilTick then return end
                local id=offer.landing
                local ok=change{kind="practice",legal=legal,
                    catch={session=session,landing=id,key=offer.key,oz=offer.oz},
                    ctx={owner=s.owner,session=session,minute=minute,area={session=session,landing=id,permitted=true}}}
                if ok then
                    if close then vh.write_file("trip-close.txt",request) end
                    if not areaTarget or #s.cooler+1>=s.capacity then track(legal and "shop" or "dealer9") end
                    if close then vh.notify(legal and "Kept for the Clubhouse" or "Kept for the black market") end
                end
            end
        end
        -- Passes are permanent, so no expiry check here. Without a keep there is no Store prompt.
        local reason=#s.cooler>=s.capacity and "Cooler full"
            or s.level==0 and "No fishing pass"
            or not minute and "Clock unavailable"
            or not clear and "Free roam required"
            or not mode and (endangered and "Endangered: black market locked" or legalWhy or "Cannot keep it")
        local legalPrice,dealerPrice=T.price(offer.key,offer.oz,true,"club"),T.price(offer.key,offer.oz,false,"market")
        if not offer.quick then
            offer.quick=true
            T.journalAdd(offer.key,offer.oz,offer.landing)
            -- 0 Store (club), 4 Poach (black market, own label), 1 no prompt: release only.
            local lock=reason and 1 or mode=="poach" and 4 or 0
            local label=lock==4 and poach() or 0
            vh.write_file("trip-offer.txt",session.." "..offer.landing.." "..offer.untilTick.." "..lock.." "..label.."\n")
            vh.notify(reason and (reason.."  ·  B Release")
                or mode=="store" and ("Store for the club "..money(legalPrice).."  ·  B Release")
                or ((endangered and "Endangered" or legalWhy or "No licence")..": Poach for the black market "..money(dealerPrice).."  ·  B Release"))
            vh.log("Trip offer",offer.landing,offer.key,offer.oz,"lock",lock,"mode",mode or "-",legalPrice,dealerPrice,legalWhy or "-",dealerWhy or "-")
            quick={offer=offer,legal=keep(true,true),dealer=keep(false,true),reason=reason,untilTick=offer.untilTick,
                legalWhy=mode~="store" and (legalWhy or "Not licensed") or nil,
                dealerWhy=mode~="poach" and (dealerWhy or "Licensed: store it for the club") or nil}
        end
        card(mode=="poach" and (endangered and "danger" or "market") or "warn","catch",cat.fish[offer.key],weight(offer.oz))
        if reason then face(reason)
        else
            face("Use the game prompt within 90 s")
            face(mode=="store" and "Store  ·  Club" or "Poach  ·  Black market",money(mode=="store" and legalPrice or dealerPrice))
        end
        fishPage(add,offer.key,{oz=offer.oz},st,s.level)
        if reason then off("Keep it",reason)
        elseif mode=="store" then button("legal","Store for the club  ·  "..money(legalPrice),keep(true))
        else button("dealer","Poach for the black market  ·  "..money(dealerPrice),keep(false)) end
        button("release","Release it",function() consume(); vh.log("Trip release",offer.landing) end)
    end
    -- Next step.
    local nextStyle,nextTitle,nextBadge,nextLines,nextKeys,nextBuyer="club","Next step","",{},{},nil
    if #s.cooler>=s.capacity then
        nextStyle,nextBadge="warn","Cooler full"
        nextLines={"Sell before you fish on"}
        if legalN>0 then nextLines[#nextLines+1]="Clubhouse|"..money(legalValue).." for "..legalN end
        if dealerN>0 then nextLines[#nextLines+1]="Black market|"..money(dealerValue).." for "..dealerN end
        nextBuyer=legalN>0 and "shop" or "dealer9"
    else
        for _,track_ in ipairs(Career.TRACKS) do
            local e=orders[track_]
            if e.r and #nextLines==0 then
                nextStyle,nextBadge=STYLE[track_],e.done.." of "..e.total
                if #e.need>0 then
                    nextLines={"Catch "..needText(e.need),"For "..e.r.name.."  ·  +"..money(e.o.bonus)}
                    for _,n in ipairs(e.need) do nextKeys[#nextKeys+1]=n.key end
                else
                    nextLines={"Sell at the "..(track_=="legal" and "Clubhouse" or "black market"),"Completes "..e.r.name.."  ·  +"..money(e.o.bonus)}
                    nextBuyer=ROUTE[track_]
                end
            end
        end
        if #nextLines==0 and #s.cooler>0 then
            nextBadge=#s.cooler.." fish"
            nextLines={"Sell your catch"}
            if legalN>0 then nextLines[#nextLines+1]="Clubhouse|"..money(legalValue) end
            if dealerN>0 then nextLines[#nextLines+1]="Black market|"..money(dealerValue) end
            nextBuyer=legalN>0 and "shop" or "dealer9"
        elseif #nextLines==0 then
            local l=orders.legal.offer
            if l then
                nextLines={"Pick up a club order","New: "..l.name.."  ·  +"..money(T.career:bonus("legal",l,rank))}
            else
                nextLines={"Catch any fish and sell it","Parrotfish bite at the home pier"}
            end
        end
    end
    T.objective(nextLines[1] and (nextLines[1]:gsub("|.*","")))
    card(nextStyle,"next",nextTitle,nextBadge)
    for _,l in ipairs(nextLines) do
        local a,b=l:match("^(.-)|(.*)$")
        face(a or l,b)
    end
    local nm=#nextKeys>0 and T.mapFor(nextKeys)
    if nm then add("%map "..nm) end
    add("# WHAT TO DO")
    for _,l in ipairs(nextLines) do add(l) end
    for _,key in ipairs(nextKeys) do fishMarks(button,key,short(key)) end
    if nextBuyer then route(nextBuyer,nextBuyer=="shop" and "Clubhouse" or "black market") end
    -- Wallet.
    card("info","wallet","Wallet",cash and money(cash) or "$?")
    face("Cooler",#s.cooler.." of "..s.capacity.." fish")
    face("Rank",R.name)
    local saving=st.reserve[1]
    if saving then face("Saving for "..T.career:itemName(saving.item),money(math.min(s.pending,saving.cost)).." of "..money(saving.cost))
    elseif waiting>0 then face("Waiting to pay",money(waiting)..(room==0 and "  ·  wallet full" or "")) end
    add("# MONEY")
    add("Cash|"..(cash and money(cash) or "unknown"))
    add("Club sales pay|straight into your wallet")
    if saving then add("Saved so far|"..money(math.min(s.pending,saving.cost)).." of "..money(saving.cost)) end
    if waiting>0 then add("Waiting|"..money(waiting)) end
    if s.claim~="idle" then add("Paying now|one moment") end
    if waiting>0 then
        if room>0 then button("payout","Pay "..money(math.min(room,waiting)).." into wallet",payout)
        else off("Pay into wallet","Wallet full at $20,000") end
    end
    -- Map marker.
    local following=target=="shop" and "Clubhouse" or target=="dealer9" and "Black market" or target=="home" and "Home pier"
        or target=="near" and "Nearest water" or (target and target:match("^area_") and short(points[target].key))
        or target and "Marker" or "Off"
    card("info","marker","Map marker",following)
    face("Clubhouse",heading(points.shop) or "?")
    face("Black market",heading(points.dealer9) or "?")
    add("# PLACES")
    add("Clubhouse|"..(heading(points.shop) or "?"))
    add("Black market (Dealer 9)|"..(heading(points.dealer9) or "?"))
    add("Home pier|"..(heading(points.home) or "?"))
    route("shop","Clubhouse")
    route("dealer9","black market")
    route("home","home pier")
    if target then button("hide","Hide marker",function() go(nil) end,true) end
    -- UI01: one setting for the look of the phone, both counters and the fishing panels.
    card("gold","theme","Theme",T.themeName)
    face("Phone, counters and fishing panels")
    button("theme","Switch to "..otherTheme(),function() T.setTheme(otherTheme()) end,true)

    -- Orders --------------------------------------------------------------------------------
    add("@Orders")
    for _,track_ in ipairs(Career.TRACKS) do
        local e=orders[track_]
        local style,key=STYLE[track_],track_=="legal" and "club" or "market"
        local function fishRows(list,have)
            for _,f in ipairs(list) do
                local _,p=areaOf(f.key)
                local inCooler=have and have[f.key] or 0
                local where=p and (heading(p) and ("Hotspot "..heading(p)) or p.guide) or "No hotspot yet"
                add(f.count.." × "..short(f.key).."|"..(inCooler>0 and (inCooler.." in cooler") or where))
            end
        end
        if e.r then
            card(style,key,e.r.name,"+"..money(e.o.bonus))
            face(NAME[track_],e.done.." of "..e.total.." delivered")
            face("%bar "..e.done.." "..e.total)
            face(#e.need>0 and ("Catch "..needText(e.need)) or ("Ready: sell at the "..(track_=="legal" and "Clubhouse" or "black market")))
            local keys={}
            for _,n in ipairs(e.need) do keys[#keys+1]=n.key end
            local m=#keys>0 and T.mapFor(keys)
            if m then add("%map "..m) end
            add("Deliver to|"..(track_=="legal" and "Clubhouse" or "Dealer 9"))
            add("Bonus|+"..money(e.o.bonus).." on completion")
            if track_=="dealer" then add("Takes|endangered, poached or club fish") end
            add("# FISH")
            fishRows(e.r.fish,e.have)
            for _,n in ipairs(e.need) do fishMarks(button,n.key,short(n.key)) end
            route(ROUTE[track_],track_=="legal" and "Clubhouse" or "black market")
            button("drop_"..track_,"Abandon  ·  bonus lost, wait "..clockText(Career.REFUSE[track_]),act{kind="career",track=track_,recipe=e.r.id,op="abandon"})
        elseif e.offer then
            local bonus=T.career:bonus(track_,e.offer,rank)
            card(style,key,e.offer.name,"+"..money(bonus))
            face(NAME[track_],"New")
            face(needText(e.offer.fish))
            local keys={}
            for _,f in ipairs(e.offer.fish) do keys[#keys+1]=f.key end
            local m=T.mapFor(keys)
            if m then add("%map "..m) end
            add("Deliver to|"..(track_=="legal" and "Clubhouse" or "Dealer 9"))
            add("Bonus|+"..money(bonus).." on top of the sale")
            local nx=T.career:nextStage(st,track_)
            add("Better orders|"..(nx and (nx.." more completed") or "Top tier reached"))
            add("# FISH NEEDED")
            fishRows(e.offer.fish)
            button("take_"..track_,"Accept order",act{kind="career",track=track_,recipe=e.offer.id,op="accept"})
            -- One free skip per order; the next one refuses it and the track waits (career.lua).
            local free=T.career:freeSkip(st,track_)
            button("skip_"..track_,free and "Skip for another (free once)" or ("Refuse  ·  next offer in "..clockText(Career.REFUSE[track_])),
                act{kind="career",track=track_,recipe=e.offer.id,op="skip"})
            for _,f in ipairs(e.offer.fish) do fishMarks(button,f.key,short(f.key)) end
        elseif e.why=="locked" then
            local done=T.career:clubDone(st)
            card("lock",key,"Black market","Locked")
            face("Finish "..e.wait.." more club order"..(e.wait==1 and "" or "s").." to unlock")
            face("%bar "..done.." "..Career.MARKET_UNLOCK)
        elseif e.why=="owed" then
            card("lock",key,"Black market","Lying low")
            face("Finish "..e.wait.." club order"..(e.wait==1 and "" or "s").." for the next job")
            face("Poached fish still sell at Dealer 9")
        else
            card(style,key,track_=="legal" and "Club order" or "Black market","")
            if e.why=="cooldown" then
                face("Next order in "..clockText(e.wait))
                face(e.o.free==2 and "Order refused. Fish still sell meanwhile" or "Fish still sell as usual meanwhile")
                add("Next order|"..clockText(e.wait))
                add("The wait only counts while you play.")
            else
                face("No order fits your gear yet")
                add("Buy a permit or a lure for more orders.")
            end
        end
    end
    local nextRank=Career.RANKS[rank+1]
    card("gold","rank",R.name,"Rank "..rank.." of "..#Career.RANKS)
    if nextRank then
        face("%bar "..st.distinct.." "..nextRank.species)
        face(st.distinct.." species",(nextRank.species-st.distinct).." more for "..nextRank.name)
    else face(st.distinct.." species","Top rank") end
    add("# YOUR PERKS")
    add("Black market pays|"..R.dealer.."% for endangered fish")
    add("Poached ordinary fish|"..Career.FENCE.."% of club price")
    add("Wait between orders|"..(R.cool.legal>0 and clockText(R.cool.legal) or "none"))
    if nextRank then
        add("# NEXT: "..nextRank.name:upper())
        add("Needs|"..nextRank.species.." different species")
        add("Black market pays|"..nextRank.dealer.."% for endangered")
        add("Wait between orders|"..(nextRank.cool.legal>0 and clockText(nextRank.cool.legal) or "none"))
    end

    -- Cooler --------------------------------------------------------------------------------
    add("@Cooler")
    local wanted={}
    for _,track_ in ipairs(Career.TRACKS) do
        local e=orders[track_]
        for _,m in ipairs(e.missing) do wanted[(track_=="legal" and "L" or "D")..m.key]={left=m.left,name=e.r and e.r.name} end
    end
    local function wantedFor(e)
        local w=wanted[(e.legal and "L" or "D")..e.key]
        if e.legal and not (w and w.left>0) then w=wanted["D"..e.key] end
        if w and w.left>0 then w.left=w.left-1; return w.name end
    end
    card("info","cooler","Cooler",#s.cooler.." of "..s.capacity)
    face("%bar "..#s.cooler.." "..s.capacity)
    face("Clubhouse",money(legalValue).."  ·  "..legalN.." fish")
    if market or dealerN>0 then face("Black market",money(dealerValue).."  ·  "..dealerN.." fish") end
    add("# SELL")
    add("Clubhouse|"..money(legalValue).." for "..legalN.." fish")
    add("Black market|"..money(dealerValue).." for "..dealerN.." fish")
    add("Payment goes straight to your wallet.")
    route("shop","Clubhouse")
    if market or dealerN>0 then route("dealer9","black market") end
    for _,e in ipairs(s.cooler) do
        local order=wantedFor(e)
        card(e.legal and "club" or stylePoach(e.key),e.id,short(e.key),money(T.price(e.key,e.oz,e.legal,e.legal and "club" or "market")))
        face(weight(e.oz),order and ("For "..order) or (e.legal and "Clubhouse" or "Black market"))
        fishPage(add,e.key,{catch=journalFor(e.id),oz=e.oz,legal=e.legal,order=order},st,s.level,spot)
        route(e.legal and "shop" or "dealer9",e.legal and "Clubhouse" or "black market")
        -- Two presses: frees the slot, pays nothing and gives no tag back.
        button("toss_"..e.id,"Throw out this fish",act{kind="discard",id=e.id})
    end
    if #s.cooler==0 then
        card("info","empty","Nothing aboard","")
        face("Catch a fish, then keep it with A")
    end

    -- Licence -------------------------------------------------------------------------------
    add("@Licence")
    local function offerItem(item,label)
        for _,r in ipairs(st.reserve) do
            if r.item==item then
                button("cancel_"..item,"Stop saving for "..label,act{kind="career",item=item,op="cancel"})
                return true
            end
        end
        local cost,why=T.career:cost(st,item,T.ctx(s,st))
        if not cost then return false,why end
        local what=item:match("^tag:") and label or "it"
        button("buy_"..item,(s.pending>=cost and "Buy " or "Save for ")..what.."  ·  "..money(cost),act{kind="career",item=item,op="reserve"})
        return true
    end
    local function wrap(words,width)
        local lines,line={},""
        for _,w in ipairs(words) do
            if #line>0 and #line+#w+2>width then lines[#lines+1]=line; line=w
            else line=#line>0 and (line..", "..w) or w end
        end
        if #line>0 then lines[#lines+1]=line end
        return lines
    end
    for i,p in ipairs(Career.PERMITS) do
        local owned=s.level>=i
        local reserved
        for _,r in ipairs(st.reserve) do if r.item=="permit"..i then reserved=r end end
        local unlocks={}
        for key,name in pairs(cat.fish) do
            if cat.guide[key] and T.career:tier(key)==i and not T.career.prohibited[key] then unlocks[#unlocks+1]=SHORT[name] or name end
        end
        table.sort(unlocks)
        card("pass"..i,"permit"..i,p.name,owned and "OWNED" or reserved and "SAVING" or i>s.level+1 and "LOCKED" or money(p.cost))
        face("Club keeps tier "..i.." fish  ·  "..#unlocks.." species")
        if reserved then face("%bar "..math.min(s.pending,reserved.cost).." "..reserved.cost)
        elseif not owned and i>s.level+1 then face("Needs "..Career.PERMITS[i-1].name.." first")
        elseif owned then face(i==1 and "Free with club membership" or "Yours for good")
        else face("Permanent  ·  paid from sales") end
        add("# UNLOCKS FOR THE CLUB")
        for n,l in ipairs(wrap(unlocks,38)) do if n<=3 then add(l) end end
        add("Price|"..(p.cost>0 and money(p.cost) or "Free"))
        add("Lasts|Permanent")
        if reserved then add("Saved so far|"..money(math.min(s.pending,reserved.cost)).." of "..money(reserved.cost)) end
        if owned then add("Status|Owned")
        elseif i>s.level+1 then off("Buy "..p.name,"Needs "..Career.PERMITS[i-1].name)
        else
            add("How it works|Sales fill it first, then pay you")
            offerItem("permit"..i,p.name)
        end
    end
    local prot={}
    for key in pairs(T.career.protected) do prot[#prot+1]=key end
    table.sort(prot,function(a,b) return cat.fish[a]<cat.fish[b] end)
    local tagsHeld=0
    for _,key in ipairs(prot) do tagsHeld=tagsHeld+(st.tags[key] or 0) end
    card("gold","tags","Harvest tags",tagsHeld.." held")
    face("One tag per protected fish kept for the club")
    add("# PROTECTED FISH")
    for _,key in ipairs(prot) do
        local n=st.tags[key] or 0
        add(short(key).."|"..money(T.career:tagCost(key))..(n>0 and ("  ·  "..n.." held") or ""))
    end
    for _,key in ipairs(prot) do
        if T.career:catchable(key,T.lures()) then
            local ok,why=offerItem("tag:"..key,short(key).." tag")
            if not ok then off(short(key).." tag",why or "Not available") end
        else off(short(key).." tag","Needs "..(cat.guide[key] and cat.guide[key].lure or "lure")) end
    end
    local banned={}
    for key in pairs(T.career.prohibited) do banned[#banned+1]=short(key) end
    table.sort(banned)
    card(market and "danger" or "lock","banned","Endangered",#banned.." fish")
    face(table.concat(banned,", "))
    if market then
        add("Never legal to keep. Poach them for Dealer 9.")
        add("Fish you have no licence for can be poached too.")
        for _,n in ipairs(banned) do add(n.."|Poach only") end
    else face("Black market locked") end

    -- Catalogue -----------------------------------------------------------------------------
    add("@Catalogue")
    local lures=T.lures()
    local list={}
    for key,name in pairs(cat.fish) do
        list[#list+1]={key=key,name=name,tier=tierOf(key),open=cat.guide[key]~=nil and T.career:catchable(key,lures)}
    end
    table.sort(list,function(a,b)
        if a.open~=b.open then return a.open end
        if a.tier~=b.tier then return a.tier<b.tier end
        return a.name<b.name
    end)
    for _,f in ipairs(list) do
        local g=cat.guide[f.key]
        if f.open then
            local endangered=T.career.prohibited[f.key]
            card(endangered and "danger" or "t"..f.tier,f.key,f.name,endangered and "Endangered" or Info.TIER_NAMES[f.tier])
            local club=terms(f.key,st,s.level)
            if endangered then face(g.lure,"Poach only")
            else face(g.lure,club:match("^%$") and ("Club "..club:match("^(%$[%d,]+)")) or club) end
            fishPage(add,f.key,nil,st,s.level,spot)
            fishMarks(button,f.key)
        else
            card("lock",f.key,f.name,Info.TIER_NAMES[f.tier])
            face(g and ("Needs "..g.lure.." lure") or "Not in the club guide yet")
        end
    end
end
-- The Catch Log tile in card format: every species landed, then the latest catches.
function T.logbook(records,level)
    if not T.career then return nil end
    local st=careerState()
    local out={}
    local function add(l) out[#out+1]=l end
    local keys={}
    for key in pairs(records) do if cat.fish[key] then keys[#keys+1]=key end end
    table.sort(keys,function(a,b) return cat.fish[a]<cat.fish[b] end)
    local total=0
    for _ in pairs(cat.fish) do total=total+1 end
    add("@Species")
    add("%head "..#keys.." of "..total)
    local base=T.mapBase()
    if base then add("%base "..base) end
    if #keys==0 then
        add("*info|none|No catches yet|")
        add(":Land a fish to start your log")
    end
    for _,key in ipairs(keys) do
        local r=records[key]
        add("*t"..tierOf(key).."|"..key.."|"..clean(cat.fish[key]).."|"..weight(r.biggest))
        add(":"..Info.TIER_NAMES[tierOf(key)].."|"..r.count.." landed")
        fishPage(add,key,{record=r},st,math.max(1,level or 1))
    end
    add("@Recent")
    local j=journalRead()
    if #j==0 then
        add("*info|none|Nothing logged yet|")
        add(":Catches appear here with time and place")
    end
    for i=#j,math.max(1,#j-11),-1 do
        local e=j[i]
        if cat.fish[e.key] then
            add("*t"..tierOf(e.key).."|"..e.session.."-"..e.landing.."|"..clean(short(e.key)).."|"..weight(e.oz))
            add(":"..e.day.." "..e.time.."|"..clean(e.place))
            fishPage(add,e.key,{catch=e,oz=e.oz},st,math.max(1,level or 1))
        end
    end
    return table.concat(out,"\n").."\n"
end
vh.club_supplier=points.shop
vh.club_fixture=true
vh.club_trip=T
-- ViceHook 0.16+: give the game back what the trip changed (the native area circle is not in
-- ViceHook's marker list, so a reload would leave it on the map).
if vh.on_unload then
    vh.on_unload(function()
        removeArea()
        if T.clearPins then T.clearPins() end
        if vh.hud and vh.hud.objective_clear then pcall(vh.hud.objective_clear) end
    end)
end
