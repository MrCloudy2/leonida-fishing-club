-- QUEST02 · Dot's first delivery inside the Club's Lua state (ViceHook 0.13). Loaded only with
-- the Key Lento supplier. Runs quest.lua on the Club's own ledger view, identity, mission proof
-- and session. Writes only quest.txt. Talk and Shop share the supplier window: Left talks,
-- Right shops. The quest moves only on the ledger's supplier receipts.
return function(ctx)
    local Q=assert(load(assert(vh.read_file("quest.lua")),"=quest.lua","t"))()
    local q=Q.new{shop=ctx.shop,catalogue=ctx.cat,record=vh.read_file("quest.txt")}
    local signals,current,phoneText={},nil,nil
    local function effects(list)
        for _,e in ipairs(list or {}) do
            if e.kind=="save" then
                local ok=pcall(vh.write_file,"quest.txt",e.record) and vh.read_file("quest.txt")==e.record
                vh.log("Quest save",ok and "stored" or "failed",(e.record:gsub("\n","")))
                effects(q:saved(e.token,ok))
            elseif e.kind=="phone" then vh.notify(e.title..": "..e.text)
            elseif e.kind=="notify" then vh.notify(e.text) end
        end
    end
    local d={Q=Q}
    -- A credited, non-mission landing of this session (the first-catch invitation).
    function d.landing(id)
        signals[#signals+1]={session=ctx.session,seq=id,kind="landing",outcome="landed",mission=false}
    end
    function d.talking() return current and current.dialogue~=nil end
    -- Supplier edges: while Dot talks they are hers; otherwise Left at a closed counter talks.
    function d.route(events,closed)
        local quest,counter={},{}
        for _,e in ipairs(events) do
            if d.talking() then
                if e.key~="use" and e.key~="talk" then quest[#quest+1]=e end
            elseif e.key=="talk" and closed then quest[#quest+1]={key="use",down=e.down}
            else counter[#counter+1]=e end   -- N04: Left at an open counter is the previous tab
        end
        return quest,counter
    end
    function d.frame(inputs,atDock,phoneOpen)
        local id=ctx.owner()
        local env={tick=vh.ticks(),minute=ctx.minute(),owner=id,session=ctx.session,ledger=ctx.view(),
            mission=ctx.mission(),at_dock=atDock==true,phone_open=phoneOpen,signals=signals}
        signals={}
        local v,list=q:step(env,inputs)
        current=v
        effects(list)
        local text=v.stage.."\n"..table.concat(d.lines(),"\n")
        if text~=phoneText then
            if phoneText then vh.log("Quest",v.stage,v.paused or "") end
            phoneText=text
            ctx.changed()
        end
        return v
    end
    -- What the supplier window shows: Dot's line, or the counter with the Talk choice added.
    function d.paint(shown)
        local v=current
        if v and v.dialogue then
            local t=v.dialogue
            local rows={}
            for _,r in ipairs(t.rows) do rows[#rows+1]={id=r.id,label=r.label..(r.enabled and "" or "  ("..tostring(r.reason)..")"),enabled=r.enabled} end
            local info={t.speaker..(t.step and "   "..t.step or "")}
            for line in (t.text.." "):gmatch("(.-%S.-)%s") do
                if #info[#info]+#line<60 and #info>1 then info[#info]=info[#info].." "..line else info[#info+1]=line end
            end
            for _,o in ipairs(t.objectives or {}) do
                info[#info+1]=(o.done and "Done   " or "To do   ")..o.text
                if o.why then info[#info+1]="      "..o.why end
            end
            return {screen="talk",info=info,rows=rows,focus=t.focus or (rows[1] and rows[1].id),
                hint=t.hint and t.hint:gsub("A ","A   "):gsub("B ","B   ") or nil}
        end
        if shown and shown.screen=="closed" and v and v.prompt then
            shown.talk=v.prompt
            if v.notice and not shown.notice then shown.notice=v.notice end
        end
        return shown
    end
    -- The phone section (Quests tab) and the ViceMenu lines.
    function d.lines(button)
        local v,out=current,{}
        local function add(s) out[#out+1]=s end
        if not v or v.stage=="new" then return out end
        add("# DOT CALLOWAY   /   "..Q.TITLE:upper()..(ctx.trial and "   /   FIXTURE" or ""))
        if v.paused then add(v.paused) return out end
        if v.phone then add(v.phone.message) end
        if (v.stage=="invited" or v.stage=="declined") and button then
            button("dot-yes","Reply to Dot: I'm in",function() d.pick("reply:accept") end)
            if v.stage=="invited" then button("dot-no","Reply: Not now",function() d.pick("reply:decline") end) end
        end
        for _,o in ipairs(v.objectives or {}) do
            add((o.done and "Done   " or "To do   ")..o.text..(o.why and "\n"..o.why or ""))
        end
        if v.unlock then
            add("# "..v.unlock.name:upper())
            for _,r in ipairs(v.unlock.rows) do add(r.name.."   $"..r.price.."   "..r.place) end
        end
        return out
    end
    function d.pick(id)
        local v,list=q:step({tick=vh.ticks(),minute=ctx.minute(),owner=ctx.owner(),session=ctx.session,
            ledger=ctx.view(),mission=ctx.mission(),at_dock=false,phone_open=true,signals={}},{{key="pick",id=id}})
        current=v
        effects(list)
    end
    return d
end
