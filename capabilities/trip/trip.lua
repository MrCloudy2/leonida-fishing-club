-- Only prepended by the disposable builder. No production evidence provider or stow.
local points=...
assert((vh.read_file("shop-anchor.txt") or ""):match("^anchor v1 loop1 "))
assert((vh.read_file("club.txt") or ""):match("^[^\n]+\n[^\n]+\nidle\n"))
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
function T.markers()
    local wanted={}
    if target and target~=areaTarget then
        local p=points[target]
        if not marker or (p.x-marker.x)^2+(p.y-marker.y)^2>400 then marker=p end
        wanted[1]={id=target,position=marker}
    end
    if sonar and clear then
        for i=1,math.min(3,#echoes) do
            wanted[#wanted+1]={id="fish"..i,position=echoes[i],style="fishing"}
        end
    end
    return wanted
end
-- Game challenge targets in whole ounces. The premium is a Club trial rule.
local targets={["Stoplight Parrotfish"]=32,["Channel Catfish"]=98,
    ["Atlantic Spadefish"]=96,Permit=322,Cobia=337}
function T.price(key,oz,legal)
    local base=legal and 85 or 306
    if #points.areas==0 then return base end
    local threshold=targets[cat.fish[key]]
    return base+oz//16+(threshold and oz>threshold and 25 or 0)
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
    for _,g in pairs(cat.guide) do g.tier=1; g.price=85 end
end
function T.buyer(id)
    if site==id then return end
    site=id
    for _,g in pairs(cat.guide) do g.price=id=="port_gellhorn" and 306 or 85 end
end
function T.accept(e)
    return not e.id:match("^legacy:") and
        ((site=="key_lento" and e.legal) or (site=="port_gellhorn" and not e.legal))
end
function T.owned(lines)
    for _,line in ipairs(lines) do if line=="trip lead "..T.cost then return true end end
end
function T.copyLead(view,lines)
    if view and T.owned(view.club) then lines[#lines+1]="trip lead "..T.cost end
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
local attempted=false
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
local nextUpdate,lastFlow,nextFlow=0,nil,0
local nextScan=0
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
    if not attempted and clear and distance(points.dock)<65 and distance(points.dock)>9 then
        attempted=true
        local ok,err=pcall(moor)
        if not ok then vh.log("Loaner unavailable",tostring(err)) end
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
    if blocked or not clear or q.reason then return vh.notify(q.reason or "Free roam required") end
    quick=nil
    local commit=legal=="1" and q.legal or q.dealer
    return function() commit(input) end
end
function T.phone(view,offer,minute,add,button,change,consume)
    local s=view.state
    local paid=T.owned(view.club)
    add("# PRACTICE   $"..s.pending.."   /   "..#s.cooler.." of 6")
    if offer then
        add("# SIMULATED KEEP / "..cat.fish[offer.key])
        add("Release in game first")
        button("release","Release / no stock",function() consume(); vh.log("Trip release",offer.landing) end)
        local function keep(legal,close)
            return function(request)
                consume()
                if not clear or not freeRoam() or not minute or vh.ticks()>=offer.untilTick then return end
                local id=offer.landing
                local ok=change{kind="practice",legal=legal,
                    catch={session=session,landing=id,key=offer.key,oz=offer.oz},
                    ctx={owner=s.owner,session=session,minute=minute,area={session=session,landing=id,permitted=true}}}
                if ok then
                    if close then
                        vh.write_file("trip-close.txt",request)
                    end
                    if not areaTarget or #s.cooler+1>=s.capacity then track(legal and "shop" or "dealer9") end
                    if close then vh.notify(legal and "Stored in Club cooler" or "Stored off-book") end
                end
            end
        end
        local reason=#s.cooler>=s.capacity and "Cooler full"
            or s.level==0 and "No fishing licence"
            or not minute and "Clock unavailable"
            or minute>=s.expiry and "Licence expired"
            or not clear and "Free roam required"
        if not offer.quick then
            offer.quick=true
            vh.write_file("trip-offer.txt",session.." "..offer.landing.." "..offer.untilTick.." "..(reason and "1" or "0").."\n")
            vh.notify(reason or "A Store   /   X Off-book   /   B Release")
            quick={offer=offer,legal=keep(true,true),dealer=keep(false,true),
                reason=reason,untilTick=offer.untilTick}
        end
        if not reason then
            button("legal","Legal keep / $"..T.price(offer.key,offer.oz,true),keep(true))
            button("dealer","Off-book keep / $"..T.price(offer.key,offer.oz,false),keep(false))
        else add(reason) end
    end
    local function route(id,name)
        button(id,(target==id and "> " or "")..name..nav(id),function() track(id) end)
    end
    if not offer then
        add("LB / Equipment 3 of 3 / RT")
        add("No rod? Track Home pier")
        add("A Store / X Off-book")
        add("Right for navigation")
    end
    add("Starter pass / all fish")
    add("Sport tax / $340 gross")
    add("From $85 / dealer $306")
    add("@Navigate")
    add("# DIRECT BEARING / NO GPS")
    route("free","Parrotfish")
    route("shop","1 Clubhouse")
    route("dealer9","9 Dealer")
    route("home","Home pier")
    if points.boat then route("boat","Squalo") end
    route("dock","Isla pier")
    if target then button("hide","Hide marker",function() track(nil) end) end
    if pos and distance(points.dock)<85 then
        button("recover",boat and "Recall empty loaner" or "Borrow Squalo",function()
            local ok,err=pcall(moor)
            if not ok then vh.log("Loaner unavailable",tostring(err)) end
        end)
    end
    if #points.areas>0 then add("@Catalogue") end
    for i,p in ipairs(points.areas) do
        local id="area_"..i
        add(">"..cat.fish[p.key])
        add("# LURE")
        add(p.lure)
        add("# FISHING HOTSPOT")
        add(p.guide)
        add(("%.0f m radius"):format(p.radius)..nav(id))
        add("# NET CLUB CREDIT")
        add("$85 / $306 + $1 per lb")
        local limit=targets[cat.fish[p.key]]
        add(limit and ("+$25 over %d lb %d oz"):format(limit//16,limit%16) or "Club / dealer")
        button(id,areaTarget==id and "Clear area" or "Mark location",function()
            if areaTarget==id then track(nil) else track(id) end
        end)
    end
    -- Old trials retain paid entitlements. All areas are free in the open catalogue.
    if #points.areas==0 then
        add("@Leads")
        if paid then route("paid","Mackerel")
        elseif s.pending>=T.cost then button("buy","Buy Mackerel lead / $"..T.cost,function() change{kind="lead"} end) end
    end
    add("@Stock")
    add("# SALES  $"..(s.pending+(paid and T.cost or 0)))
    for i=#s.receipts,math.max(1,#s.receipts-2),-1 do
        local r=s.receipts[i]
        add("Sale "..r.id:match("(%d+)$").."  +"..r.credit.."  /  "..#r.items.." fish")
    end
    for _,e in ipairs(s.cooler) do add((e.legal and "Legal " or "Off-book ")..cat.fish[e.key]) end
    if vh.read_file("trip.on") then
        add("@Sonar")
        add("# NATIVE MAP")
        button("look","Area style / "..({"Centre","Plain","Radar"})[look],function()
            look=look%#looks+1
            if areaTarget then track(areaTarget) end
        end)
        add("# NEARBY FISH / 80 m")
        add("Up to 3 fishing pings")
        add("Only recent sightings")
        add("Unseen fish may still bite")
        button("scan",sonar and "Hide fish pings" or "Show fish pings",function()
            sonar=not sonar
            echoes,nextScan={},0
            vh.log("Trip sonar",tostring(sonar))
        end)
    end

end
vh.club_supplier=points.shop
vh.club_fixture=true
vh.club_trip=T
