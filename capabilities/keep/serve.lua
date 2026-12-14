-- Test-only line server around authority.lua for e2e.cpp. One command per line, one reply per line.
-- Commands: INIT session gen capacity tier owner mission | TIME ms | LAND seq key oz | SET name value
-- REQ line | TICK | PHONE fresh | PHONEKEEP ticket | STATE | RELOAD gen | QUIT. "-" means unknown.
local dir = arg and arg[0] and arg[0]:match("^(.*)/[^/]*$") or "."
local K = dofile(dir .. "/authority.lua")
io.stdout:setvbuf("line")
local w, auth, lastReq = nil, nil, nil
local function opt(v) if v == "-" then return nil end return v end
local function make(gen, baseline)
    auth = K.new({session = w.session, generation = gen, baseline = baseline,
        now = function() return w.now end,
        tierOf = function() return 1 end,
        licenceTier = function() return w.tier end,
        capacity = function() return w.capacity end,
        stored = function() return #w.cooler end,
        store = function(e) w.cooler[#w.cooler + 1] = e; return #w.cooler <= w.capacity end,
        owner = function() return w.owner end,
        mission = function() return w.mission end,
        player = function() return w.player end})
    return auth:hello()
end
for line in io.lines() do
    local cmd, rest = line:match("^(%u+) ?(.*)$")
    local reply = "OK"
    if cmd == "INIT" then
        local s, g, cap, tier, owner, mission, player = rest:match("^(%S+) (%S+) (%S+) (%S+) (%S+) (%S+) (%S+)$")
        w = {session = s, now = 0, cooler = {}, capacity = tonumber(cap), tier = tonumber(opt(tier)),
            owner = opt(owner), mission = opt(mission), player = opt(player)}
        reply = make(g)
    elseif cmd == "TIME" then w.now = tonumber(rest)
    elseif cmd == "LAND" then
        local seq, key, oz = rest:match("^(%d+) (%x+) (%d+)$")
        auth:landed(tonumber(seq), key, tonumber(oz))
    elseif cmd == "SET" then
        local name, value = rest:match("^(%a+) (%S+)$")
        value = opt(value)
        if name == "capacity" or name == "tier" then value = tonumber(value) end
        w[name] = value
    elseif cmd == "REQ" then
        lastReq = rest
        reply = auth:handle(rest) or "NONE"
    elseif cmd == "TICK" then auth:tick()
    elseif cmd == "PHONE" then
        local t, why = auth:phoneTicket(rest)
        reply = t and ("TICKET " .. t) or ("NO " .. why)
    elseif cmd == "PHONEKEEP" then
        local ok, why = auth:phoneKeep(rest)
        reply = ok and "OK" or ("NO " .. why)
    elseif cmd == "STATE" then
        local by = {}
        for _, e in ipairs(w.cooler) do by[#by + 1] = e.by .. ":" .. e.landing .. ":" .. tostring(e.legal) end
        reply = string.format("COOLER %d %s REVIEW %d", #w.cooler, #by > 0 and table.concat(by, ",") or "-", #auth.review)
    elseif cmd == "RELOAD" then reply = make(rest, lastReq)
    elseif cmd == "QUIT" then break
    else reply = "ERR " .. line end
    io.write(reply, "\n")
end
