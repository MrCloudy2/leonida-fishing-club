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
-- Relative to the player's forward direction (game heading is radians CCW from north).
local labels={shop="1 Clubhouse",dealer9="9 Dealer",home="Home pier",dock="Isla pier",
    boat="Squalo",free="Parrotfish",paid="Mackerel"}
local heading
local sonar=false
local echoes,nextScan={},0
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
local function radar()
    if not sonar or not pos or not heading then return end
    local draw=vh.draw
    local white,mint=0xffffffff,0x70efd3ff
    draw.rect(0.027,0.294,0.184,0.344,0x10202def)
    draw.text("SONAR    /    80 m",0.041,0.305,0.021,mint,0,3)
    draw.rect(0.063,0.338,0.112,0.20,0x204657ff)
    draw.rect(0.119,0.338,0.0007,0.2,0x598294ff)
    draw.rect(0.063,0.438,0.112,0.001,0x598294ff)
    draw.poly({0.119,0.428,0.115,0.444,0.123,0.444},white)
    if #echoes==0 then draw.text("No recent sightings",0.041,0.557,0.019,white,0,3) end
    for i,p in ipairs(echoes) do
        local a=math.atan(p.x-pos.x,p.y-pos.y)+heading
        local d=distance(p)
        if d<=80 then
            draw.rect(0.117+0.00065*d*math.sin(a),0.435-0.00115*d*math.cos(a),0.004,0.007,mint)
            if i<=3 then
                draw.text(("%.0fm   %s"):format(d,p.name),0.039,0.523+0.026*i,0.017,white,0,3)
            end
        end
    end
end
function T.draw()
    radar()
    local p=points[target]
    if not p or not pos or not heading or not vh.draw then return end
    local d=distance(p)
    local inside=points.radii[target] and d<=points.radii[target]
    if not inside and d<5 then return end
    local a=math.atan(p.x-pos.x,p.y-pos.y)+heading
    local x,y=math.sin(a),-math.cos(a)
    local mint=0x70efd3ff
    vh.draw.rect(0.407,0.049,0.186,0.047,0x10202def)
    if not inside then
        local function tip(f,r)
            return 0.425+(f*x-r*y)*9/16,0.0725+f*y+r*x
        end
        local ax,ay=tip(0.016,0)
        local bx,by=tip(-0.012,0.011)
        local cx,cy=tip(-0.012,-0.011)
        vh.draw.poly({ax,ay,bx,by,cx,cy},mint)
    end
    vh.draw.text(inside and "Small Saltwater" or labels[target],0.443,0.060,0.021,0xffffffff,0,3)
    vh.draw.text(inside and "CAST" or ("%.0f m"):format(d),0.584,0.060,0.021,mint,2,3)
end
function T.poll()
    if vh.ticks()>=nextFlow then
        clear=freeRoam()
        nextFlow=vh.ticks()+5000
    end
    if lastFlow~=clear then vh.log("Trip free roam",tostring(clear)); lastFlow=clear end
    local ped=vh.native("PLAYER::PLAYER_PED_ID")
    heading=ped and vh.native("ENTITY::GET_ENTITY_HEADING",ped)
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
local quick,notice
function T.choice(offer,blocked)
    local q=quick
    local now=vh.ticks()
    if not q or q.offer~=offer or now>=q.untilTick then
        quick=nil
        if notice and now<notice.untilTick then
            vh.draw.rect(0.35,0.12,0.30,0.046,0x10202def)
            vh.draw.text(notice.text,0.50,0.13,0.022,0x70efd3ff,1,3)
        end
        return
    end
    local pad=vh.pad()
    if blocked or not pad or pad.start or pad.back or pad.up or pad.b or not clear then
        quick=nil
        return
    end
    local draw=vh.draw
    draw.rect(0.635,0.59,0.325,0.165,0x10202df5)
    draw.text("CLUB   /   SIMULATED KEEP",0.653,0.605,0.021,0x70efd3ff,0,3)
    draw.text("B   Release    /    No quest active",0.653,0.714,0.019,0xc0d4ddff,0,3)
    if q.reason then
        draw.text("Keep locked   /   "..q.reason,0.653,0.65,0.022,0xffd26fff,0,3)
        return
    end
    draw.text("Hold D-pad Left     Legal     +$85",0.653,0.642,0.022,0xffffffff,0,3)
    draw.text("Hold D-pad Right   Off-book     +$306",0.653,0.675,0.022,0xffffffff,0,3)
    if not pad.left and not pad.right then q.ready=true; q.side=nil; return end
    if not q.ready or pad.left and pad.right or pad.down or pad.a then q.ready=false; q.side=nil; return end
    local side=pad.left and "legal" or "dealer"
    if side~=q.side then q.side,q.start=side,now end
    local progress=math.min(1,(now-q.start)/700)
    if progress>0 then draw.rect(0.635,0.751,0.325*progress,0.004,0x70efd3ff) end
    if progress>=1 then
        quick=nil
        return q[side]
    end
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
            return function()
                consume()
                if not clear or not freeRoam() or not minute or vh.ticks()>=offer.untilTick then return end
                local id=offer.landing
                local ok=change{kind="practice",legal=legal,
                    catch={session=session,landing=id,key=offer.key,oz=offer.oz},
                    ctx={owner=s.owner,session=session,minute=minute,area={session=session,landing=id,permitted=true}}}
                if ok then
                    if close then
                        vh.write_file("trip-close.txt",session.." "..id.." "..vh.ticks().."\n")
                    end
                    if target=="free" or target=="paid" then track(legal and "shop" or "dealer9") end
                    notice={text=(legal and "Legal" or "Off-book").." practice keep saved",untilTick=vh.ticks()+4000}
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
            quick={offer=offer,legal=keep(true,true),dealer=keep(false,true),
                reason=reason,untilTick=offer.untilTick}
        end
        if not reason then
            button("legal","Legal keep / $85 net",keep(true))
            button("dealer","Off-book keep / $306",keep(false))
        else add(reason) end
    end
    local function route(id,name)
        button(id,(target==id and "> " or "")..name..nav(id),function() track(id) end)
    end
    if not offer then
        add("LB / Equipment 3 of 3 / RT")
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
    if points.boat then route("boat","Squalo") end
    route("dock","Isla pier")
    if target then button("hide","Hide marker",function() track(nil) end) end
    if pos and distance(points.dock)<85 then
        button("recover",boat and "Recall empty loaner" or "Borrow Squalo",function()
            local ok,err=pcall(moor)
            if not ok then vh.log("Loaner unavailable",tostring(err)) end
        end)
    end
    add("@Leads")
    add("# SMALL SALTWATER")
    add("Trial tax on all fish / $340 gross")
    add("Legal $85 net / dealer $306")
    add("Parrotfish / Gambit Bay")
    add("Also caught at Home pier")
    add("Trophy areas may hold bigger fish")
    add("Other species can bite here")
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
    if vh.read_file("trip.on") then
        add("@Sonar")
        add("# NEARBY FISH / 80 m")
        add("Up is straight ahead")
        add("Only recent sightings")
        add("Unseen fish may still bite")
        button("scan",sonar and "Hide sonar" or "Show sonar",function()
            sonar=not sonar
            echoes,nextScan={},0
            vh.log("Trip sonar",tostring(sonar))
        end)
    end

end
vh.club_supplier=points.shop
vh.club_fixture=true
vh.club_trip=T
