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
-- N05: every frame's sample for the location registry: the position (in a vehicle too), the
-- heading and why no counter may open here. Water and swimming block a counter; a failing water
-- or heading native counts as unknown once and is then left off.
local off={}
local function query(name,ped)
    if off[name] then return nil end
    local ok,v=pcall(vh.native,name,ped)
    if ok then return v end
    off[name]=true
    vh.log("Supplier native off",name,tostring(v))
    return nil
end
local function sample()
    local ped=vh.native("PLAYER::PLAYER_PED_ID")
    if not ped then return end
    local p=vh.native("ENTITY::GET_ENTITY_COORDS",ped,true)
    if not p or not (math.abs(p.x)<1e7 and math.abs(p.y)<1e7 and math.abs(p.z)<1e7)
        or (p.x==0 and p.y==0 and p.z==0) then return end
    local at={x=p.x,y=p.y,z=p.z,verified=true}
    local blocked
    if vh.native("PED::IS_PED_IN_ANY_VEHICLE",ped,false,false,false)~=false then blocked="vehicle"
    elseif query("ENTITY::IS_ENTITY_IN_WATER",ped)==true or query("PED::IS_PED_SWIMMING",ped)==true then
        blocked="water"
    end
    -- This title (VODKA, Xbox 1.0.2.1) returns radians: three surveyed walks matched the movement
    -- direction only as radians in the game convention. The registry takes degrees.
    local h=query("ENTITY::GET_ENTITY_HEADING",ped)
    if type(h)~="number" or h~=h or h<-0.01 or h>2*math.pi+0.01 then h=nil else h=math.deg(h)%360 end
    return ped,at,h,blocked
end

local white,mint,gold,grey=0xf5f8ffff,0x68efd0ff,0xffd26fff,0xb5c3cfff
-- Fallback: the Club window from vh.ui. Used when vh.draw is missing or the drawn page failed.
local function draw(v,trial,marker,keys)
    local title="KEY LENTO    /    TACKLE & SUPPLY"..(trial and "    /    FIXTURE ONLY" or "")
    local function key(k,pad) return keys and keys[k] or pad end
    vh.ui.window(title.."    ",.27,.14,.46,function()
        local function line(s,c) vh.ui.label(s.."    ",c or white) end
        if keys then line(("%s   Browse    %s   Talk    %s/%s   Move    %s   Select    %s   Back"):format(
            keys.right,keys.left,keys.up,keys.down,keys.a,keys.b),gold) end
        if v.screen=="closed" then
            line(v.hint and key("right","D-pad Right").."    Open supplier" or v.prompt,mint)
            if v.talk then line(key("left","D-pad Left").."    "..v.talk,gold) end
            if v.notice then line(v.notice,grey) end
            line(marker and "PgUp    Hide map dot" or "Map dot off",grey)
            return
        end
        if v.tabs then
            local t={}
            for _,tab in ipairs(v.tabs) do
                local s=tab.label:upper()..(tab.count>0 and " "..tab.count or "")..(tab.offered and "" or " (closed)")
                t[#t+1]=tab.id==v.tab and "[ "..s.." ]" or s
            end
            line(key("left","Left").."  <   "..table.concat(t,"   ").."   >  "..key("right","Right"),gold)
        end
        for i,s in ipairs(v.info) do line(s,i==1 and mint or white) end
        if v.empty then line(v.empty,grey) end
        if v.screen=="list" and #v.rows>0 then
            local at=1
            for i,r in ipairs(v.rows) do if r.id==v.focus then at=i end end
            local start=math.max(1,math.min(at-3,#v.rows-7))
            line(("%s / %s     %d of %d"):format(key("up","Up"),key("down","Down"),at,#v.rows),grey)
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
        if v.hint then
            local h=v.hint
            if keys then h=h:gsub("^A ",keys.a.." "):gsub("  B  ","  "..keys.b.."  "):gsub("^B ",keys.b.." ")
                :gsub("Left/Right",keys.left.."/"..keys.right) end
            line(h,mint)
        end
    end)
end

-- Bench keys. keys.txt ("keys v1" then lines like "up=U") may rebind them. Only single
-- letters or digits, all different, none of the movement keys or the fixture's own keys.
local LETTERS={up="U",down="O",right="Y",left="H",a="P",b="B"}
local RESERVED={W=true,A=true,S=true,D=true}
local function bindings(text)
    local keys={}
    for k,v in pairs(LETTERS) do keys[k]=v end
    if type(text)~="string" then return keys end
    local lines,changed={},{}
    for l in (text:gsub("\r","").."\n"):gmatch("([^\n]*)\n") do
        l=l:match("^%s*(.-)%s*$")
        if l~="" and l:sub(1,1)~="#" then lines[#lines+1]=l end
    end
    if lines[1]~="keys v1" then vh.log("keys.txt ignored: header"); return keys end
    for i=2,#lines do
        local name,key=lines[i]:match("^(%a+)%s*=%s*(%w)$")
        key=key and key:upper()
        if not name or not LETTERS[name] or changed[name] or RESERVED[key] then
            vh.log("keys.txt ignored: line",i); return bindings(nil)
        end
        changed[name],keys[name]=true,key
    end
    local seen={}
    for _,k in pairs(keys) do
        if seen[k] then vh.log("keys.txt ignored: duplicate",k); return bindings(nil) end
        seen[k]=true
    end
    return keys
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

-- place = {reg=, glue=, marks=, points=} from the Club's locations(): the registry picks the
-- counter, the glue keeps it and the map markers in step every frame.
return function(place,trial)
    local reg,glue,marks=place.reg,place.glue,place.marks
    local owner,last,neutral,screen,act,hidden,started,stopped
    local home=reg:get("key_lento").position
    local active,captured,drain,held,menu=false,false,false,false,false
    -- N04b: the supplier starts and comes back by itself once nothing has conflicted for a second.
    -- The approach card remains visible while the player is at the door.
    local quiet,where
    local RESUME_MS=1000
    local events={}
    local page,retryAt
    -- Explicit keyboard fixture for a host without XInput. Never switch devices on disconnect.
    local keyboard=trial and rawget(vh,"club_keyboard")==true
    local letters=keyboard and bindings(vh.read_file("keys.txt")) or LETTERS
    -- N04 drawn storefront on ViceHook's overlay. Needs every vh.draw call the layout issues.
    local look,lookFailed,drawn
    local d=rawget(vh,"draw")
    if type(d)=="table" and type(d.rect)=="function" and type(d.text)=="function" and type(d.line)=="function"
        and type(d.poly)=="function" then
        local text=vh.read_file("shopview.lua")
        local fn=text and load(text,"=shopview.lua","t")
        local ok,m=false,nil
        if fn then ok,m=pcall(fn) end
        if ok and type(m)=="table" and type(m.layout)=="function" then look=m end
    end
    local ASPECT=16/9
    -- UI01: Club/theme.txt says Leonida or Classic. Read at most once a second, never per frame.
    local themeAt,themeNow=-1e9,"Classic"
    local function themeName()
        local now=vh.ticks()
        if now-themeAt>=1000 then
            themeAt=now
            local ok,t=pcall(vh.read_file,"theme.txt")
            themeNow=(ok and type(t)=="string" and t:match("^%s*Leonida%f[%A]")) and "Leonida" or "Classic"
        end
        return themeNow
    end
    -- The counter's name: Dealer 9 and the Clubhouse in the Leonida trip look.
    local function shopName(id)
        if themeName()=="Leonida" and rawget(vh,"club_trip") then
            return id=="port_gellhorn" and "Dealer 9" or "Clubhouse"
        end
        return "Tackle & Supply"
    end
    -- vh.text_width measures font 0 only, and each call crosses into the game's text code. Results
    -- are kept until the window changes size (a probe once a second). Other fonts are scaled from
    -- font 0 but never below look.WIDE: a system without Bahnschrift (Wine) draws a wider fallback.
    local widths,probe,probedAt,count,gdi={},nil,nil,0,false
    -- GDI measures whole pixels, so every width is a multiple of 1/window width; DirectWrite's
    -- are not. Only the GDI path (Wine) lacks Bahnschrift.
    local function whole()
        local vals={}
        for _,t in ipairs({{"Tackle & Supply 0123",0.05},{"MMMM",0.031},{"il1 :",0.0177},{"Licences",0.0245}}) do
            local ok,w=pcall(vh.text_width,t[1],t[2])
            if not ok or type(w)~="number" or w<=0 or w>=1 then return false end
            vals[#vals+1]=w
        end
        for px=640,8192 do
            local all=true
            for _,w in ipairs(vals) do
                local n=w*px
                if math.abs(n-math.floor(n+0.5))>0.002 then all=false; break end
            end
            if all then return true end
        end
        return false
    end
    local function measure(text,size,font)
        if type(vh.text_width)~="function" then return nil end
        local now=vh.ticks()
        if not probedAt or now-probedAt>1000 or now<probedAt then
            probedAt=now
            local ok,w=pcall(vh.text_width,"Tackle & Supply 0123",0.05)
            w=ok and type(w)=="number" and w or 0
            if w~=probe then
                probe,widths,count=w,{},0
                local was=gdi
                gdi=w>0 and whole()
                if gdi~=was then vh.log("Supplier text widths",gdi and "whole pixels (wide fallback)" or "fractional") end
            end
        end
        local key=size.."\0"..text
        local w=widths[key]
        if w==nil then
            local ok,m=pcall(vh.text_width,text,size)
            w=ok and type(m)=="number" and m>0 and m or false
            if count<4000 then widths[key],count=w,count+1 end
        end
        if not w then return nil end
        local scale=look.SCALE and look.SCALE[font] or 1
        if gdi and font>=2 and font<=4 and look.WIDE then scale=math.max(scale,look.WIDE) end
        return w*ASPECT*scale
    end
    -- The counter's spot projected onto the screen, or nil. A failing native turns it off.
    local project,projectOff
    local function screenAt(p)
        if projectOff or type(vh.buffer)~="function" then return end
        project=project or {vh.buffer(16),vh.buffer(16)}
        local ok,on=pcall(vh.native,"GRAPHICS::GET_SCREEN_COORD_FROM_WORLD_COORD",p,project[1],project[2])
        if not ok then projectOff=true; vh.log("Supplier world point off",tostring(on)); return end
        if on~=true then return end
        local x,y=project[1]:f32(0),project[2]:f32(0)
        if x>0.02 and x<0.98 and y>0.04 and y<0.96 then return x,y end
    end
    local perf=trial and type(os)=="table" and type(os.clock)=="function" and {n=0,sum=0,max=0} or nil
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
    -- One marker per enabled, measured site, from markers.lua only. Page Up hides them all.
    if marks then marks.want=function() return hidden and {} or (place.destinations or place.points)() end end
    local function marker() return marks and #marks:status().shown>0 or nil end
    -- Fixture survey: a player standing still for 1.5 s is logged once per spot, so the owner can
    -- choose a counter by standing at it. Position, heading, water and interior. Log only.
    local still,surveyed
    local function survey(ped,p,h,blocked,now)
        if not trial then return end
        if not still or (p.x-still.x)^2+(p.y-still.y)^2+(p.z-still.z)^2>0.04 then still={x=p.x,y=p.y,z=p.z,t=now}; return end
        if now-still.t<1500 then return end
        local turned=surveyed and h and surveyed.h and math.abs((h-surveyed.h+180)%360-180)>20
        if surveyed and (p.x-surveyed.x)^2+(p.y-surveyed.y)^2+(p.z-surveyed.z)^2<0.25 and not turned then return end
        surveyed={x=p.x,y=p.y,z=p.z,h=h}
        vh.log(("Site survey %.3f %.3f %.3f heading %s water %s interior %s room %s active %s"):format(p.x,p.y,p.z,
            h and ("%.1f"):format(h) or "?",tostring(blocked=="water"),tostring(query("INTERIOR::GET_INTERIOR_FROM_ENTITY",ped)),
            tostring(query("INTERIOR::GET_ROOM_KEY_FROM_ENTITY",ped)),act and act.id or "-"))
    end
    local function release()
        if page then page.close() end
        drawn=false
        if captured then
            vh.ui.focus(nil)
            drain=held
        end
        captured,neutral,events=false,nil,{}
    end
    local function pause(reason)
        if active then vh.log("Supplier paused",reason) end
        release()
        active,quiet=false,nil
    end
    if trial and not place.destinations then vh.notify("Key Lento fixture: follow the fish-store dot to the counter") end
    vh.on("menu_opened",function() menu=true; pause("menu") end)
    vh.on("menu_closed",function() menu=false end)
    local function conflict(pad)
        -- N05: the game takes the pad without window focus (Wine), so focus only counts for the
        -- keyboard bench. On a pad the card stays whenever the player stands at the counter.
        return menu or not pad or (keyboard and not vh.mouse()) or pad.rb or pad.start or pad.back
            or vh.key_down("END") or vh.key_down("ESCAPE") or vh.key_down("UP") or vh.key_down("F10")
    end
    local function frame(usable)
        events={}
        local now,pad=vh.ticks(),controls()
        local gap=last and now-last or 0
        last=now
        local key=pad and navigation(pad)
        if drain and key then block() else drain=false end
        if vh.key_pressed("PAGEUP") and not hidden then hidden=true; vh.log("Supplier markers hidden") end
        if not usable then
            pause("ledger")
            if not stopped then stopped=true; glue.stop() end
            act=nil
            return
        end
        stopped=false
        -- The registry and markers follow the player every frame, paused or not.
        local ped0,p0,h0,blocked0=sample()
        local was=act and act.id..":"..act.generation
        act=glue.frame(p0,h0,blocked0)
        if marks and #marks.log>0 then
            for _,l in ipairs(marks.log) do vh.log("Supplier marker",l) end
            marks.log={}
        end
        local is=act and act.id..":"..act.generation
        if is~=was then
            vh.log("Supplier site",act and act.id or "none","gen",reg.generation,act and ("%.2f m"):format(act.metres or -1) or "",
                blocked0 or "")
        end
        if ped0 and p0 then survey(ped0,p0,h0,blocked0,now) end
        local resume=vh.key_pressed("PAGEDOWN")
        if retryAt and now<retryAt then return end
        if page and page.status()=="lost" then
            pause("native page unavailable")
            page,retryAt=nil,now+500
            vh.notify("Native page unavailable. Press Page Down for the Club window.")
            return
        end
        where=nil
        if gap>=450 or gap<0 or conflict(pad) then pause("focus or controls"); return end
        local ped,p=player()
        if not ped or (owner and owner~=ped) or vh.native("PED::IS_PED_RUNNING_MOBILE_PHONE_TASK",ped,false)~=false then
            pause("player or phone")
            return
        end
        if not active then
            quiet=quiet or now
            if not resume and now-quiet<RESUME_MS then return end
            local first=not started
            owner,active,started=ped,true,true
            vh.log(first and "Supplier active" or "Supplier resumed")
            if first and not place.destinations then vh.notify("Key Lento supplier"..(trial and " (fixture)" or "").." - walk to the counter") end
        end
        where=p
        -- The registry's hysteresis keeps a site a little beyond its radius; the counter itself
        -- (and its focus) needs the player within the radius, capped at the ledger's limit.
        if not act or not act.services.shop or not act.metres or act.metres>math.min(act.radius,place.cap or 4) then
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
            -- N05: B at the approach card does nothing; the card always shows at the counter.
            if key=="back" and screen=="closed" then return end
            if key~="chord" and key~="unused" then
                events={{key=key,down=true},{key=key,down=false}}
            end
        elseif not key then held=false end
    end
    return {
        location=function() return home end,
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
            local t0=perf and os.clock()
            -- A hovering point over the counter, like the game's own shops, while walking up to it.
            if look and look.pin and not lookFailed and active and where and not page
                and (not captured or (screen=="closed" and not v.prompt)) then
                -- The nearest enabled, measured counter, at its own pin height.
                local at,d
                for _,s in ipairs(place.points()) do
                    local q=s.position
                    local e=math.sqrt((where.x-q.x)^2+(where.y-q.y)^2+(where.z-q.z)^2)
                    if not d or e<d then at,d=s,e end
                end
                local radius=at and reg:get(at.id).radius or 4
                -- Hidden at the counter itself, where the approach card takes over.
                if at and d<90 and d>radius*1.5 and not (act and act.id==at.id) then
                    local q=at.position
                    local x,y=screenAt({x=q.x,y=q.y,z=q.z+(at.pin or 1.1)})
                    if x then
                        local ok,err=pcall(function()
                            look.paint(look.pin{aspect=ASPECT,x=x*ASPECT,y=y,distance=d,near=d<=radius*3,
                                theme=themeName(),dealer=at.id=="port_gellhorn" or nil,shop=shopName(at.id),
                                tick=vh.ticks(),measure=measure},vh.draw,ASPECT)
                        end)
                        if not ok then lookFailed=true; vh.log("Drawn storefront failed, using the Club window",tostring(err)) end
                    end
                end
            end
            local function timed()
                if not perf then return end
                local ms=(os.clock()-t0)*1000
                perf.n,perf.sum,perf.max=perf.n+1,perf.sum+ms,math.max(perf.max,ms)
                if perf.n>=600 then
                    vh.log(("Supplier draw ms avg %.2f max %.2f over %d frames"):format(perf.sum/perf.n,perf.max,perf.n))
                    perf.n,perf.sum,perf.max=0,0,0
                end
            end
            if page then
                if captured and screen~="closed" and screen~="talk" then return page.paint(v) end
                page.close()
            end
            if not captured or (screen=="closed" and not v.prompt) then return end
            if look and not lookFailed then
                -- A vh.ui window left focused would steer the keys; the drawn page never takes them.
                if not drawn then
                    if type(vh.ui)=="table" and type(vh.ui.focus)=="function" then vh.ui.focus(nil) end
                    drawn=true
                end
                local ok,err=pcall(function()
                    look.paint(look.layout(v,{aspect=ASPECT,input=keyboard and "keyboard" or "pad",
                        keys=keyboard and letters or nil,measure=measure,tick=vh.ticks(),wide=gdi or nil,
                        shop=shopName(act and act.id),
                        site=themeName()=="Leonida" and act and act.id=="port_gellhorn" and "Port Gellhorn"
                            or act and act.name or v.title,fixture=trial or nil,
                        marker=marker(),theme=themeName(),dealer=act and act.id=="port_gellhorn" or nil}),vh.draw,ASPECT)
                end)
                timed()
                if ok then return end
                lookFailed=true
                vh.log("Drawn storefront failed, using the Club window",tostring(err))
            end
            draw(v,trial,marker(),keyboard and letters or nil)
        end,
        stop=function() pause("disabled"); if not stopped then stopped=true; glue.stop() end end,
    }
end
