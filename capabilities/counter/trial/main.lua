-- E02d live supplier counter TRIAL (ViceMenu Lua mod "CounterTrial"). Opt-in: it exists only in the
-- disposable trial profile. It binds the real E02c controller (counter.lua on E02a shop.lua) to a
-- temporary ViceMenu page and a SYNTHETIC in-memory ledger. It never writes the Club, the game
-- wallet, real inventory or any save. Its only file is trial.log in its own folder.
--
-- Owner, session, mission state and eligibility are test values. The counter is placed where the
-- player stands when "Place counter here" is chosen (measured with GET_ENTITY_COORDS), with no map
-- marker, and is forgotten when the script stops.
local function module(name)
    local text = vh.read_file(name)
    if not text then error(name.." missing") end
    return load(text, "="..name, "t")()
end
local shop, counter = module("shop.lua"), module("counter.lua")
local L, selfcheck = module("ledger.lua"), module("selfcheck.lua")
local cat = assert(shop.parse_catalogue(vh.read_file("species.txt"), vh.read_file("guide.txt")))

local lines, dirty = {}, false
local function note(text)
    if #lines >= 4000 then return end
    lines[#lines+1] = vh.ticks().." "..text
    dirty = true
end
local function flush()
    if dirty then vh.write_file("trial.log", table.concat(lines, "\n").."\n"); dirty = false end
end

-- The game clock in game minutes, as Club/main.lua computes it. nil when unavailable.
local function integer(v) return type(v) == "number" and math.tointeger(v) ~= nil end
local function clock()
    local ok, y, m, d, h, n = pcall(function()
        local function get(name) return vh.native("CLOCK::GET_CLOCK_"..name) end
        return get("YEAR"), get("MONTH"), get("DAY_OF_MONTH"), get("HOURS"), get("MINUTES")
    end)
    if not ok or not (integer(y) and integer(m) and integer(d)
        and integer(h) and integer(n)) or y < 1 or m < 0 or m > 11 or d < 1 or d > 31
        or h < 0 or h > 23 or n < 0 or n > 59 then return nil end
    m = m+1
    if m < 3 then y = y-1; m = m+12 end
    return (365*y+y//4-y//100+y//400+(153*(m-3)+2)//5+d)*1440+h*60+n
end

-- The player's position, measured now. nil when any call fails or returns nothing.
local function finite(v) return type(v) == "number" and math.abs(v) < math.huge end
local function measure()
    local ok, me = pcall(vh.native, "PLAYER::PLAYER_PED_ID")
    if not ok or not me or me == 0 then return nil end
    local ok2, at = pcall(vh.native, "ENTITY::GET_ENTITY_COORDS", me, true)
    if not ok2 or type(at) ~= "table" or not (finite(at.x) and finite(at.y) and finite(at.z)) then return nil end
    return {x=at.x, y=at.y, z=at.z, verified=true}, me
end
local function inVehicle(me)
    local ok, v = pcall(vh.native, "PED::IS_PED_IN_ANY_VEHICLE", me, false, false, false)
    if ok and type(v) == "boolean" then return v end
end

local trial = {c=nil, host=nil, spot=nil, unknown=false, queue={}, shown=nil, last=nil}
local page = vh.page("Counter TRIAL (synthetic)")

local function push(k) trial.queue[#trial.queue+1] = {key=k, down=true}; trial.queue[#trial.queue+1] = {key=k, down=false} end
local function pick(id) trial.queue[#trial.queue+1] = {key="pick", id=id} end

local function place()
    local pos = measure()
    if not pos then note("place refused: position unknown"); vh.notify("Counter trial: position unknown"); return end
    local minute = clock()
    trial.queue = {}
    trial.spot = {x=pos.x, y=pos.y, z=pos.z}
    trial.c = counter.new{shop=shop, catalogue=cat, counter=trial.spot}
    trial.host = L.host(shop, L.state(shop, cat, minute))
    trial.shown, trial.last = nil, nil
    note(string.format("placed counter at the measured player position %.2f %.2f %.2f, minute %s, radius %.1f",
        pos.x, pos.y, pos.z, tostring(minute), shop.supplier.radius))
    note("ledger before "..L.summary(shop, trial.host.state))
    vh.notify("Counter trial: counter placed here (synthetic ledger)")
end
local function remove()
    trial.queue, trial.unknown = {}, false
    if trial.c then note("counter removed. ledger at removal "..L.summary(shop, trial.host.state)) end
    trial.c, trial.host, trial.spot, trial.shown = nil, nil, nil, nil
end

local function rebuild(view, metres)
    page:clear()
    page:info("TRIAL · synthetic ledger · nothing is saved, paid or kept")
    page:info("Owner, mission and eligibility are test values")
    if not trial.c then
        page:action("Place counter here", place)
    else
        page:info(metres and string.format("Counter %.0f m away (measured)", metres) or "Counter position: player unknown")
        page:info("== "..view.title.." · "..view.screen)
        for _, l in ipairs(view.info) do page:info(l) end
        if view.screen == "closed" then
            if view.prompt then page:info(view.prompt) end
            page:action("Use the counter", function() push("use") end)
        elseif view.screen == "result" then
            page:action("Continue", function() push("accept") end)
        else
            for _, r in ipairs(view.rows) do
                local id = r.id
                page:action(r.label..(r.enabled and "" or "   ("..(r.reason or "unavailable")..")"), function() pick(id) end)
            end
        end
        if view.notice then page:info("! "..view.notice) end
        page:info("------ trial controls")
        page:toggle("TEST: report position unknown", trial.unknown, function(on)
            trial.unknown = on; note("test toggle position unknown "..tostring(on))
        end)
        page:action("Remove counter", remove)
    end
end

local function frame()
    if not trial.c then
        if trial.shown ~= "none" then rebuild(); trial.shown = "none" end
        flush()
        return
    end
    local pos, me = measure()
    local metres
    if pos then
        local dx, dy, dz = pos.x-trial.spot.x, pos.y-trial.spot.y, pos.z-trial.spot.z
        metres = math.sqrt(dx*dx+dy*dy+dz*dz)
    end
    if trial.unknown then pos = {x=0.0, y=0.0, z=0.0, verified=false} end
    local inside = me and inVehicle(me)
    local env = {tick=vh.ticks(), minute=clock(), owner=L.OWNER, session=L.SESSION, state=trial.host.state,
        position=pos, mission=false, eligible=inside == false,
        why=inside and "Get out of the vehicle" or (inside == nil and "Vehicle state unknown" or nil)}
    local inputs = trial.queue
    trial.queue = {}
    for _, i in ipairs(inputs) do note("input "..i.key..(i.id and (" "..i.id) or "")..(i.down == false and " up" or "")) end
    local view, effects = trial.c:step(env, inputs)
    for _, e in ipairs(effects) do
        local before = L.summary(shop, trial.host.state)
        local stored = trial.host:apply(e)
        trial.c:acknowledge(e.token, stored)
        note("commit "..e.token.." "..counter.describe(e.receipt).." stored="..tostring(stored ~= nil))
        note("  before "..before)
        note("  after  "..L.summary(shop, trial.host.state))
    end
    local text = counter.text(view)
    local shownText = text.."|"..(metres and string.format("%.0f", metres) or "?").."|"..tostring(trial.unknown)
    if text ~= trial.last then
        note("view "..text:gsub("\n", " / "))
        trial.last = text
    end
    if shownText ~= trial.shown then rebuild(view, metres); trial.shown = shownText end
    flush()
end

vh.hotkey("PAGEDOWN", function()
    if not trial.c then place() else push("use") end
    page:open()
end)
vh.on_frame(frame)

note("E02D1 counter trial loaded, ViceHook "..tostring(vh.version and vh.version()))
local failed, results = selfcheck(shop, counter, cat, L, clock(), note)
note(string.format("selfcheck %d of %d failed", failed, #results))
vh.log("counter trial: selfcheck "..(failed == 0 and "passed" or (failed.." failed")))
flush()
