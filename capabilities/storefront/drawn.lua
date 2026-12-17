-- N04 · The packaged fixture with the drawn storefront. One Club Lua state per launch over a
-- fake ViceHook that records vh.draw calls. Pad and keyboard bench, rebinding, tabs, held
-- buttons, interruptions, exactly-once sales and the fallback window.
-- lua5.4 capabilities/storefront/drawn.lua PACKAGED_CLUB_DIR
local dir=...
local files={}
for _,name in ipairs({"main.lua","supplier.lua","shopview.lua","dot.lua","quest.lua","shop.lua","ledger.lua",
    "counter.lua","registry.lua","sites.lua","desk.lua","markers.lua","sitehooks.lua","species.txt","guide.txt","club.txt","shop-anchor.txt"}) do
    local f=assert(io.open(dir.."/"..name))
    files[name]=f:read("a")
    f:close()
end
assert(not io.open(dir.."/storefront.lua"),"alert client ships only with N01_ALERT=1")
local pristine={}
for k,v in pairs(files) do pristine[k]=v end
local now,pad,keys,pressed,frame,callbacks,phone,far,writes
local texts,calls,windows,blocked,focusReleases,breakPoly,fonts
local failures,logs={},{}
local whole,screenOff
local function launch(o)
    o=o or {}
    files={}
    for k,v in pairs(pristine) do files[k]=v end
    files["keys.txt"]=o.keys
    now,pad,keys,pressed,callbacks,writes=0,{},{},nil,{},0
    phone,far,breakPoly=false,false,false
    logs={}
    vh={
        session=function() return 4242 end,ticks=function() return now end,
        log=function(...)
            local line=table.concat({...}," ")
            assert(...~="Counter stopped",line)
            if line:find("Drawn storefront failed",1,true) then failures[#failures+1]=line end
            logs[#logs+1]=line
        end,
        notify=function() end,on_frame=function(fn) frame=fn end,
        on=function(name,fn) callbacks[name]=fn end,
        page=function() return {clear=function() end,info=function() end,action=function() end} end,
        read_file=function(name) return files[name] end,
        write_file=function(name,v) if name=="club.txt" then writes=writes+1 end files[name]=v end,
        mouse=function() return {x=0,y=0} end,pad=function() return pad end,
        key_down=function(k) return keys[k]==true end,key_pressed=function(k) return k==pressed end,
        block_input=function(k) blocked[#blocked+1]=k end,
        -- whole: GDI-like widths in whole pixels of a 2560 px window (the software text path).
        text_width=function(t,size)
            local w=#t*size*0.3
            return whole and math.floor(w*2560+0.5)/2560 or w
        end,
        buffer=function() return {v=0,f32=function(b) return b.v end} end,
        marker_add=function() return 9 end,marker_remove=function() return true end,
        ui={window=function(title,_,_,_,draw) windows=windows+1; texts[#texts+1]=title; draw() end,
            label=function(t) texts[#texts+1]=t end,
            focus=function(t) assert(t==nil); focusReleases=focusReleases+1 end},
        draw={
            rect=function(x,y,w,h,c)
                calls=calls+1
                assert(x>=-1e-9 and y>=-1e-9 and x+w<=1+1e-9 and y+h<=1+1e-9,"rect inside the window")
                assert(math.type(c)=="integer",debug.traceback("rect colour "..tostring(c)))
            end,
            text=function(t,x,y,size,c,align,font)
                calls=calls+1
                assert(type(t)=="string" and x>=0 and x<=1 and y>=0 and y<=1 and size>=0.016)
                assert(math.type(c)=="integer" and align>=0 and align<=2 and font>=0 and font<=5)
                texts[#texts+1]=t
                fonts[#fonts+1]=font
                -- N04b: with whole-pixel (GDI) widths no text uses font 0, whose substitute is cut off.
                assert(not whole or font~=0,"font 0 on the software path: "..t)
            end,
            line=function() calls=calls+1 end,
            poly=function(p,c)
                calls=calls+1
                if breakPoly then error("draw failed") end
                assert(#p>=6 and #p<=128 and #p%2==0 and math.type(c)=="integer")
            end,
        },
        native=function(n,...)
            if n=="PLAYER::PLAYER_PED_ID" then return 7 end
            if n=="ENTITY::GET_ENTITY_COORDS" then local at=vh.club_supplier; return {x=at.x+(type(far)=="number" and far or far and 8 or 0),y=at.y,z=at.z} end
            if n=="PED::IS_PED_IN_ANY_VEHICLE" then return false end
            if n=="PED::IS_PED_RUNNING_MOBILE_PHONE_TASK" then return phone end
            if n=="GRAPHICS::GET_SCREEN_COORD_FROM_WORLD_COORD" then
                local p,bx,by=...
                assert(p.z>vh.club_supplier.z,"above the counter")
                if screenOff then return false end
                bx.v,by.v=0.5,0.45
                return true
            end
            local clock={YEAR=2026,MONTH=5,DAY_OF_MONTH=10,HOURS=12,MINUTES=0}
            return assert(clock[n:match("CLOCK::GET_CLOCK_(.*)")],n)
        end,
    }
    if o.keyboard then vh.club_keyboard=true end
    windows,focusReleases=0,0
    assert(load(files["main.lua"]))()
end
local KB
-- One frame with a pad button or a bench key held.
local function tick(button,ms,key)
    texts,calls,blocked,fonts={},0,{},{}
    pad,keys={}, {}
    if button then
        if KB then keys[KB[button] or button]=true else pad[button]=true end
    end
    now,pressed=now+(ms or 100),key
    frame()
end
local function tap(b) tick(b); tick(nil,200) end
local function shown() return table.concat(texts," | ") end
local function see(t) assert(shown():find(t,1,true),shown().."\n  missing: "..t) end
local function absent(t) assert(not shown():find(t,1,true),shown().."\n  unexpected: "..t) end
local function open()
    tick(nil,100,"PAGEDOWN");tick(nil,200);tick(nil,200)
    see("Browse Tackle & Supply")
    tap("right")
end

-- Pad --------------------------------------------------------------------------------------
KB=nil
launch()
open()
assert(windows==0 and calls>100 and focusReleases==1,"drawn page, not the Club window")
see("TACKLE & SUPPLY");see("KEY LENTO LANDING");see("TEST FIXTURE")
see("SELL FISH");see("LICENCES");see("COOLER");see("$400");see("Shore  expired");see("2 / 6")
see("Mark all legal fish");see("Bluegill");see("$10");see("Mark all");see("Close");see("Tabs");see("Move")
see("A");see("B")
for _,k in ipairs(blocked) do assert(k=="pad","pad mode blocks the pad only: "..k) end
assert(#blocked>0)
-- Held right: one tab per press.
tick("right");see("Buy");see("Shore pass");see("$75")
for _=1,4 do tick("right") end
see("Shore pass");absent("Cooler to 9 slots")
tick(nil,200);tap("right");assert(#failures==0,failures[1]);see("Cooler to 9 slots");see("$100");see("6 slots")
assert(#failures==0,failures[1])
tap("left");tap("left");see("Mark all legal fish")
-- Multi-select, total and an exactly-once sale.
tap("a");see("MARKED 2 OF 2");see("+$20")
tap("up");see("Sell 2 marked fish")
tick("a");tick(nil,50);see("CONFIRM SALE");see("$400");see("$420");see("Confirm (release first)")
local n=writes
tick("a",50);assert(writes==n,"inside the confirm delay")
tick(nil,100);tick("a",400);tick(nil,200)
see("RECEIPT");see("Sold 2 fish");see("$420");assert(writes==n+1)
for _=1,5 do tap("a") end
assert(writes==n+1,"no second sale")
see("Your cooler is empty")
-- Shortfall and stale-free cancel on Licences.
tap("right");tap("down");tap("down");see("240 XP short")
tap("a");see("240 XP short");absent("CONFIRM")
tap("up");tap("up");tap("a");assert(#failures==0,failures[1]);see("CONFIRM PASS")
-- Phone mid-confirm: nothing drawn, nothing written, B never leaks as a sale.
phone=true;tick("a",300);assert(calls==0 and windows==0)
phone=false;tick(nil,200);assert(calls==0)
assert(writes==n+1)
open();see("LICENCES")
-- Menu interruption and walk-away close the page without a write.
callbacks.menu_opened();tick();assert(calls==0);callbacks.menu_closed()
open();far=true;tick();tick();far=false;assert(writes==n+1)
-- A drawing fault falls back to the Club window and keeps working.
open();breakPoly=true;tick();breakPoly=false;tick()
assert(windows>0,"fallback window");see("LICENCES");tap("b")
print("Drawn storefront (pad): tabs, glyphs, held right, mark all, one sale, shortfall, phone, menu, walk-away and fallback OK")

-- Keyboard bench with default letters -----------------------------------------------------
KB={up="U",down="O",left="H",right="Y",a="P",b="B"}
launch({keyboard=true})
open()
see("P");see("U");see("O");see("H");see("Y");see("Mark all")
for _,k in ipairs(blocked) do assert(KB.up==k or k=="O" or k=="H" or k=="Y" or k=="P" or k=="B","blocked "..k) end
tap("right");see("Shore pass")
local w0=writes
tap("a");see("CONFIRM PASS");tick("a",400);tick(nil,200);see("Pass bought")
assert(writes==w0+1)
print("Drawn storefront (keyboard): letters, blocking and purchase OK")

-- Rebound keys ----------------------------------------------------------------------------
KB={up="I",down="K",left="J",right="L",a="E",b="Q"}
launch({keyboard=true,keys="keys v1\nup=I\ndown=K\nleft=J\nright=L\na=E\nb=Q\n"})
tick(nil,100,"PAGEDOWN");tick(nil,200);tick(nil,200)
see("Browse Tackle & Supply");see("L");see("J");see("Q")
tap("right");see("SELL FISH");see("E");see("I");see("K");absent("| P |")
for _,k in ipairs(blocked) do assert(("IKJLEQ"):find(k,1,true),"blocked "..k) end
KB={up="U",down="O",left="H",right="Y",a="P",b="B"}
tap("right");see("Mark all legal fish")   -- the old Y does nothing now
KB={up="I",down="K",left="J",right="L",a="E",b="Q"}
tap("right");see("Shore pass")
-- A bad file keeps the defaults.
launch({keyboard=true,keys="keys v1\nup=W\n"})
tick(nil,100,"PAGEDOWN");tick(nil,200);tick(nil,200)
KB={up="U",down="O",left="H",right="Y",a="P",b="B"}
see("Y");tap("right");see("SELL FISH")
print("Drawn storefront (rebinds): new letters drive and label the page; invalid files fall back OK")

-- N04b · live controller trial fixes ---------------------------------------------------------
KB=nil
-- No start key: the supplier comes up by itself after a quiet second.
launch()
tick(nil,200);tick(nil,200);absent("Browse Tackle & Supply")
for _=1,6 do tick(nil,200) end
see("Browse Tackle & Supply")
-- B at the approach card leaves it alone. The hovering point shows only away from the counter.
tap("b");absent("Browse Tackle & Supply");absent("TACKLE & SUPPLY")
for _=1,10 do tick(nil,200) end;absent("Browse Tackle & Supply")
-- Walking off shows the distance; coming back brings the approach card without a key.
far=true;tick(nil,200);see("TACKLE & SUPPLY");see("Fishing Club counter");absent("Browse")
far=40;tick(nil,200);see("TACKLE & SUPPLY");see("40 m")
far=false;for _=1,3 do tick(nil,200) end;see("Browse Tackle & Supply")
-- Off screen: no point. The pause menu or phone: no point and no page, then back by itself.
far=true;screenOff=true;tick(nil,200);absent("TACKLE");screenOff=false
far=false;callbacks.menu_opened();tick(nil,200);assert(calls==0);callbacks.menu_closed()
for _=1,3 do tick(nil,200) end;assert(calls==0,"not before a quiet second")
for _=1,4 do tick(nil,200) end;see("Browse Tackle & Supply")
-- A 500 ms hitch pauses and resumes by itself too.
tick(nil,500);assert(calls==0);for _=1,7 do tick(nil,200) end;see("Browse Tackle & Supply")
for _,l in ipairs(logs) do assert(not l:find("whole pixels",1,true),"fractional widths are not GDI") end
-- Whole-pixel widths (the software text path under Wine) give fonts 2-4 the wider fallback room,
-- and no text is drawn in font 0.
whole=true
launch()
for _=1,7 do tick(nil,200) end
tap("right");tap("right");see("HOW PASSES WORK")
local seen=false
for _,l in ipairs(logs) do seen=seen or l:find("whole pixels",1,true)~=nil end
assert(seen,"GDI widths detected")
whole=false
print("Drawn storefront (N04b): automatic start and resume, dismissal, hovering point, hitch and GDI fonts OK")
