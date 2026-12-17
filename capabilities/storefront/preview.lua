-- N04 offline preview. Drives the real counter controller (tabs=true) over the merged shop.lua
-- with SYNTHETIC ledgers, lays every scene out with Club/shopview.lua and prints one JSON line
-- per scene and input style: {"name":..,"input":..,"cmds":[..]}. render.py rasterises them.
-- lua5.4 capabilities/storefront/preview.lua > scenes.jsonl   (from the repository root)
-- With the argument "views" it prints the views themselves as one JSON list for pinned.lua.
local mode=...
package.path = "capabilities/shop/?.lua;capabilities/counter/?.lua;"..package.path
local H = require("harness")
local shop, counter, cat = H.shop, H.counter, H.cat
local V = dofile("Club/shopview.lua")

local KEYS = {up="U", down="O", left="H", right="Y", a="P", b="B"}
local SITE = "Key Lento landing"

local function json(v)
    local t = type(v)
    if t == "table" then
        local out = {}
        if #v > 0 or next(v) == nil then
            for i = 1, #v do out[i] = json(v[i]) end
            return "["..table.concat(out, ",").."]"
        end
        for k, x in pairs(v) do out[#out+1] = json(tostring(k))..":"..json(x) end
        table.sort(out)
        return "{"..table.concat(out, ",").."}"
    elseif t == "string" then
        return '"'..v:gsub('[%c"\\]', function(c) return ("\\u%04x"):format(c:byte()) end)..'"'
    elseif t == "number" then
        if math.type(v) == "integer" then return tostring(v) end
        return ("%.6f"):format(v)
    elseif t == "boolean" then return tostring(v) end
    return "null"
end

-- Synthetic ledger: owner, credit, XP, pass, cooler entries {key, oz, legal}.
local KEY = {bluegill=H.BLUEGILL, bass=H.BASS, pickerel=H.PICKEREL, chub="F2ECFE4F3DADC788",
    grunt="20A01E0A3DFB74DF", porgy="4B600D7CC43F914B", parrot="55583DCC6F7F4F4D", snapper="150551C453EA7AF1",
    cobia="14DD6EE78894DBED", hogfish="F9E6D0D00315F95F", grouper="B6A3DAC55A48CBAF", eel="A6DA38950FE0CD06"}
local function ledger(o)
    local s = shop.new(H.OWNER, H.SESSION)
    s.total, s.pending, s.level, s.expiry, s.capacity = o.xp//10, o.credit, o.level or 0, o.expiry or 0, o.capacity or 6
    s.guard = 30
    for i, f in ipairs(o.fish or {}) do
        s.cooler[i] = {id=f[4] or (H.SESSION..":"..(10+i)), key=KEY[f[1]], oz=f[2], legal=f[3] ~= false}
    end
    assert(shop.validate(s, cat), "synthetic ledger")
    return s
end

local SCENES = {}
local function scene(name, state, script, opts)
    SCENES[#SCENES+1] = {name=name, state=state, script=script, opts=opts or {}}
end

local A, B, DOWN, RIGHT = H.A, H.B, H.DOWN, H.USE
local LEFT = {{key="talk", down=true}, {key="talk", down=false}}
local function drive(sc)
    local host = H.host(sc.state)
    local c = counter.new{shop=shop, catalogue=cat, counter=H.COUNTER, tabs=true, services=sc.opts.services}
    local tick, view = 100000, nil
    local api = {}
    function api.frame(inputs, dt, extra)
        tick = tick+(dt or 500)
        local env = H.env(host, tick, extra)
        local effects
        view, effects = c:step(env, inputs or {})
        for _, e in ipairs(effects) do
            if not api.hold then
                local stored = host:apply(e)
                c:acknowledge(e.token, stored)
                view = c:render(H.env(host, tick, extra), nil)
            end
        end
        return view
    end
    function api.focus(id) for _ = 1, 30 do if view.focus == id then return end api.frame(DOWN) end error(id) end
    api.A, api.B, api.DOWN, api.RIGHT, api.LEFT = A, B, DOWN, RIGHT, LEFT
    api.frame(RIGHT)
    sc.script(api)
    return view, tick
end

local fixture = {credit=400, xp=260, level=1, expiry=H.MINUTE-30,
    fish={{"bluegill", 9}, {"chub", 10}, {"bass", 41}, {"pickerel", 20, false, "legacy:111:1"}, {"grunt", 15}}}
scene("sell", ledger(fixture), function(d)
    d.focus("fish:111:11"); d.frame(d.A); d.focus("fish:111:13"); d.frame(d.A); d.focus("fish:111:12")
end)
scene("sell-scroll", ledger{credit=125, xp=480, level=2, expiry=H.MINUTE+5000, capacity=12,
    fish={{"bluegill", 9}, {"chub", 10}, {"bass", 41}, {"grunt", 15}, {"porgy", 13}, {"parrot", 22},
        {"snapper", 70}, {"cobia", 160}, {"hogfish", 48}, {"grouper", 90}, {"eel", 36}}}, function(d)
    d.frame(d.A); d.focus("fish:111:20"); d.frame(d.A)
end)
scene("sell-empty", ledger{credit=245, xp=260, level=1, expiry=H.MINUTE+2000, fish={}}, function(d)
    d.frame(d.LEFT)
end)
scene("licences", ledger{credit=180, xp=260, level=1, expiry=H.MINUTE+3000, fish={{"bass", 40}}}, function(d)
    d.frame(d.RIGHT); d.frame(d.DOWN)
end)
scene("licences-expired", ledger(fixture), function(d) d.frame(d.RIGHT) end)
scene("shortfall", ledger{credit=180, xp=260, level=1, expiry=H.MINUTE+3000, fish={{"bass", 40}}}, function(d)
    d.frame(d.RIGHT); d.frame(d.DOWN); d.frame(d.A)
end)
scene("cooler", ledger(fixture), function(d) d.frame(d.LEFT) end)
scene("cooler-full", ledger{credit=60, xp=510, level=3, expiry=H.MINUTE+9000, capacity=12,
    fish={{"bluegill", 9}, {"cobia", 160}, {"snapper", 70}}}, function(d) d.frame(d.LEFT) end)
scene("confirm-sale", ledger(fixture), function(d)
    d.frame(d.A); d.focus("sell"); d.frame(d.A); d.frame({}, 400)
end)
scene("confirm-pass", ledger(fixture), function(d) d.frame(d.RIGHT); d.frame(d.A); d.frame({}, 400) end)
scene("receipt", ledger(fixture), function(d)
    d.frame(d.A); d.focus("sell"); d.frame(d.A); d.frame(d.A, 400)
end)
scene("pending", ledger(fixture), function(d)
    d.hold = true; d.frame(d.LEFT); d.frame(d.A); d.frame(d.A, 400)
end)
scene("restricted", ledger(fixture), function(d) d.frame(d.RIGHT) end, {services={shop=true, sell=true}, site="Lake Leonida jetty"})

local out, views = {}, {}
for _, sc in ipairs(SCENES) do
    local v, tick = drive(sc)
    for _, input in ipairs({"pad", "keyboard"}) do
        local o = {aspect=16/9, input=input, keys=input == "keyboard" and KEYS or nil, tick=tick,
            shop="Tackle & Supply", site=sc.opts.site or SITE, fixture=true, marker=true}
        out[#out+1] = json({name=sc.name, input=input, cmds=V.layout(v, o), text=counter.text(v)})
        views[#views+1] = {name=sc.name, input=input, view=v, o=o}
    end
    -- N04b: the same scene with room for the wider fallback fonts of the software text path.
    local o = {aspect=16/9, input="pad", tick=tick, shop="Tackle & Supply", site=sc.opts.site or SITE,
        fixture=true, marker=true, wide=true}
    out[#out+1] = json({name=sc.name.."-wide", input="pad", cmds=V.layout(v, o), text=counter.text(v)})
end
-- Approach card and Dot's dialogue, as the supplier and dot.lua hand them over.
local closed = {screen="closed", title="Club tackle counter", info={}, rows={}, prompt="Use the Club counter", hint="Use   Open",
    talk="Talk to Dot"}
local talk = {screen="talk", title="Club tackle counter", info={"Dot Calloway   1/3", "You already fish for us, so here is the job.",
    "Three Bluegill for the cafe by tomorrow evening.", "Keep them legal and bring them to this counter."},
    rows={{id="next", label="Go on", enabled=true}}, focus="next", hint="A   next      B   later"}
for _, x in ipairs({{"approach", closed}, {"talk", talk}}) do
    for _, input in ipairs({"pad", "keyboard"}) do
        local o = {aspect=16/9, input=input, keys=input == "keyboard" and KEYS or nil, tick=0,
            shop="Tackle & Supply", site=SITE, fixture=true, marker=true}
        out[#out+1] = json({name=x[1], input=input, cmds=V.layout(x[2], o), text=counter.text(x[2])})
        views[#views+1] = {name=x[1], input=input, view=x[2], o=o}
    end
end
-- N04b: the hovering world point, far and at the counter, over the same backdrop.
for _, x in ipairs({{"pin-far", 42, false}, {"pin-near", 3, true}}) do
    local cmds = V.pin{aspect=16/9, x=0.62*16/9, y=0.46, distance=x[2], near=x[3], tick=0}
    out[#out+1] = json({name=x[1], input="pad", cmds=cmds, text=x[1]})
end
if mode == "bench" then
    -- Lua cost of one frame per scene: layout plus paint into a no-op draw table, with a
    -- measure that counts its calls (the game's vh.text_width crosses into C each time).
    local nop = {rect=function() end, text=function() end, line=function() end, poly=function() end}
    local worst = 0
    for _, x in ipairs(views) do
        local calls = 0
        local o = {}
        for k, v in pairs(x.o) do o[k] = v end
        o.measure = function(text, size) calls = calls+1; return #text*size*0.5 end
        local n, t0 = 200, os.clock()
        for _ = 1, n do V.paint(V.layout(x.view, o), nop, 16/9) end
        local ms = (os.clock()-t0)*1000/n
        worst = math.max(worst, ms)
        print(("%-14s %-8s %.3f ms  %d measures"):format(x.name, x.input, ms, calls//n))
    end
    print(("worst %.3f ms"):format(worst))
elseif mode == "views" then print(json(views)) else print(table.concat(out, "\n")) end
