-- ViceHook 0.13. One adapter per Club Lua state. No save, price or route operations.
local function player()
    local ped=vh.native("PLAYER::PLAYER_PED_ID")
    if not ped or vh.native("PED::IS_PED_IN_ANY_VEHICLE",ped,false,false,false)~=false then return end
    local p=vh.native("ENTITY::GET_ENTITY_COORDS",ped,true)
    if not p or not (math.abs(p.x)<1e7 and math.abs(p.y)<1e7 and math.abs(p.z)<1e7)
        or (p.x==0 and p.y==0 and p.z==0) then return end
    p.verified=true
    return ped,p
end

local white,mint,gold,grey=0xf5f8ffff,0x68efd0ff,0xffd26fff,0xb5c3cfff
local function draw(v,trial,marker,keyboard)
    local title="KEY LENTO    /    TACKLE & SUPPLY"..(trial and "    /    FIXTURE ONLY" or "")
    vh.ui.window(title.."    ",.27,.14,.46,function()
        local function line(s,c) vh.ui.label(s.."    ",c or white) end
        if keyboard then line("Y   Browse    H   Talk    U/O   Move    P   Select    B   Back",gold) end
        if v.screen=="closed" then
            line(v.hint and (keyboard and "Y    Open supplier       B    Pause for phone" or "D-pad Right    Open supplier       B    Pause for phone") or v.prompt,mint)
            if v.talk then line((keyboard and "H    " or "D-pad Left    ")..v.talk,gold) end
            if v.notice then line(v.notice,grey) end
            line(marker and "PgUp    Hide map dot" or "Map dot off",grey)
            return
        end
        for i,s in ipairs(v.info) do line(s,i==1 and mint or white) end
        if v.screen=="list" then
            local at=1
            for i,r in ipairs(v.rows) do if r.id==v.focus then at=i end end
            local start=math.max(1,math.min(at-3,#v.rows-7))
            line(("Up / Down     %d of %d"):format(at,#v.rows),grey)
            for i=start,math.min(start+7,#v.rows) do
                local r=v.rows[i]
                line((i==at and ">   " or "     ")..r.label,i==at and gold or r.enabled and white or grey)
            end
            local reason=v.notice or v.rows[at].reason
            if reason then line(reason,gold) end
        elseif v.screen=="talk" then
            for _,r in ipairs(v.rows) do
                line((r.id==v.focus and ">   " or "     ")..r.label,r.id==v.focus and gold or r.enabled and white or grey)
            end
        elseif v.screen=="result" and v.receiptLines then
            for _,s in ipairs(v.receiptLines) do line(s) end
        end
        if v.hint then line(v.hint,mint) end
    end)
end

local keys={up="up",down="down",right="use",a="accept",b="back",left="talk"}
local function navigation(pad)
    local key
    for button,name in pairs(keys) do
        if pad[button] then
            if key then return "chord" end
            key=name
        end
    end
    return key
end

return function(at,radius,trial)
    local owner,marker,retries,last,neutral,screen
    local active,captured,drain,held,menu=false,false,false,false,false
    local events={}
    local page,retryAt
    -- Explicit keyboard fixture for a host without XInput. Never switch devices on disconnect.
    local keyboard=trial and rawget(vh,"club_keyboard")==true
    local letters={up="U",down="O",right="Y",left="H",a="P",b="B"}
    local function controls()
        local pad=vh.pad()
        if not keyboard then return pad end
        if pad and (navigation(pad) or pad.rb or pad.start or pad.back) then return end
        local state={}
        for button,k in pairs(letters) do state[button]=vh.key_down(k) end
        return state
    end
    local function block()
        if keyboard then
            for _,k in pairs(letters) do vh.block_input(k) end
        else vh.block_input("pad") end
    end
    local source=trial and vh.emit and vh.read_file("storefront.lua")
    if source then
        local make=assert(load(source,"=storefront.lua","t"))()
        page=make(vh,"key_lento","KEY LENTO    /    TACKLE & SUPPLY    /    FIXTURE",keyboard)
    end
    local function hide()
        if marker and retries<3 then
            retries=retries+1
            local ok,removed=pcall(vh.marker_remove,marker)
            if ok and removed then marker=nil; vh.log("Supplier dot removed")
            else vh.log("Supplier removal pending",retries) end
        end
    end
    local function release()
        if page then page.close() end
        if captured then
            vh.ui.focus(nil)
            drain=held
        end
        captured,neutral,events=false,nil,{}
    end
    local function pause(reason)
        local wasActive=active
        if active then vh.log("Supplier paused",reason) end
        release()
        active=false
        if wasActive and reason~="ledger" and reason~="disabled" then
            vh.notify("Supplier paused. Close other menus and press Page Down to resume.")
        end
    end
    if trial then vh.notify("Key Lento fixture: Page Down on foot to show the supplier") end
    vh.on("menu_opened",function() menu=true; pause("menu") end)
    vh.on("menu_closed",function() menu=false end)
    local function conflict(pad)
        return menu or not pad or not vh.mouse() or pad.rb or pad.start or pad.back
            or vh.key_down("END") or vh.key_down("ESCAPE") or vh.key_down("UP") or vh.key_down("F10")
    end
    local function frame(usable)
        events={}
        local now,pad=vh.ticks(),controls()
        local gap=last and now-last or 0
        last=now
        local key=pad and navigation(pad)
        if drain and key then block() else drain=false end
        if marker and (retries>0 or vh.key_pressed("PAGEUP") or not usable) then hide() end
        if not usable then pause("ledger"); return end
        local resume=vh.key_pressed("PAGEDOWN")
        if not active and not resume then return end
        if retryAt and now<retryAt then return end
        if page and page.status()=="lost" then
            pause("native page unavailable")
            page,retryAt=nil,now+500
            vh.notify("Native page unavailable. Press Page Down for the Club window.")
            return
        end
        if gap>=450 or gap<0 or conflict(pad) then pause("focus or controls"); return end
        local ped,p=player()
        if not ped or (owner and owner~=ped) or vh.native("PED::IS_PED_RUNNING_MOBILE_PHONE_TASK",ped,false)~=false then
            pause("player or phone")
            return
        end
        if not active then
            owner,active=ped,true
            if not retries and vh.marker_add and vh.marker_remove then
                retries=0
                local ok,id=pcall(vh.marker_add,at,"objective")
                if ok and math.type(id)=="integer" and id~=0 then marker=id end
            end
            vh.log("Supplier active",marker and "objective" or "no dot")
            vh.notify("Key Lento supplier"..(trial and " (fixture)" or "").." - walk to the counter")
        end
        if (p.x-at.x)^2+(p.y-at.y)^2+(p.z-at.z)^2>radius^2 then
            release()
            if key=="up" then pause("phone shortcut") end
            return
        end
        if not captured then
            if key=="up" then pause("phone shortcut"); return end
            if key then neutral=nil; return end
            neutral=neutral or now
            if now-neutral<150 then return end
            held,captured=false,true
        end
        block()
        if page and page.status()=="waiting" then
            held=key~=nil
            return
        end
        if key and not held then
            held=true
            if key=="back" and screen=="closed" then pause("phone"); return end
            if key~="chord" and key~="unused" then
                events={{key=key,down=true},{key=key,down=false}}
            end
        elseif not key then held=false end
    end
    return {
        location=function() return at end,
        position=function()
            if not captured then return end
            local ped,p=player()
            if ped==owner then return p end
        end,
        eligible=function()
            return captured and not conflict(controls())
                and vh.native("PED::IS_PED_RUNNING_MOBILE_PHONE_TASK",owner,false)==false
        end,
        inputs=function() return events end,
        frame=frame,
        paint=function(v)
            if screen~=v.screen then vh.log("Supplier",v.screen,v.notice or v.info[1] or "") end
            screen=v.screen
            if page then
                if captured and screen~="closed" and screen~="talk" then return page.paint(v) end
                page.close()
            end
            if captured and (screen~="closed" or v.prompt) then draw(v,trial,marker,keyboard) end
        end,
        stop=function() pause("disabled"); hide() end,
    }
end
