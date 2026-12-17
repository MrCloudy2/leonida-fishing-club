-- N02 · Deterministic tests of the real ViceHook adapter, core and bindings against fake_vh.
-- Usage: lua5.4 test.lua   (from any directory)
local dir = (arg and arg[0] or ""):match("^(.*)/[^/]*$") or "."
package.path = dir .. "/?.lua;" .. package.path
local I = require("interaction")
local B = require("bindings")
local A = require("vicehook")
local F = require("fake_vh")

local passed, failed = 0, {}
local function case(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1 else failed[#failed + 1] = name .. ": " .. tostring(err) end
end
local function eq(a, b, what)
    if a ~= b then error((what or "value") .. ": expected " .. tostring(b) .. ", got " .. tostring(a), 2) end
end

-- Key Lento two metres ahead of a player facing +y. Generation 1. Synthetic coordinates.
local function setup(o)
    o = o or {}
    local w = F.world()
    local shops = o.shops or {{id = "key_lento", generation = 1, x = 0, y = 2, z = 10, label = "Key Lento",
        services = {browse = true, talk = true}}}
    local m = w:mod(o.folder or "club")
    local got = {}
    local busy = o.busy
    local ad = A.new(m.vh, {owner = o.folder or "club", shops = function() return shops end,
        busy = busy == nil and function() return false end or busy, remap = o.remap, mission = o.mission,
        armed = o.armed, trial_y = o.trial_y,
        on_intent = function(i) got[#got + 1] = i end})
    m.vh.on_frame(function() ad.frame() end)
    local t = {w = w, m = m, ad = ad, got = got, shops = shops}
    function t.run(n, ms) for _ = 1, n or 1 do w:step(ms or 16) end return ad.view end
    function t.pad(k, v) w.pads[1][k] = v end
    function t.hold() t.pad("lt", 1.0); t.run(30) end            -- 480 ms: options visible and armed
    function t.tap(k) t.pad(k, true); t.run(1); t.pad(k, false); t.run(1) end
    function t.kinds() local s = {} for _, i in ipairs(got) do s[#s + 1] = i.kind end return table.concat(s, ",") end
    t.run(12)   -- settle: neutral for 150 ms
    return t
end

case("approach shows the hold prompt, hold shows options", function()
    local t = setup()
    eq(t.ad.view.state, "ready", "state")
    eq(t.m.draws[1], "Hold LT / L2   Key Lento", "prompt")
    t.pad("lt", 1.0); t.run(5)
    eq(t.ad.view.state, "holding")
    t.run(15)
    eq(t.ad.view.state, "options")
    eq(t.w.blocks.pad, 1, "pad navigation captured")
    local text = table.concat(t.m.draws, "|")
    assert(text:find("D%-pad Right   Browse"), text)
    assert(not text:find("Y / Triangle"), "Y is not offered by default")
    assert(text:find("D%-pad Left   Talk"), text)
end)

case("Y is off by default: it browses nothing and the game still sees it", function()
    local t = setup()
    t.hold(); t.tap("y")
    eq(#t.got, 0); eq(t.ad.view.state, "options")
end)

case("trial Y browses with stable id, generation and token; handoff drains Y", function()
    local t = setup({trial_y = true})
    assert(t.m.logs[1]:find("trial: Y browses and also reaches the game"), t.m.logs[1])
    t.hold(); t.run(10)
    t.pad("y", true); t.run(1)
    eq(#t.got, 1); local i = t.got[1]
    eq(i.v, 1); eq(i.kind, "browse"); eq(i.shop, "key_lento"); eq(i.generation, 1); eq(i.token, 1)
    eq(t.ad.view.state, "handoff")
    eq(i.held[1], "browse", "held reported to the consumer")
    -- Nothing about money crosses the boundary.
    for k in pairs(i) do assert(({v=1,kind=1,shop=1,generation=1,token=1,reason=1,device=1,held=1})[k], k) end
    eq(t.w.emitted[#t.w.emitted].name, A.EVENT)
    t.run(30); eq(#t.got, 1, "held Y does not repeat")
    t.pad("y", false); t.pad("lt", 0); t.run(5)
    eq(t.ad.view.state, "handoff", "releasing LT after the choice does not cancel")
    eq(#t.got, 1)
end)

case("D-pad Right browses and Left talks; game never sees the D-pad", function()
    local t = setup()
    t.hold(); t.run(10)
    t.pad("right", true); t.run(1)
    eq(t.got[1].kind, "browse")
    eq(t.w:gameSees("right"), false, "right masked")
    t.ad.closed(t.got[1].token); t.pad("right", false); t.pad("lt", 0); t.run(15)
    t.hold(); t.run(10)
    t.pad("left", true); t.run(1)
    eq(t.got[2].kind, "talk"); eq(t.got[2].token, 2, "new token per session")
end)

case("release before the hold time emits nothing; release with options cancels", function()
    local t = setup()
    t.pad("lt", 1); t.run(8); t.pad("lt", 0); t.run(20)
    eq(#t.got, 0); eq(t.ad.view.state, "ready")
    t.hold(); t.pad("lt", 0); t.run(8)
    eq(t.kinds(), "cancel"); eq(t.got[1].reason, "released")
end)

case("focus already held on arrival never opens options", function()
    local t = setup({shops = {{id = "key_lento", generation = 1, x = 0, y = 20, z = 10, services = {browse = true}}}})
    t.pad("lt", 1); t.run(5)
    t.w.pos.y = 18; t.run(40)
    assert(t.ad.view.state ~= "options" and t.ad.view.state ~= "holding", t.ad.view.state)
    t.pad("lt", 0); t.run(12); t.pad("lt", 1); t.run(20)
    eq(t.ad.view.state, "options")
end)

case("chords are refused until everything is released", function()
    local t = setup()
    t.hold(); t.run(10)
    t.pad("right", true); t.pad("left", true); t.run(3)
    eq(#t.got, 0); eq(t.ad.view.chord, true)
    t.pad("right", false); t.run(2); eq(#t.got, 0, "remaining Left is not an edge")
    t.pad("left", false); t.run(2)
    t.tap("left"); eq(t.kinds(), "talk")
end)

case("an option held when options appear, or pressed too soon, is ignored", function()
    local t = setup()
    t.pad("lt", 1); t.run(3); t.pad("right", true); t.run(20)
    eq(t.ad.view.state, "options"); eq(#t.got, 0)
    t.pad("right", false); t.run(1); t.pad("right", true); t.run(1)
    eq(#t.got, 0, "pressed within arm_ms of release")
    t.pad("right", false); t.run(10); t.tap("right"); eq(t.kinds(), "browse")
end)

case("trigger noise, single-frame dropouts and edge jitter do not flap", function()
    local t = setup()
    local noise = {0.7, 0.5, 0.65, 0.4, 0.62, 0.36, 0.9}
    t.pad("lt", 0.7); t.run(1)
    for i = 1, 30 do t.pad("lt", noise[i % #noise + 1]); t.run(1) end
    eq(t.ad.view.state, "options", "hysteresis holds above release")
    t.pad("lt", 0.1); t.run(2); t.pad("lt", 0.8); t.run(5)
    eq(t.ad.view.state, "options", "32 ms dropout"); eq(#t.got, 0)
    -- Position jitter across the 2.5 m enter radius stays inside the exit margin.
    t.pad("lt", 0); t.run(10); t.got = {}
    local states = {}
    for i = 1, 40 do t.w.pos.y = 2 - (i % 2 == 0 and 2.45 or 2.6); t.run(1); states[t.ad.view.state] = true end
    assert(states.ready and not states.idle, "no flapping at the boundary")
    for i = 1, 40 do t.w:face(i % 2 == 0 and 45 or 60); t.run(1); assert(t.ad.view.state == "ready", "facing jitter") end
end)

case("disconnect cancels; reconnecting with LT held needs a fresh hold", function()
    local t = setup()
    t.hold()
    t.w.pads[1] = false; t.run(1)
    eq(t.kinds(), "cancel"); eq(t.got[1].reason, "controller disconnected")
    eq(t.w.blocks.pad, nil, "no capture without a pad")
    t.w.pads[1] = {lt = 1.0}; t.run(30)
    assert(t.ad.view.state ~= "options", "held through reconnect")
    t.pad("lt", 0); t.run(12); t.hold(); eq(t.ad.view.state, "options")
end)

case("two controllers merge: one player's hold, another's chord is refused", function()
    local t = setup()
    t.w.pads[2] = {}
    t.hold(); t.run(10)
    t.w.pads[2].right = true; t.w.pads[1].left = true; t.run(2)
    eq(#t.got, 0, "merged Right + Left is a chord")
    t.w.pads[2].right = false; t.w.pads[1].left = false; t.run(10)
    t.w.pads[2].right = true; t.run(1)
    eq(t.kinds(), "browse", "second pad acts for the merged player (limitation)")
end)

case("stale generation or removed shop cancels with the old generation", function()
    local t = setup()
    t.hold()
    t.shops[1].generation = 2; t.run(1)
    eq(t.kinds(), "cancel"); eq(t.got[1].generation, 1); eq(t.got[1].reason, "stale shop")
    t.run(20); assert(t.ad.view.state ~= "options", "needs a fresh hold")
    t.pad("lt", 0); t.run(12); t.hold(); t.tap("right")
    eq(t.got[2].generation, 2)
    t.ad.closed(t.got[2].token); t.pad("lt", 0); t.run(12); t.hold()
    table.remove(t.shops, 1); t.run(1)
    eq(t.got[3].kind, "cancel"); eq(t.got[3].reason, "stale shop")
end)

case("handoff: walking away cancels the open menu; wrong token is ignored", function()
    local t = setup()
    t.hold(); t.tap("right")
    eq(t.ad.view.state, "handoff")
    eq(t.ad.closed(99), false)
    t.w:face(180); t.run(5); eq(t.ad.view.state, "handoff", "turning inside a menu is fine")
    t.w.pos.y = -5; t.run(1)
    eq(t.got[2].kind, "cancel"); eq(t.got[2].token, t.got[1].token); eq(t.got[2].reason, "walked away")
    eq(t.ad.closed(t.got[1].token), false, "already over")
end)

case("handoff survives this mod's own menu, not ViceMenu or the phone", function()
    local open = false
    local t = setup({busy = function() return open end})
    t.hold(); t.tap("right"); open = true; t.run(10)
    eq(t.ad.view.state, "handoff")
    t.w:post("menu_opened", {}); t.run(2)
    eq(t.got[2].kind, "cancel"); eq(t.got[2].reason, "ViceMenu")
    local u = setup(); u.hold(); u.tap("right"); u.w.phone = true; u.run(1)
    eq(u.got[2].reason, "phone")
end)

case("closing the menu needs a fresh hold before reopening", function()
    local t = setup()
    t.hold(); t.tap("right")
    eq(t.ad.closed(t.got[1].token), true)
    t.run(30); eq(t.ad.view.state, "blocked", "LT still held")
    t.pad("lt", 0); t.run(12); eq(t.ad.view.state, "ready")
end)

case("overlap picks the most directly faced shop, sticks, and never transfers options", function()
    local shops = {
        {id = "key_lento", generation = 1, x = 0.6, y = 2, z = 10, services = {browse = true, talk = true}},
        {id = "bait_ice", generation = 4, x = -0.6, y = 2, z = 10, services = {browse = true}},
    }
    local t = setup({shops = shops})
    t.w:face(10); t.run(1); eq(t.ad.view.shop, "bait_ice")
    t.w:face(0); t.run(1); eq(t.ad.view.shop, "bait_ice", "sticky while still in the exit cone")
    t.w:face(-30); t.run(1); eq(t.ad.view.shop, "bait_ice", "still sticky")
    t.w:face(-60); t.run(1); eq(t.ad.view.shop, "key_lento", "switches once the first no longer fits")
    t.hold(); eq(t.ad.view.shop, "key_lento")
    t.w:face(80); t.run(1)
    eq(t.kinds(), "cancel"); eq(t.got[1].shop, "key_lento")
    -- Equal geometry: ids break the tie.
    local u = setup({shops = {
        {id = "zeta", generation = 1, x = 0, y = 2, z = 10, services = {browse = true}},
        {id = "alpha", generation = 1, x = 0, y = 2, z = 10, services = {browse = true}}}})
    eq(u.ad.view.shop, "alpha")
end)

case("two mods with the component never show options at once", function()
    local w = F.world()
    local function add(folder, id, x)
        local m = w:mod(folder)
        local got = {}
        local ad = A.new(m.vh, {owner = folder, busy = function() return false end, on_intent = function(i) got[#got + 1] = i end,
            shops = function() return {{id = id, generation = 1, x = x, y = 2, z = 10, services = {browse = true}}} end})
        m.vh.on_frame(function() ad.frame() end)
        return ad, got
    end
    local a, ga = add("club", "key_lento", 0)
    local b, gb = add("cafe", "harbor_cafe", 0.3)
    for _ = 1, 12 do w:step(16) end
    w.pads[1].lt = 1
    local both = false
    for _ = 1, 30 do
        w:step(16)
        if a.view.state == "options" and b.view.state == "options" then both = true end
    end
    assert(not both, "simultaneous options")
    assert(a.view.state == "options" or b.view.state == "options", "one of them shows options")
end)

case("weapons, vehicles, missions, faded screens and unknowns disable capture", function()
    local function blocked(set, why)
        local t = setup()
        set(t)
        t.hold(); t.tap("right")
        eq(#t.got, 0, why); eq(t.w.blocks.pad, nil, why .. " capture")
        assert(t.ad.view.state ~= "options", why)
        return t
    end
    blocked(function(t) t.w.armed = true end, "armed")
    blocked(function(t) t.w.fail["WEAPON::IS_PED_ARMED"] = true end, "armed unknown")
    blocked(function(t) t.w.vehicle = true end, "vehicle")
    blocked(function(t) t.w.flow.ticking = false end, "mission")
    blocked(function(t) t.w.fail.flow = true; t.w.now = t.w.now + 1000 end, "flow unknown")
    blocked(function(t) t.w.faded = true end, "faded")
    blocked(function(t) t.w.mouse = nil end, "window not in front")
    blocked(function(t) t.w.fail["PLAYER::IS_PLAYER_TARGETTING_ANYTHING"] = true end, "target unknown")
    blocked(function(t) t.w.target = 555 end, "another NPC")
    blocked(function(t) t.w.target = 555; t.w.fail["PLAYER::GET_PLAYER_TARGET_ENTITY"] = true end, "target entity unreadable")
    local u = setup({busy = function() return nil end}); u.hold(); eq(u.ad.view.why, "another menu unknown")
    local v = setup({mission = function() return true end}); v.hold(); eq(v.ad.view.why, "mission")
end)

case("focus locked on the shop's own clerk is allowed", function()
    local t = setup({shops = {{id = "key_lento", generation = 1, x = 0, y = 2, z = 10, entity = F.entity(555),
        services = {browse = true, talk = true}}}})
    t.w.target = 555; t.hold(); t.tap("left")
    eq(t.kinds(), "talk")
    -- Any opaque userdata works through ==, as ViceHook's vh.entity does.
    local u = setup({shops = {{id = "key_lento", generation = 1, x = 0, y = 2, z = 10, entity = io.stdout,
        services = {browse = true}}}})
    u.w.target = io.stdout; u.hold(); u.tap("right")
    eq(u.kinds(), "browse")
end)

case("another listed shop's clerk does not unlock this shop", function()
    local shops = {
        {id = "key_lento", generation = 1, x = 0, y = 2, z = 10, services = {browse = true}},
        {id = "harbor_cafe", generation = 1, x = 0, y = -2, z = 10, entity = F.entity(900), services = {browse = true}},
    }
    local t = setup({shops = shops})
    t.w.target = 900; t.hold(); t.tap("right")
    eq(#t.got, 0); eq(t.ad.view.why, "focused on someone else"); eq(t.w.blocks.pad, nil)
    shops[1].entity = F.entity(901); t.pad("lt", 0); t.run(12); t.hold(); t.tap("right")
    eq(#t.got, 0, "a different clerk")
    t.w.target = nil; t.pad("lt", 0); t.run(12); t.hold(); t.tap("right")
    eq(t.kinds(), "browse", "no lock is fine")
end)

case("opt.armed false allows, true or unknown blocks", function()
    local t = setup({armed = function() return false end}); t.hold(); t.tap("right"); eq(t.kinds(), "browse")
    local u = setup({armed = function() return true end}); u.hold(); eq(u.ad.view.why, "armed")
    local v = setup({armed = function() return nil end}); v.hold(); eq(v.ad.view.why, "armed unknown")
    local x = setup({armed = function() error("boom") end}); x.hold(); eq(x.ad.view.why, "armed unknown")
end)

case("a generation change while holding needs a fresh, settled hold", function()
    local t = setup()
    t.pad("lt", 1); t.run(10)
    t.shops[1].generation = 2; t.run(20); t.tap("right")
    eq(#t.got, 0, "no browse for the new generation from the old hold")
    eq(t.ad.view.state, "blocked")
    t.pad("lt", 0); t.run(12); t.hold(); t.tap("right")
    eq(t.got[1].generation, 2)
end)

case("a choice inside the release debounce is refused", function()
    local t = setup()
    t.hold(); t.pad("lt", 0); t.tap("right")
    eq(#t.got, 0, "no browse within 60 ms of release"); t.run(3)
    eq(t.kinds(), "cancel"); eq(t.got[1].reason, "released")
end)

case("keyboard aliases cannot bypass reservations or share actions", function()
    for _, k in ipairs({"0x1B", "0x26", "F04", "0x2D", "0xFF", "0x25"}) do
        local _, why = B.remap(B.PROFILES.keyboard, {browse = {{key = k}}})
        assert(why, k)
    end
    local _, why = B.remap(B.PROFILES.keyboard, {browse={{key="ENTER"}}, talk={{key="RETURN"}}})
    assert(why)
end)

case("unknown key names are refused at remap time", function()
    local _, why = B.remap(B.PROFILES.keyboard, {browse = {{key = "ARROWRIGHT"}}})
    eq(why, "browse: unknown key name ARROWRIGHT")
    for _, k in ipairs({"RIGHT", "BACK", "F13", "NUMPAD5", "K", "0xC3", "PAGEDOWN"}) do eq(B.keyName(k), true, k) end
    for _, k in ipairs({"F25", "0x00", "right", "NUMPAD", ""}) do eq(B.keyName(k), false, k) end
end)

case("ViceMenu, Start, RB and pause gaps abort options", function()
    local t = setup(); t.hold(); t.w:post("menu_opened", {}); t.run(2); eq(t.got[1].reason, "ViceMenu")
    local u = setup(); u.hold(); u.pad("start", true); u.run(1); eq(u.got[1].reason, "controls")
    local v = setup(); v.hold(); v.pad("rb", true); v.run(1); eq(v.got[1].reason, "controls")
    local x = setup(); x.hold(); x.run(1, 600); eq(x.got[1].reason, "paused")
    local y = setup(); y.hold(); y.w.keys.END = true; y.run(1); eq(y.got[1].reason, "controls")
end)

case("B cancels; unoffered talk is refused with a notice", function()
    local t = setup({shops = {{id = "harbor_cafe", generation = 3, x = 0, y = 2, z = 10, services = {browse = true}}}})
    t.hold(); t.pad("left", true); t.run(1)
    eq(#t.got, 0); eq(t.ad.view.notice, "talk not offered here"); t.pad("left", false); t.run(1)
    t.tap("b"); eq(t.kinds(), "cancel"); eq(t.got[1].reason, "back"); eq(t.got[1].generation, 3)
end)

case("counter side: approaching from behind shows nothing", function()
    local t = setup({shops = {{id = "key_lento", generation = 1, x = 0, y = 2, z = 10, front = {x = 0, y = 1},
        services = {browse = true}}}})
    eq(t.ad.view.state, "idle", "player is behind the counter")
    t.w.pos.y = 4; t.w:face(180); t.run(1); eq(t.ad.view.state, "ready")
end)

case("keyboard fallback without a pad: right mouse hold, arrows, keys blocked by name", function()
    local t = setup()
    t.w.pads[1] = false; t.run(15)
    eq(t.ad.view.state, "ready"); eq(t.m.draws[1], "Hold Right mouse   Key Lento")
    t.w.mouse.right = true; t.run(30); eq(t.ad.view.state, "options")
    eq(t.w.blocks.RIGHT, 1); eq(t.w.blocks.LEFT, 1); eq(t.w.blocks.pad, nil)
    t.w.keys.RIGHT = true; t.run(1)
    eq(t.kinds(), "browse"); eq(t.got[1].device, "keyboard")
end)

case("a session stays on the device that started it", function()
    local t = setup()
    t.w.mouse.right = true; t.run(20)
    eq(t.ad.view.state, "options"); eq(t.ad.device, "keyboard")
    t.pad("right", true); t.run(1)
    eq(#t.got, 0, "pad buttons do not act in a keyboard session")
end)

case("remaps: valid ones apply, reserved inputs fall back to the default", function()
    local t = setup({remap = {pad = {talk = {{pad = "x"}}}}})
    t.hold(); t.tap("x"); eq(t.kinds(), "talk")
    local u = setup({remap = {pad = {browse = {{pad = "start"}}}}})
    assert(u.m.logs[1]:find("pad remap refused: browse: reserved pad input start"), u.m.logs[1])
    u.hold(); u.tap("right"); eq(u.kinds(), "browse")
    local ok, why = B.validate(B.remap(B.PROFILES.pad, {talk = {{pad = "up"}}}))
    eq(ok, true, "remap returns the base on failure")
    local _, why2 = B.remap(B.PROFILES.pad, {talk = {{pad = "up"}}}); eq(why2, "talk: reserved pad input up")
    local _, why3 = B.remap(B.PROFILES.pad, {talk = {{pad = "right"}}}); eq(why3, "talk: shares pad:right with browse")
    local _, why4 = B.remap(B.PROFILES.keyboard, {browse = {{key = "ESCAPE"}}}); eq(why4, "browse: reserved key ESCAPE")
    local _, why5 = B.remap(B.PROFILES.pad, {focus = {pad = "lt", press = 0.3, release = 0.5}})
    assert(why5 and why5:find("thresholds"), tostring(why5))
end)

case("game-control focus follows in-game remapping (hypothesis hash supplied by a profile)", function()
    local hash = 0x3FD59E76   -- E01b rod LT prompt action; unarmed focus action is unverified
    local t = setup({remap = {pad = {focus = {control = hash, index = 0}}}})
    t.w.controls = {[hash] = true}; t.run(30)
    eq(t.ad.view.state, "options")
    t.tap("right"); eq(t.kinds(), "browse")
end)

case("stop on unload cancels, unregisters and blocks nothing more", function()
    local t = setup()
    t.hold()
    local out = t.ad.stop("unloaded")
    eq(#out, 1); eq(out[1].kind, "cancel"); eq(out[1].reason, "unloaded")
    local n = 0; for _ in pairs(t.m.handlers) do n = n + 1 end; eq(n, 0, "handlers removed")
    t.run(5); eq(t.w.blocks.pad, nil); eq(#t.m.draws, 0); eq(#t.got, 1)
    eq(#t.ad.stop(), 0, "stop is idempotent")
    local u = setup(); eq(#u.ad.stop(), 0, "nothing visible, nothing to cancel")
end)

case("cleanup: blocks stop the frame options close; draining lapses on release", function()
    local t = setup()
    t.hold(); eq(t.w.blocks.pad, 1)
    t.pad("lt", 0); t.run(5); eq(t.w.blocks.pad, nil)
    t.run(10); t.hold(); t.pad("right", true); t.run(1); eq(t.w.blocks.pad, 1, "choice still held: drained")
    t.run(3); eq(t.w.blocks.pad, 1); t.pad("right", false); t.run(1); eq(t.w.blocks.pad, nil)
end)

case("malformed shops are ignored", function()
    for _, bad in ipairs({{id = "Key Lento", generation = 1}, {id = "a", generation = 0}, {id = "a", generation = 1.5},
        {id = "a", generation = 1, x = 0, y = 0, z = 0 / 0, services = {browse = true}},
        {id = "a", generation = 1, x = 0, y = 0, z = 0, services = {}},
        {id = "a", generation = 1, x = 0, y = 0, z = 0, services = {browse = true}, radius = 50}}) do
        eq(I.target(bad), nil)
    end
    local t = setup({shops = {{id = "Key Lento", generation = 1, x = 0, y = 2, z = 10, services = {browse = true}}}})
    eq(t.ad.view.state, "idle")
end)

case("core is deterministic: identical inputs give identical intents", function()
    local function trace()
        local t = setup()
        t.hold(); t.tap("left"); t.ad.closed(1); t.pad("lt", 0); t.run(12); t.hold(); t.pad("lt", 0); t.run(6)
        local s = {}
        for _, i in ipairs(t.got) do s[#s + 1] = table.concat({i.kind, i.shop, i.generation, i.token, i.reason or ""}, ":") end
        return table.concat(s, " ")
    end
    eq(trace(), trace())
    eq(trace(), "talk:key_lento:1:1: cancel:key_lento:1:2:released")
end)

case("example: Harbor Cafe browses, closes, and a reload invalidates old intents", function()
    local w = F.world()
    local m = w:mod("cafe")
    local cafe = dofile(dir .. "/example/cafe.lua")(m.vh, {enabled = true, adapter = A})
    m.vh.on_frame(function() cafe.frame() end)
    for _ = 1, 12 do w:step(16) end
    w.pads[1].lt = 1; for _ = 1, 30 do w:step(16) end
    w.pads[1].right = true; w:step(16)
    eq(cafe.open().kind, "browse")
    assert(table.concat(m.draws, "|"):find("Guava pastry"), "menu board shown")
    w.pads[1].right = false; w.back = true; w:step(16)
    eq(cafe.open(), nil); eq(cafe.adapter.view.state, "handoff", "closed reported next frame")
    w:step(16); eq(cafe.adapter.view.state, "blocked", "LT still held after closing")
    local gen = cafe.shop.generation
    cafe.stop()
    local m2 = w:mod("cafe2")
    m2.vh.kept, m2.vh.keep = m.vh.kept, m.vh.keep
    local again = dofile(dir .. "/example/cafe.lua")(m2.vh, {enabled = true, adapter = A})
    eq(again.shop.generation, gen + 1, "generation bumps on reload")
end)

case("example: Key Lento routes browse and talk, refusals end the handoff", function()
    local w = F.world()
    local m = w:mod("club")
    local log, accept = {}, true
    local kl = dofile(dir .. "/example/key_lento.lua")(m.vh, {adapter = A,
        location = function() return {x = 0, y = 2, z = 10} end, generation = function() return 7 end,
        busy = function() return false end,
        browse = function(i) log[#log + 1] = "browse" .. i.generation; return accept end,
        talk = function(i) log[#log + 1] = "talk"; return true end,
        cancel = function(i) log[#log + 1] = "cancel:" .. i.reason end})
    m.vh.on_frame(function() kl.frame() end)
    local function step(n) for _ = 1, n do w:step(16) end end
    step(12); w.pads[1].lt = 1; step(30); w.pads[1].right = true; step(1)
    eq(log[1], "browse7")
    w.pads[1].right = false; w.pads[1].lt = 0; w.pos.y = -6; step(2)
    eq(log[2], "cancel:walked away")
    w.pos.y = 0; step(12); accept = false
    w.pads[1].lt = 1; step(30); w.pads[1].right = true; step(1); w.pads[1].right = false
    eq(log[3], "browse7"); step(1)
    assert(#log == 3 and m.logs[#m.logs]:find("browse"), "refused browse: no cancel needed")
    w.pads[1].lt = 0; step(12); w.pads[1].lt = 1; step(30); w.pads[1].left = true; step(1)
    eq(log[4], "talk", "a refused handoff left nothing stuck")
end)

print(("interaction: %d passed, %d failed"):format(passed, #failed))
for _, f in ipairs(failed) do print("  FAIL " .. f) end
os.exit(#failed == 0 and 0 or 1)
