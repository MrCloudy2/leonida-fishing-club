-- Only prepended by the disposable builder. No production evidence provider or stow.
local points=...
assert((vh.read_file("shop-anchor.txt") or ""):match("^anchor v1 loop1 "))
assert((vh.read_file("club.txt") or ""):match("^[^\n]+\n[^\n]+\nidle\n"))
local T={cost=75}
local session=tostring(vh.session())
local cat,site,pos,boat
local target="home"
local lastPos,marker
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
local function track(id)
    target=id
    marker=nil
    vh.log("Trip track",id or "hidden")
end
function T.markers()
    if not target then return {} end
    local p=points[target]
    if not marker or (p.x-marker.x)^2+(p.y-marker.y)^2>400 then marker=p end
    return {{id=target,position=marker}}
end
function T.configure(c)
    cat=c
    cat.trip=T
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
-- The checkpoint already moors a fishing boat with a usable rod at home.
-- Never move a story vehicle. Only a trial spawn may be recalled at Isla.
local model=0xC82C4ABAAC7897A2 -- Bombora S23 CCS
local spawned=false
local function moor()
    local dock=points.dock
    if not clear or not pos or distance(dock)>85 or not freeRoam() then return vh.notify("Return to the starting pier") end
    local buf=vh.buffer(32)
    buf:set_f32(0,-999)
    if not vh.native("WATER::GET_WATER_HEIGHT_NO_WAVES",dock,buf) or
        not (math.abs(buf:f32(0)-dock.z)<2) then return vh.log("Trip water check failed") end
    if boat and vh.native("ENTITY::DOES_ENTITY_EXIST",boat) then
        if not spawned or vh.model_key(boat)~=model then return end
        for seat=-1,6 do
            if vh.native("VEHICLE::GET_PED_IN_VEHICLE_SEAT",boat,seat) then return vh.notify("Boat occupied") end
        end
        vh.native("ENTITY::SET_ENTITY_COORDS",boat,dock,false,false,false,false,0.0)
    else
        boat=vh.spawn_vehicle(model,dock,0.0)
        spawned=boat~=nil
    end
    vh.log("Trip loaner",tostring(boat),buf:f32(0))
    if boat then
        points.boat=vh.native("ENTITY::GET_ENTITY_COORDS",boat,true)
        track("boat")
    end
end
local nextUpdate,lastFlow,nextFlow=0,nil,0
function T.poll()
    if vh.ticks()>=nextFlow then
        clear=freeRoam()
        nextFlow=vh.ticks()+5000
    end
    if lastFlow~=clear then vh.log("Trip free roam",tostring(clear)); lastFlow=clear end
    local ped=vh.native("PLAYER::PLAYER_PED_ID")
    pos=ped and vh.native("ENTITY::GET_ENTITY_COORDS",ped,true)
    if not pos or (pos.x==0 and pos.y==0) then return end
    if not boat and clear and vh.native("PED::IS_PED_IN_ANY_VEHICLE",ped,false,false,false) then
        local current=vh.native("PED::GET_VEHICLE_PED_IS_USING",ped,false)
        if current and vh.model_key(current)==model then
            boat=current
            spawned=false
            vh.log("Trip Bombora aboard")
            if target=="home" then track("boat") end
        end
    end
    if boat and vh.native("ENTITY::DOES_ENTITY_EXIST",boat) and vh.model_key(boat)==model then
        points.boat=vh.native("ENTITY::GET_ENTITY_COORDS",boat,true)
    else
        boat,points.boat=nil,nil
        if target=="boat" then track("home") end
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
function T.phone(view,offer,minute,add,button,change,consume)
    local s=view.state
    local paid=T.owned(view.club)
    add("# PRACTICE   $"..s.pending.."   /   "..#s.cooler.." of 6")
    if offer then
        add("# SIMULATED KEEP / "..cat.fish[offer.key])
        add("Release in game first")
        button("release","Release / no stock",function() consume(); vh.log("Trip release",offer.landing) end)
        local function keep(legal)
            return function()
                consume()
                if not clear or not freeRoam() or not minute or vh.ticks()>=offer.untilTick then return end
                local id=offer.landing
                change{kind="practice",legal=legal,
                    catch={session=session,landing=id,key=offer.key,oz=offer.oz},
                    ctx={owner=s.owner,session=session,minute=minute,area={session=session,landing=id,permitted=true}}}
            end
        end
        if #s.cooler<6 and clear and minute and minute<s.expiry then
            button("legal","Legal keep / $85 net",keep(true))
            button("dealer","Off-book keep / $306",keep(false))
        else add("Full or permission unavailable") end
    end
    local function route(id,name)
        button(id,(target==id and "> " or "")..name..nav(id),function() track(id) end)
    end
    if not offer then
        add("LB / Equipment / cycle RT")
        add("No rod? Track Home pier")
        add("Release, then choose here")
        add("Right for navigation")
    end
    add("Starter pass / all fish")
    add("Sport tax / $340 gross")
    add("Legal $85 / dealer $306")
    add("@Navigate")
    add("# DIRECT BEARING / NO GPS")
    route("free","Parrotfish")
    route("shop","1 Clubhouse")
    route("dealer9","9 Dealer")
    route("home","Home pier")
    if points.boat then route("boat","Bombora") end
    route("dock","Isla pier")
    if target then button("hide","Hide marker",function() track(nil) end) end
    if pos and distance(points.dock)<85 and (not boat or spawned) then
        button("recover",boat and "Recall empty loaner" or "Borrow boat / no rod",function()
            local ok,err=pcall(moor)
            if not ok then vh.log("Loaner unavailable",tostring(err)) end
        end)
    end
    add("@Leads")
    add("# SMALL SALTWATER")
    add("Trial tax on all fish / $340 gross")
    add("Legal $85 net / dealer $306")
    add("Gambit Bay / free Parrotfish lead")
    if paid then route("paid","Mackerel")
    elseif s.pending>=T.cost then
        button("buy","Buy Mackerel lead / $"..T.cost,function() change{kind="lead"} end)
    else add("Mackerel lead / $"..T.cost) end
    add("@Stock")
    add("# SALES  $"..(s.pending+(paid and T.cost or 0)))
    for i=#s.receipts,math.max(1,#s.receipts-2),-1 do
        local r=s.receipts[i]
        add("Sale "..r.id:match("(%d+)$").."  +"..r.credit.."  /  "..#r.items.." fish")
    end
    for _,e in ipairs(s.cooler) do add((e.legal and "Legal " or "Off-book ")..cat.fish[e.key]) end

end
vh.club_supplier=points.shop
vh.club_fixture=true
vh.club_trip=T
