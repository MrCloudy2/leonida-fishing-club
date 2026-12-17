-- Exercise the actual fixture package, including Club, in one Lua state per launch.
local dir,widgets,native=...
if widgets=="" then widgets=nil end
local files={}
for _,name in ipairs({"main.lua","supplier.lua","dot.lua","quest.lua","shop.lua","ledger.lua","counter.lua","registry.lua","sites.lua","desk.lua","markers.lua","sitehooks.lua","species.txt","guide.txt","club.txt","shop-anchor.txt"}) do
    local f=assert(io.open(dir.."/"..name))
    files[name]=f:read("a")
    f:close()
end
local page,reply,muted
if native then
    local f=assert(io.open(dir.."/storefront.lua"))
    files["storefront.lua"]=f:read("a")
    f:close()
end
local seed=files["club.txt"]
local note
local now,pad,pressed,frame,display,callbacks,phone,blur,far,fail,removed,focused,writes
local function launch(session)
    now,pad,pressed,callbacks,removed,writes=0,{},nil,{},0,0
    local ui={
        window=function(title,_,_,_,draw) focused=true; display=title; draw() end,
        label=function(t) display=display.."/"..t end,
        focus=function(t) assert(not t); focused=false end,
    }
    vh={
        ui=ui,session=function() return session end,ticks=function() return now end,
        log=function(...) assert(...~="Counter stopped",table.concat({...}," ")) end,
        notify=function(s) note=s end,on_frame=function(fn) frame=fn end,
        on=function(name,fn) callbacks[name]=fn end,
        page=function() return {clear=function() end,info=function() end,
            action=function(_,s) assert(not s:match("Claim")) end} end,
        read_file=function(name) return files[name] end,
        write_file=function(name,v)
            if name=="club.txt" then
                writes=writes+1
                assert(v:match("^[^\n]+\n[^\n]+\nidle\n"))
                if fail then files[name]=v:sub(1,50); error("interrupted") end
            end
            files[name]=v
        end,
        mouse=function() if not blur then return {x=0,y=0} end end,pad=function() return pad end,
        key_down=function() return false end,key_pressed=function(k) return k==pressed end,
        block_input=function() end,
        marker_add=function(p,style) assert(style=="objective" and p.x==vh.club_supplier.x); return 42 end,
        marker_remove=function(id) assert(id==42); removed=removed+1; return removed>1 end,
        native=function(n)
            if n=="PLAYER::PLAYER_PED_ID" then return 7 end
            if n=="ENTITY::GET_ENTITY_COORDS" then local at=vh.club_supplier; return {x=at.x+(far and 5 or 0),y=at.y,z=at.z} end
            if n=="PED::IS_PED_IN_ANY_VEHICLE" then return false end
            if n=="PED::IS_PED_RUNNING_MOBILE_PHONE_TASK" then return phone==true end
            local clock={YEAR=2026,MONTH=5,DAY_OF_MONTH=10,HOURS=12,MINUTES=0}
            return assert(clock[n:match("CLOCK::GET_CLOCK_(.*)")],n)
        end,
    }
    if native then
        page,reply=nil,nil
        vh.emit=function(name,s)
            assert(name=="Club.Page.v1")
            local token,body=s:match("^(key_lento:%d+:%d+:)%d+:(.*)$")
            assert(token)
            if body=="" then page=nil else
                page,reply=body,token.."ok"
            end
            return true
        end
    end
    if widgets then
        vh.draw={rect=function() end,text=function(t) display=display.."/"..t end}
        dofile(widgets)(vh)
    end
    assert(load(files["main.lua"]))()
end
local function tick(button,ms,key)
    pad=button~="disconnect" and {} or nil
    if button and pad then pad[button]=true end
    now,display,pressed=now+(ms or 100),"",key
    if reply and not muted then callbacks["Club.Page.reply.v1"]("",reply); reply=nil end
    frame()
    if page then assert(display=="" and not focused); display=page end
end
local function tap(k) tick(k); tick(nil,200) end
local function see(t) assert(display:find(t,1,true),display.." missing "..t) end
local function resume()
    -- N05: after a launch the registry's first sample only sets its baseline: one frame more.
    tick(nil,100,"PAGEDOWN");tick(nil,200);tick(nil,200)
    see("FIXTURE ONLY");see("D-pad Right")
    -- N04: a cooler with fish opens on Sell Fish; Right moves to Licences.
    tap("right")
    if display:find("[ SELL FISH",1,true) or (page and page:find("SELL FISH",1,true)) then tap("right") end
    see("Buy Shore")
end
local function hidden() assert(display=="" and (widgets or not focused),display) end
launch(133998877665544332)
tick("a",100,"PAGEDOWN");tick("a");hidden()
resume()
tick("a");see("Confirm");tick("a",400);tick("a",400);tick()
see("Confirm");tap("b");see("Cancelled")
local before=files["club.txt"]
-- N05: window focus does not count on a pad (the game reads the pad unfocused under Wine).
tap("a");see("Confirm");blur=true;tick(nil,300);see("Confirm");blur=false;tap("b");see("Cancelled")
for _,reason in ipairs({"phone","menu","distance","disconnect","gap"}) do
    tap("a");see("Confirm")
    phone,blur,far=reason=="phone",reason=="focus",reason=="distance"
    if reason=="menu" then callbacks.menu_opened() end
    tick(reason=="disconnect" and "disconnect" or "a",reason=="gap" and 500 or 300)
    hidden()
    phone,blur,far=false,false,false
    callbacks.menu_closed()
    tick("a");hidden()
    assert(files["club.txt"]==before)
    resume()
end
if native then
    tap("b");tap("left");see("Dot");tap("b");tap("b")
    callbacks.menu_opened();tick();callbacks.menu_closed()
    resume()
end
local function commit(text)
    local n=writes
    tap("a");see("Confirm");tick("a",200);tick("a",400)
    see("Receipt");see(text);see("Club credit");assert(writes==n+1)
    if text=="Sold 2 fish" then see("9 oz");see("10 oz");see("$245") end
    tick();tap("a")
end
commit("Pass bought")
see("Shore");see("left")
tap("down");tap("down");see("240 XP short");tap("right")
commit("Cooler upgraded")
tap("right");tap("a");tap("up")
commit("Sold 2 fish")
see(native and "0 of 9" or "Cooler empty");see("$245")
assert(files["phone.txt"]:find("0 OF 9") and files["phone.txt"]:find("$245",1,true))
tick(nil,100,"PAGEUP");tick();assert(removed==1)
-- N05: markers.lua keeps a refused removal pending and retries it after its 1 s backoff.
for _=1,4 do tick(nil,300) end;assert(removed==2)
tap("b");tap("b");see("D-pad Right")
-- N05: B at the approach card leaves it up; walking out and back brings it without any key.
for _=1,12 do tick(nil,200) end;see("D-pad Right")
far=true;tick(nil,200);far=false
for _=1,3 do tick(nil,200) end;see("D-pad Right")
-- A focus loss keeps it on a pad.
blur=true;tick(nil,200);see("D-pad Right");blur=false
local done=files["club.txt"]
launch(133998877665544332);resume();see("$245");assert(files["club.txt"]==done)
if native then
    muted=true
    tick(nil,240);tick("a",150);hidden()
    tick(nil,300);tick(nil,300)
    muted=false
    resume();assert(not page and display:find("FIXTURE ONLY"))
end
launch(133998877665544333);resume();see("$245");see("0 of 9");see("Shore")
tap("down");tap("a");fail=true;tick("a",300)
local n=writes
for _=1,20 do tap("a") end
assert(writes==n and files["phone.txt"]:find("NEEDS REVIEW"))
files["club.txt"]=seed;files["shop-anchor.txt"]=nil
assert(not pcall(launch,999))
print("Supplier fixture: controls, receipts, phone, marker retry, reload and torn write OK")
