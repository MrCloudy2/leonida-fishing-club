-- E01c test host: the Lua side of native.cpp. One Club folder in a temporary directory, the
-- adapter over the merged modules, and the real two-file transport (keep-request.txt from the
-- native side, keep-ack.txt written here by temp file and rename). One command per line on
-- stdin, one reply per line on stdout. SHOW prints the phone or counter to stderr.
-- Run from the repository root: lua5.4 capabilities/keep/integration/host.lua
local W = dofile("capabilities/keep/integration/world.lua")
io.stdout:setvbuf("line")
local w, a, failAck = nil, nil, false

local function phoneLine()
    local p = a:phone()
    local ids = {}
    for _, e in ipairs(p.cooler or {}) do ids[#ids+1] = e.id end
    local o = p.offer
    return ("PHONE %s %s %s"):format(p.balance or "-", #ids > 0 and table.concat(ids, ",") or "-",
        o.enabled and "available" or (o.reason or "-"))
end
local function counterRun(ids)
    local v = W.counter(w, a, ids)
    w.ms = w.ms+400
    local text = a:counterText(v)
    local back = a:counter(W.host(w), {{key="back", down=true}, {key="back", down=false}})
    if back.screen ~= "closed" then a:counter(W.host(w), {{key="back", down=true}, {key="back", down=false}}) end
    return v, text
end

for line in io.lines() do
    local cmd, rest = line:match("^(%u+) ?(.*)$")
    local reply = "OK"
    if cmd == "INIT" then
        local dir, session, gen, total, pending = rest:match("^(%S+) (%d+) (%w+) (%d+) (%d+)$")
        w = W.new{dir=dir, session=session}
        W.seed(w, tonumber(total), tonumber(pending))
        a = W.adapter(w, gen)
        w.files.write("keep-ack.txt", a.auth:hello().."\n")
    elseif cmd == "TIME" then w.ms = tonumber(rest)
    elseif cmd == "MINUTE" then w.minute = rest == "-" and nil or W.MINUTE+tonumber(rest)
    elseif cmd == "OWNER" then
        if rest == "other" then w.owner = W.OTHER elseif rest == "-" then w.owner = nil else w.owner = W.OWNER end
    elseif cmd == "MISSION" then
        if rest == "free" then w.mission = false elseif rest == "mission" then w.mission = true else w.mission = "unknown" end
    elseif cmd == "AREA" then w.area = rest == "yes" or (rest == "-" and "unknown" or false)
    elseif cmd == "STOW" then
        local seq, key, oz = rest:match("^(%d+) (%x+) (%d+)$")
        W.stowed(w, tonumber(seq), key, tonumber(oz))
    elseif cmd == "LAND" then
        local seq, key, oz = rest:match("^(%d+) (%x+) (%d+)$")
        a:landed(tonumber(seq), key, tonumber(oz))
    elseif cmd == "FAILACK" then failAck = rest == "on"
    elseif cmd == "STEP" then
        a:tick()
        local req = w.files.read("keep-request.txt")
        local ack = req and a:request((req:gsub("\n$", "")))
        if ack then
            if failAck then reply = "ACKFAIL" else w.files.write("keep-ack.txt", ack.."\n") end
        end
    elseif cmd == "PHONE" then reply = phoneLine()
    elseif cmd == "PHONEKEEP" then
        local o = a:keepOffer()   -- the button the phone shows; without a ticket there is none
        local ok, why = false, o.reason
        if o.ticket then ok, why = a:phoneKeep(o.ticket) end
        reply = ok and "OK" or ("NO "..tostring(why))
    elseif cmd == "BUY" then
        local v = counterRun({"pass:"..rest, "confirm"})
        reply = v.screen == "result" and ("RESULT "..v.info[1]:gsub("%s+", " ")) or ("NO "..tostring(v.notice))
    elseif cmd == "SELL" then
        local ids = {}
        for id in rest:gmatch("%S+") do ids[#ids+1] = "fish:"..id end
        ids[#ids+1] = "sell"; ids[#ids+1] = "confirm"
        local v = counterRun(ids)
        reply = v.screen == "result" and ("RESULT "..v.info[1]:gsub("%s+", " ").." "..(v.info[2] or ""))
            or ("NO "..tostring(v.notice))
    elseif cmd == "COUNTER" then
        local v = a:counter(W.host(w), {{key="use", down=true}, {key="use", down=false}})
        local fish, credit = {}, v.info[1] and v.info[1]:match("%$(%d+)")
        for _, r in ipairs(v.rows) do if r.id:match("^fish:") then fish[#fish+1] = r.id:sub(6) end end
        reply = ("COUNTER %s %s"):format(credit or "-", #fish > 0 and table.concat(fish, ",") or "-")
        io.stderr:write(a:counterText(v), "\n")
        w.ms = w.ms+400
        a:counter(W.host(w), {{key="back", down=true}, {key="back", down=false}})
    elseif cmd == "SHOW" then io.stderr:write(a:phoneText(), "\n")
    elseif cmd == "STATE" then
        local v = W.ledger(w)
        local s = v and not v.locked and v.state
        local ids = {}
        for _, e in ipairs(s and s.cooler or {}) do ids[#ids+1] = e.id end
        reply = s and ("LEDGER %d %s REVIEW %d"):format(s.pending, #ids > 0 and table.concat(ids, ",") or "-", #a.auth.review)
            or ("LEDGER locked "..tostring(v and v.locked))
    elseif cmd == "RELOAD" then   -- a new Lua load in the same process session
        a:restartLua(rest, w.files.read("keep-request.txt"))
        w.files.write("keep-ack.txt", a.auth:hello().."\n")
    elseif cmd == "RESTART" then  -- a new game process: new session, same Club folder
        local session, gen = rest:match("^(%d+) (%w+)$")
        w.session, w.stows = session, {}
        a = W.adapter(w, gen, w.files.read("keep-request.txt"))
        w.files.write("keep-ack.txt", a.auth:hello().."\n")
    elseif cmd == "QUIT" then break
    else reply = "ERR "..line end
    io.write(reply, "\n")
end
