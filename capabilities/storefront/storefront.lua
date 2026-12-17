-- Optional view of the existing supplier. Only the fixture package installs this file.
local function body(v,title,keyboard)
    local lines={title}
    local function add(s) if s and s~="" then lines[#lines+1]=s end end
    if v.screen=="list" then
        local at=1
        for i,r in ipairs(v.rows) do if r.id==v.focus then at=i end end
        add(v.info[1].."     "..v.info[3])
        add(v.info[2])
        if v.tabs then
            local t={}
            for _,tab in ipairs(v.tabs) do t[#t+1]=tab.id==v.tab and "["..tab.label:upper().."]" or tab.label end
            add((keyboard and "H / Y" or "Left / Right").."     "..table.concat(t,"   "))
        end
        local row=v.rows[at]
        if row then
            add(("%s     %d of %d"):format(keyboard and "U / O" or "Up / Down",at,#v.rows))
            add(row.label)
        else add(v.empty) end
        add(v.notice or row and row.reason)
    else
        local function details(rows)
            if not rows then return end
            for i,s in ipairs(rows) do
                if #rows<=5 or i<=2 or i==#rows then add(s)
                elseif i==3 then add(("+ %d more"):format(#rows-3)) end
            end
        end
        details(v.info)
        details(v.receiptLines)
        add(v.notice)
    end
    add(keyboard and v.hint and v.hint:gsub("^A ", "P "):gsub("Left/Right","H/Y") or v.hint)
    return (table.concat(lines,"|"):gsub('[^ -~]',' '):gsub('[~"\\]',' '))
end

return function(bus,id,title,keyboard)
    assert(id:match("^[a-z0-9_]+$") and #id<=32)
    local generation,revision,text,last,ack,started,blocked
    local function prefix() return id..":"..generation..":"..revision..":" end
    bus.on("Club.Page.reply.v1",function(_,value)
        if not generation then return end
        if value==prefix().."ok" then ack=bus.ticks()
        elseif value==prefix().."blocked" then blocked=true end
    end)
    local function close()
        if generation then
            bus.emit("Club.Page.v1",prefix()..bus.ticks()..":")
            generation,text,ack=nil,nil,nil
        end
    end
    local function status()
        if not generation then return "closed" end
        local elapsed=bus.ticks()-(ack or started)
        if elapsed<0 or elapsed>=350 or blocked then return "lost" end
        if ack and elapsed<175 then return "ready" end
        return "waiting"
    end
    local function paint(v)
        local now=bus.ticks()
        local nextText=body(v,title,keyboard)
        if not generation then
            generation,revision,blocked=now,0,false
            bus.ui.focus(nil)
        end
        if nextText~=text then
            text,revision,ack,started,last=nextText,revision+1,nil,now,nil
        end
        if not last or now-last>=75 then
            last=now
            if not bus.emit("Club.Page.v1",prefix()..now..":"..text) then blocked=true end
        end
    end
    return {paint=paint,status=status,close=close}
end
