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
            spawn_vehicle=function(key) assert(key==0x1894B0C683E7E218); spawns=spawns+1; return 1001 end,
            model_key=function() return 0x1894B0C683E7E218 end,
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
local function tick(button,ms)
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
    assert(vh.club_trip.price("55583DCC6F7F4F4D",32,true)==87)
    assert(vh.club_trip.price("55583DCC6F7F4F4D",33,true)==112)
    for n=1,6 do land(n);press("legal") end
    walk(99,200,3,270);settle();tap("right");tap("a");tap("up");tap("a");see("CONFIRM")
    tick(nil,400);tap("a");see("RECEIPT");tap("a");tap("b");settle()
    assert(files["phone.txt"]:find("$516",1,true) and files["phone.txt"]:find("0 of 6"))
    local saved=files; launch(4243)(saved);settle()
    assert(files["phone.txt"]:find("$516",1,true) and files["phone.txt"]:find("0 of 6"))
    print("Catalogue and six-fish sale passed");return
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
land(2);absent("SIMULATED KEEP")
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
assert(files["phone.txt"]:find("1 of 6") and files["phone.txt"]:find("SALES  $391",1,true))
files["landings.txt"]="4243\n"
mission=true; land(1); mission=false; settle()
assert(not files["phone.txt"]:find(" legal|",1,true))
land(2); settle(460)
assert(not files["phone.txt"]:find(" legal|",1,true))
for n=3,7 do land(n);press("dealer") end
walk(880,200,10,0);settle();land(8);assert(files["phone.txt"]:find("Cooler full"))
assert(files["phone.txt"]:find("6 of 6") and not files["phone.txt"]:find(" dealer|",1,true))
print("Trip passed")
