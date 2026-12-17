-- N05 · The packaged fixture with the location registry: a measured door counter (Key Lento's
-- counter moved by a private locations.txt) and a second synthetic site, one ledger, one
-- marker per site, generation checks through commit, water and wall refusals, restart.
-- lua5.4 capabilities/storefront/sites.lua PACKAGED_CLUB_DIR
local dir=...
local pristine={}
for _,name in ipairs({"main.lua","supplier.lua","shopview.lua","dot.lua","quest.lua","shop.lua","ledger.lua",
    "counter.lua","registry.lua","sites.lua","desk.lua","markers.lua","sitehooks.lua","species.txt","guide.txt",
    "club.txt","shop-anchor.txt"}) do
    local f=assert(io.open(dir.."/"..name)); pristine[name]=f:read("a"); f:close()
end
-- Synthetic coordinates only. The door faces west (heading 90); the lake jetty has no facing.
local LOCATIONS="locations v1\n"
    .."site key_lento 100 200 3 enable radius=3 vertical=1.2 facing=90 arc=60 look=75 pin=1.9 name=Test_clubhouse\n"
    .."site lake_leonida 900 200 10 enable radius=4\n"
local files,now,pad,frame,callbacks,texts,logs,writes,adds,removes,styles,natives
local pos   -- {x,y,z,h (degrees), water}
local function launch(locations)
    files={}
    for k,v in pairs(pristine) do files[k]=v end
    files["locations.txt"]=locations
    return function(keep)
        if keep then for k,v in pairs(keep) do files[k]=v end end
        now,pad,callbacks,logs,writes,adds,removes,styles,natives=0,{},{},{},0,{},0,{},{}
        vh={
            session=function() return 4242 end,ticks=function() return now end,
            log=function(...) local l=table.concat({...}," "); assert(not l:match("^Counter stopped"),l); logs[#logs+1]=l end,
            notify=function() end,on_frame=function(fn) frame=fn end,on=function(n,fn) callbacks[n]=fn end,
            page=function() return {clear=function() end,info=function() end,action=function() end} end,
            read_file=function(n) return files[n] end,
            write_file=function(n,v) if n=="club.txt" then writes=writes+1 end files[n]=v end,
            mouse=function() return {x=0,y=0} end,pad=function() return pad end,
            key_down=function() return false end,key_pressed=function() return false end,block_input=function() end,
            text_width=function(t,size) return #t*size*0.3 end,
            buffer=function() return {v=0,f32=function(b) return b.v end} end,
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

-- Launch: Key Lento's host coordinate is elsewhere; the private file moves it to the door.
local start=launch(LOCATIONS)
pos={x=60,y=200,z=3,h=270}
start()
settle(12)
assert(logged("Locations 2"),table.concat(logs,"\n"))
assert(#adds==2,"one marker per enabled, measured site: "..#adds)
assert(adds[1].x==100 and adds[1].y==200 and adds[2].x==900,"markers at the door and the jetty")
assert(styles[1]=="objective" and styles[2]=="objective" and #natives==0,"objective dots only")
-- Pin over the door from 40 m, no card.
see("TACKLE & SUPPLY");absent("Browse Tackle & Supply")
-- Behind the door (through the wall), beside it, and in the water in front: nothing opens.
walk(102,200,3,90);settle(8);absent("Browse Tackle & Supply")
walk(102,203,3,90);walk(100,202,3,180);settle(8);absent("Browse Tackle & Supply")
walk(98,203,3,270);walk(98,200,1.2,270);settle(8);absent("Browse Tackle & Supply")   -- below the deck
walk(99,200,3,270);pos.water=true;settle(8);absent("Browse Tackle & Supply")           -- wading in front
pos.water=false;walk(95,200,3,270)
-- In front of the door, facing it: the card, with the measured name.
walk(99,200,3,270);settle(8);see("Browse Tackle & Supply");see("Talk to Dot")
tap("right");see("TEST CLUBHOUSE");see("SELL FISH")
-- Walk away mid-confirm: nothing bought.
tap("right");see("Shore pass");tap("a");see("CONFIRM PASS")
local w0=writes
walk(95,200,3,270);settle(3);walk(99,200,3,270);settle(8)
assert(writes==w0,"walk-away bought nothing")
see("Browse Tackle & Supply")
-- One sale at the door.
tap("right");see("Mark all legal fish");tap("a");tap("up");tick("a");tick(nil,400);tick("a",50);tick(nil,300)
see("RECEIPT");assert(writes==w0+1)
tap("a");tap("b")
-- The lake: another site on the same ledger, no Dot, a fresh counter.
walk(900-2,200,10,0);settle(8);see("Browse Tackle & Supply");absent("Talk to Dot")
tap("right");see("LAKE LEONIDA JETTY");see("LICENCES")
tap("down");tap("a");see("CONFIRM PASS")
-- A stale quote: fast travel (a jump) back to the door before confirming. Nothing is written.
local w1=writes
pos={x=99,y=200,z=3,h=270};tick(nil,100);tick("a",400);tick(nil,200);settle(8)
assert(writes==w1,"a quote from the lake never commits at the door")
see("Browse Tackle & Supply")
-- Restart: same files, the receipt kept, one marker per site again, nothing removed by number.
local keep={}
for k,v in pairs(files) do keep[k]=v end
local before=keep["club.txt"]
start(keep)
pos={x=99,y=200,z=3,h=270}
settle(12)
assert(files["club.txt"]==before,"restart kept the ledger")
assert(#adds==2,"two markers after restart")
see("Browse Tackle & Supply")
-- player_spawned (a possible load): ids forgotten, none removed by number, markers come back.
local r0=removes
callbacks.player_spawned();settle(16)
assert(removes==r0 and #adds==4,"forgotten and recreated, never removed by number: "..#adds)
-- A malformed private file is ignored whole: Key Lento falls back to the host coordinate.
local bad=launch("locations v1\nsite key_lento 100 200 3 enable facing=400\nsite lake_leonida 900 200 10 enable\n")
pos={x=99,y=200,z=3,h=270}
bad()
settle(12)
assert(logged("locations.txt ignored") and #adds==1,"ignored")
assert(#adds==1 and adds[1].x~=100,"host coordinate, one marker")
absent("Browse Tackle & Supply")
print("N05 sites: door facing, walls, water, walk-away, one sale, second site, stale quote, restart, markers and bad overrides OK")
