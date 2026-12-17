-- QUEST02: the packaged fixture Club with Dot. One Lua state per launch, ViceHook 0.13 shaped:
-- supplier window, pad, phone file and actions, events, notices. Fixture data only.
-- Usage: lua5.4 test.lua <staged Club folder> [pinned ViceMenu vh.lua for the real widgets]
local dir,widgets=...
local files={}
for _,name in ipairs({"main.lua","supplier.lua","dot.lua","quest.lua","shop.lua","ledger.lua","counter.lua","registry.lua","sites.lua","desk.lua","markers.lua","sitehooks.lua",
    "species.txt","guide.txt","club.txt","shop-anchor.txt"}) do
    local f=assert(io.open(dir.."/"..name))
    files[name]=f:read("a")
    f:close()
end
local notes,logs={},{}
local now,pad,pressed,frame,display,callbacks,phone,far,writes,actions
local function launch(session)
    now,pad,pressed,callbacks,writes,actions=0,{},nil,{},{},{}
    local ui={
        window=function(title,_,_,_,draw) display=title; draw() end,
        label=function(t) display=display.."/"..t end,
        focus=function() end,
    }
    vh={
        ui=ui,session=function() return session end,ticks=function() return now end,
        log=function(...) local s=table.concat({...}," "); logs[#logs+1]=s; assert(not s:match("^Counter stopped"),s) end,
        notify=function(s) notes[#notes+1]=s end,on_frame=function(fn) frame=fn end,
        on=function(name,fn) callbacks[name]=fn end,
        page=function() return {clear=function() actions={} end,info=function() end,
            action=function(_,s,fn) assert(not s:match("Claim"),"wallet claim offered"); actions[s]=fn end} end,
        read_file=function(name) return files[name] end,
        write_file=function(name,v)
            assert(name~="receipt.txt" and name~="request.txt","wallet file written: "..name)
            writes[name]=(writes[name] or 0)+1
            files[name]=v
        end,
        mouse=function() return {x=0,y=0} end,pad=function() return pad end,
        key_down=function() return false end,key_pressed=function(k) return k==pressed end,
        block_input=function() end,
        marker_add=function() return 42 end,marker_remove=function() return true end,
        native=function(n)
            if n=="PLAYER::PLAYER_PED_ID" then return 7 end
            if n=="ENTITY::GET_ENTITY_COORDS" then local at=vh.club_supplier; return {x=at.x+(far and 9 or 0),y=at.y,z=at.z} end
            if n=="PED::IS_PED_IN_ANY_VEHICLE" then return false end
            if n=="PED::IS_PED_RUNNING_MOBILE_PHONE_TASK" then return phone==true end
            local clock={YEAR=2026,MONTH=5,DAY_OF_MONTH=10,HOURS=12,MINUTES=0}
            return assert(clock[n:match("CLOCK::GET_CLOCK_(.*)")],n)
        end,
    }
    if widgets then
        vh.draw={rect=function() end,text=function(t) display=display.."/"..t end}
        dofile(widgets)(vh)
    end
    assert(load(files["main.lua"]))()
end
local function tick(button,ms,key)
    pad={}
    if button then pad[button]=true end
    now,display,pressed=now+(ms or 100),"",key
    frame()
end
local function tap(k) tick(k); tick(nil,350) end
local function see(t) assert(display:find(t,1,true),display.."\n  missing: "..t) end
local function absent(t) assert(not display:find(t,1,true),display.."\n  unexpected: "..t) end
local function count(list,t) local n=0; for _,s in ipairs(list) do if s:find(t,1,true) then n=n+1 end end; return n end
local function resume() tick(nil,100,"PAGEDOWN");tick(nil,200);tick(nil,200);see("D-pad Left    Talk to Dot") end
local function phoneText() return files["phone.txt"] end
local function press(label)    -- a phone button by its text
    for line in phoneText():gmatch("[^\n]+") do
        local ticket=line:match("^!(%S+ %S+)|"..label:gsub("%p","%%%0").."$")
        if ticket then files["action.txt"]=ticket; tick(nil,300); tick(nil,300); return end
    end
    error("no phone button "..label)
end
local function quest() return files["quest.txt"] or "" end

-- Launch 1: the fixture is a member, so Dot texts once. Decline, mash, interrupt, accept.
launch(1001)
for _=1,4 do tick(nil,300) end
assert(count(notes,"Dot Calloway:")==1,"one phone invitation\n"..table.concat(notes,"\n").."\n"..table.concat(logs,"\n").."\n"..tostring(files["quest.txt"]))
assert(quest():match("^quest1 1 invited fixture member 0 %- 1\n$"),quest())
assert(phoneText():find("# DOT CALLOWAY   /   FIRST DELIVERY   /   FIXTURE",1,true) and phoneText():find("Reply to Dot: I'm in",1,true))
resume()
tap("left");see("Dot   1/3");see("already fish for us");see("A   next")
tap("a");see("Dot   2/3")
tap("b");see("So, are you in?");see(">   I'm in")
tap("right");see("So, are you in?")  -- shop shortcut cannot accept a quest
assert(quest():match(" invited "))
tap("down");see(">   Not now")
tap("a");see("Fair enough")
assert(quest():match(" declined "))
for _=1,20 do tick("a",50) end            -- one held A closes once, never reopens
tick(nil,350);absent("Fair enough");see("D-pad Left")
for _=1,6 do tap("a") end;absent("So, are you in?")
-- Talk again: straight to the offer. A menu interrupts; the offer resumes.
tap("left");see("So, are you in?")
callbacks.menu_opened();tick(nil,200);callbacks.menu_closed();tick(nil,200)
assert(not display:find("So, are you in?",1,true))
resume();tick("left");tick(nil,50);see("Where was I");see("So, are you in?")
tick("a",50);tick(nil,50);see("So, are you in?")      -- within 300 ms of the offer: ignored
tick(nil,300);tap("a");tick(nil,300);see("The list is on your phone")
assert(quest():match(" active fixture member 0 "))
assert(count(notes,"New Club quest")==1)
tap("a");absent("The list is on your phone")
assert(phoneText():find("Done   Keep a legal fish",1,true) and phoneText():find("To do   Sell it over Dot's counter",1,true))

-- The Shop choice: sell one fish through the real counter and ledger.
tap("right");see("[ SELL FISH")   -- N04: the counter opens on the Sell Fish tab
local function focus(label)
    for _=1,12 do
        if display:find(">   "..label,1,true) then return end
        tap("down")
    end
    error("no row "..label.."\n"..display)
end
focus("[ ] Bluegill");tap("a");focus("Sell 1 fish")
tap("a");see("Confirm");tick("a",200);tick(nil,50);tick("a",400);tick(nil,200)
see("Club credit   $410");see("1 of 6")
tick(nil,300);tick(nil,300)
assert(quest():match(" done fixture member 0 r:%d+:1 "),quest())
assert(count(notes,"Quest complete: First delivery. Unlocked: Dot's tide chart")==1)
assert(phoneText():find("# DOT'S TIDE CHART",1,true) and phoneText():find("Black Grouper   $26",1,true))
assert(not phoneText():find("Reply to Dot",1,true))
for _=1,10 do tap("a") end
tap("a");tap("b");tap("b")
assert(count(notes,"Quest complete")==1,"one unlock across repeated inputs")
-- Talk after delivery: thanks and the status.
resume();tap("left");see("proper delivery");tap("b")

-- Owner mismatch: the Club holds, and the phone shows no quest content.
local done=quest()
vh.club_evidence.identity=function() return {owner="someone-else",verified=true} end
for _=1,4 do tick(nil,300) end
assert(phoneText():find("NEEDS REVIEW",1,true) and not phoneText():find("TIDE CHART",1,true),phoneText())
assert(quest()==done)

-- Launch 2 (reload): the same record, chart and receipt; nothing repeats.
launch(1002)
for _=1,4 do tick(nil,300) end
assert(quest()==done and count(notes,"Quest complete")==1 and count(notes,"Dot Calloway:")==1)
assert(phoneText():find("# DOT'S TIDE CHART",1,true))
resume();tap("left");see("proper delivery")

-- Phone replies on a fresh fixture: accept by phone, no dialogue needed.
files["quest.txt"]=nil
launch(1003)
for _=1,4 do tick(nil,300) end
press("Reply: Not now")
assert(quest():match(" declined fixture member "))
assert(not phoneText():find("Reply: Not now",1,true))
press("Reply to Dot: I'm in")
assert(quest():match(" active fixture member "),quest())
assert(count(notes,"New Club quest")==2)
print("Dot at Key Lento: invitation, talk/shop choice, decline, resume, real sale, chart, owner hold and reload OK")
