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
-- Cash prices. Keep in step with capabilities/trip/balance.py (MULT, PER_LB, DEALER, TROPHY).
-- Guide prices rank the species from $10 to $150. A sale pays guide x 6, $2 per whole pound,
-- a quarter of the base above the game's challenge weight, and the dealer 25% more off-book.
T.base={}
T.cash=#points.areas>0   -- open catalogue: every sale is paid into story cash
local MULT,PER_LB=6,2
function T.listed(key)
    return (T.base[key] or 0)*MULT
end
function T.price(key,oz,legal)
    if #points.areas==0 then return legal and 85 or 306 end
    local list=T.listed(key)
    local threshold=targets[cat.fish[key]]
    local cash=list+(oz//16)*PER_LB+(threshold and oz>threshold and (list+2)//4 or 0)
    return legal and cash or cash*5//4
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
    for key,g in pairs(cat.guide) do
        T.base[key]=T.base[key] or g.price
        g.tier=1
        g.price=#points.areas>0 and T.listed(key) or 85
    end
end
function T.buyer(id)
    if site==id then return end
    site=id
    if #points.areas==0 then
        for _,g in pairs(cat.guide) do g.price=id=="port_gellhorn" and 306 or 85 end
    end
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
    if lureCheck and vh.ticks()>=lureCheck.at then
        local after=lureCount()
        vh.log("Trip lure count",tostring(lureCheck.before),tostring(after),lureCounts())
        vh.notify(after and after>(lureCheck.before or 0) and "Large saltwater lure added. Check the lure wheel"
            or "Lure count unchanged ("..tostring(after)..")")
        lureCheck=nil
    end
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

-- Fight readout, drawn only while a fish is hooked (phase 9) or just after. Values come from
-- fight.txt (capabilities/trip/fight.inc). F02 found struggles about every 12 s, each burst's
-- pull 0.9x the last, tension (0..1) rising only while reeling into a struggle, and rod shake
-- above 0.5. Snap probe (f5bd56a, 18 Dec): the script set the broken flag the frame its own tension
-- reached 1.000, after climbing ~0.3/s while reeling flat out into a struggle. One earlier
-- break at 0.47 is unexplained (a second rule, or a spike between samples).
local F={next=0}
local function fightRead(now)
    local text=vh.read_file("fight.txt") or ""
    local run,ms,phase,rod,tension,pull,_,line,input=text:match("^(%d+) (%d+) (%-?%d+) (%d+) (%S+) (%S+) (%S+) (%S+) (%S+)[^\n]*\n")
    if run~=session or now-tonumber(ms)>1000 then return nil end
    return {ms=tonumber(ms),phase=tonumber(phase),rod=tonumber(rod),tension=tonumber(tension) or 0,
        pull=tonumber(pull) or 0,line=tonumber(line),input=tonumber(input) or 0}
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
local function bar(x,y,w,h,v,color,mark)
    vh.draw.rect(x,y,w,h,0x00000088)
    vh.draw.rect(x,y,w*math.max(0,math.min(1,v)),h,color)
    if mark then vh.draw.rect(x+w*mark-0.001,y-0.003,0.002,h+0.006,0xFFFFFFFF) end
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
        A.lure=nil
        for lure,n in pairs(classes) do if not A.lure or n>classes[A.lure] then A.lure=lure end end
        A.bite={}
        for i=1,math.min(5,#order) do
            local key=order[i]
            A.bite[i]={name=cat.fish[key],count=counts[key]}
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
                    A.map[#A.map+1]={name=cat.fish[key],lure=g.lure,mine=g.lure==A.lure,score=score,rare=score<0.5}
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
    local x,y,w=0.715,0.56,0.25
    local rows=math.max(1,#A.bite)+(#A.other>0 and #A.other+1 or 0)+(#A.map>0 and #A.map+1 or 0)
    vh.draw.rect(x-0.01,y-0.01,w+0.02,0.05+0.03*rows,0x0B1A24CC)
    vh.draw.text("BITING ON YOUR LURE",x,y,0.02,0x6EE7A0FF,0,2)
    if A.lure then vh.draw.text(A.lure,x+w,y+0.003,0.015,0xA9BAC4FF,2,3) end
    local ty=y+0.005
    if #A.bite==0 then
        ty=ty+0.03
        vh.draw.text("No fish spawned yet, wait a few seconds",x,ty,0.016,0xD7E3EAFF,0,3)
    end
    for _,e in ipairs(A.bite) do
        ty=ty+0.03
        vh.draw.text(("%dx  %s"):format(e.count,e.name),x,ty,0.017,0xFFFFFFFF,0,3)
    end
    if #A.other>0 then
        ty=ty+0.035
        vh.draw.text("ALSO HERE, SWITCH LURE",x,ty,0.016,0xF2C14EFF,0,2)
        for _,e in ipairs(A.other) do
            ty=ty+0.03
            vh.draw.text(e.name,x,ty,0.016,0xD7E3EAFF,0,3)
            vh.draw.text(e.lure,x+w,ty,0.015,0xA9BAC4FF,2,3)
        end
    end
    if #A.map>0 then
        ty=ty+0.035
        vh.draw.text("SPAWN MAP HERE",x,ty,0.016,0x7FC8F8FF,0,2)
        for _,e in ipairs(A.map) do
            ty=ty+0.03
            vh.draw.text(e.rare and e.name.." (rare)" or e.name,x,ty,0.016,e.rare and 0x8EA3B0FF or e.mine and 0xFFFFFFFF or 0xD7E3EAFF,0,3)
            vh.draw.text(e.mine and "your lure" or e.lure,x+w,ty,0.015,e.mine and not e.rare and 0x6EE7A0FF or 0xA9BAC4FF,2,3)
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
                F.fight=nil
            end
        end
    end
    local r,f=F.r,F.fight
    if r and r.phase==8 and not f then T.around(now) end
    if F.done and now<F.done.until_ and not f then
        local o=F.done.outcome
        vh.draw.text(o=="landed" and "LANDED" or o=="snapped" and "LINE SNAPPED" or "FISH GOT AWAY",0.84,0.70,0.04,
            o=="landed" and 0x6EE7A0FF or 0xFF6B6BFF,1,2)
    end
    if not (r and f) then return end
    local x,y,w=0.715,0.60,0.25
    vh.draw.rect(x-0.01,y-0.01,w+0.02,0.235,0x0B1A24CC)
    local struggle=r.rod&8~=0
    local cue,color
    -- Owner play and logs: struggles every ~11.7 s, ~5 s long. The one break came while reeling
    -- through most of a struggle at only 0.43 tension, so the cue follows the struggle, not tension.
    local snapIn=f.rate and f.rate>0.05 and r.tension>=0.4 and (1-r.tension)/f.rate
    if r.tension>=0.8 or (snapIn and snapIn<1.5) then cue,color=(now//250)%2==0 and "EASE OFF!" or "",0xFF3B3BFF
    elseif struggle then cue,color="STOP REELING",0xFF6B6BFF
    else cue,color="REEL",0x6EE7A0FF end
    vh.draw.text(cue,x+w/2,y,0.045,color,1,2)
    vh.draw.text(snapIn and ("Line snaps in ~%.1fs"):format(snapIn) or struggle and "Fish is fighting" or ("Calm"..(f.onset and (" / next fight ~%ds"):format(math.max(0,(f.onset+12000-now)//1000)) or "")),
        x+w/2,y+0.05,0.019,0xD7E3EAFF,1,3)
    vh.draw.text("LINE TENSION  (snaps at 100%)",x,y+0.08,0.016,0xA9BAC4FF,0,3)
    bar(x,y+0.102,w,0.016,r.tension,r.tension>=0.8 and 0xFF3B3BFF or r.tension>=0.5 and 0xFF9B5BFF or r.tension>=0.3 and 0xFFC857FF or 0x6EE7A0FF,0.8)
    vh.draw.text(("%d%%"):format(math.floor(r.tension*100+0.5)),x+w,y+0.08,0.016,0xFFFFFFFF,2,3)
    local energy=f.firstPull and f.firstPull>0 and (f.peak and f.bursts>1 and f.peak/f.firstPull or 1) or 1
    vh.draw.text("FISH ENERGY",x,y+0.128,0.016,0xA9BAC4FF,0,3)
    bar(x,y+0.15,w,0.016,energy,0x5AB0FFFF)
    vh.draw.text(("%d%%  /  fight %d"):format(math.floor(energy*100+0.5),f.bursts),x+w,y+0.128,0.016,0xFFFFFFFF,2,3)
    vh.draw.text("LINE OUT",x,y+0.176,0.016,0xA9BAC4FF,0,3)
    local progress=f.line0 and f.line0>0 and r.line and r.line/f.line0 or 0
    bar(x,y+0.198,w,0.016,progress,0xC9A7FFFF)
    vh.draw.text(r.line and ("%.1f"):format(r.line) or "?",x+w,y+0.176,0.016,0xFFFFFFFF,2,3)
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
function T.phone(view,offer,minute,add,button,change,consume,payout)
    local s=view.state
    local paid=T.owned(view.club)
    local cash=wallet()
    add("# CASH ON YOU")
    add("$"..tostring(cash or "?"))
    add("# COOLER")
    add(#s.cooler.." of "..s.capacity.." fish")
    add("# LAST CATCH")
    add(view.club[2]~="Practice only" and view.club[2] or "None yet")
    add("# FISHING XP")
    add(tostring(s.total*10))
    local lures=lureCount()
    add("# LARGE SALTWATER LURE")
    add(lures and lures>0 and "Owned" or "Not owned")
    if s.claim~="idle" then add("Paying sale into wallet...")
    elseif s.pending>0 and #points.areas>0 then
        button("payout","Pay $"..s.pending.." into wallet",payout)
    end
    if offer then
        add("# KEEP / "..cat.fish[offer.key])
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
    add("@Navigate")
    add("# DIRECT BEARING / NO GPS")
    route("free","Parrotfish")
    route("shop","1 Clubhouse")
    route("dealer9","9 Dealer")
    route("home","Home pier")
    if points.boat then route("boat","Squalo") end
    route("dock","Isla pier")
    if target then button("hide","Hide marker",function() track(nil) end) end
    add("# FAST BOAT")
    button("fast","Spawn "..fastModels[fastPick][2].." ahead",function() local ok,err=pcall(spawnFast); if not ok then vh.log("Trip fast boat failed",tostring(err)) end end)
    button("fastpick","Switch to "..fastModels[fastPick%#fastModels+1][2],function() fastPick=fastPick%#fastModels+1 end)
    add("# LARGE LURE TEST")
    button("lure","Get Large saltwater lure",function() local ok,err=pcall(giveLure); if not ok then vh.log("Trip lure failed",tostring(err)) end end)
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
        add("# CASH PRICE")
        local list=T.listed(p.key)
        add(("$%d legal / $%d dealer"):format(list,list*5//4))
        local limit=targets[cat.fish[p.key]]
        add("+$2 per lb"..(limit and (" / +$%d over %d lb %d oz"):format((list+2)//4,limit//16,limit%16) or ""))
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
    local sold=0
    for _,r in ipairs(s.receipts) do sold=sold+r.credit end
    add("# SOLD  $"..sold.."   /   UNPAID  $"..s.pending)
    for i=#s.receipts,math.max(1,#s.receipts-2),-1 do
        local r=s.receipts[i]
        add("Sale "..r.id:match("(%d+)$").."  +$"..r.credit.."  /  "..#r.items.." fish")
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
