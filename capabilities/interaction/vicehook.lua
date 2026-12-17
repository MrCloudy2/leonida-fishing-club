-- N02 · ViceHook 0.13 adapter for the interaction core. Script fiber only (call frame() from
-- vh.on_frame). Reads the pad, keys, mouse, a few natives and events. Writes nothing to the game
-- but per-frame input blocks and overlay text. LT is only read, never blocked: the game keeps
-- its own unarmed focus. Every eligibility read that fails or returns an unexpected type is
-- unknown, and unknown disables capture.
--
-- local adapter = A.new(vh, {
--     owner = "club",                               -- this mod, for cross-mod claims
--     shops = function() return {{id="key_lento", generation=1, x=..,y=..,z=.., services={browse=true,talk=true}}} end,
--     busy = function() return false end,           -- REQUIRED: this mod's other menus (true/false)
--     mission = function() return proof() end,      -- optional verified override (true/false/nil)
--     on_intent = function(i) ... end,              -- {v=1, kind, shop, generation, token, reason, held}
-- })
-- vh.on_frame(function() adapter.frame() end)
local A = {CONTRACT = "interaction/1", EVENT = "lfc.interaction.v1", CLAIM = "lfc.interaction.claim.v1"}

local CLAIM_MS, FLOW_MS = 500, 250

-- Modules come from package.loaded (tests), require (ViceHook 0.12+) or the mod folder.
local function module(vh, name)
    if package and package.loaded and type(package.loaded[name]) == "table" then return package.loaded[name] end
    if type(require) == "function" then
        local ok, m = pcall(require, name)
        if ok and type(m) == "table" then return m end
    end
    return assert(load(assert(vh.read_file(name .. ".lua"), name .. ".lua missing"), "=" .. name .. ".lua", "t"))()
end

function A.new(vh, opt)
    opt = opt or {}
    local I = opt.interaction or module(vh, "interaction")
    local B = opt.bindings or module(vh, "bindings")
    local machine = I.new(opt.config)
    local owner = type(opt.owner) == "string" and opt.owner or (vh.mod and vh.mod.folder) or "mod"
    local profiles, notes = {}, {}
    for _, device in ipairs({"pad", "keyboard"}) do
        local base = B.PROFILES[device]
        -- Y to browse leaks to the game in 0.13: only an explicit trial opt-in adds it.
        if device == "pad" and opt.trial_y == true then
            base = B.remap(base, B.TRIAL_Y)
            notes[#notes + 1] = "trial: Y browses and also reaches the game"
        end
        local p, why = base, nil
        if opt.remap and opt.remap[device] then p, why = B.remap(base, opt.remap[device]) end
        if why then notes[#notes + 1] = device .. " remap refused: " .. why end
        profiles[device] = B.reader(p)
    end
    local self = {machine = machine, profiles = profiles, notes = notes, stopped = false}
    for _, n in ipairs(notes) do vh.log("Interaction", n) end

    -- Events arrive at the start of the next frame. Menu state starts closed, as in the Club.
    local menu, claims, handlers = false, {}, {}
    local since -- when this mod's current claim began
    local function on(name, fn) handlers[#handlers + 1] = vh.on(name, fn) end
    on("menu_opened", function() menu = true end)
    on("menu_closed", function() menu = false end)
    on(A.CLAIM, function(_, c)
        if type(c) == "table" and type(c.owner) == "string" and c.owner ~= owner and type(c.shop) == "string" then
            claims[c.owner] = {shop = c.shop, at = vh.ticks(), since = math.type(c.since) == "integer" and c.since or 0}
        end
    end)

    local function call(name, ...)
        local ok, v = pcall(vh.native, name, ...)
        if ok then return v end
    end
    local function bool(name, ...)
        local v = call(name, ...)
        if type(v) == "boolean" then return v end
    end
    local function finite(v) return type(v) == "number" and v == v and v > -1e7 and v < 1e7 end
    local function vec(v)
        if type(v) == "table" and finite(v.x) and finite(v.y) and finite(v.z) then return v end
    end

    local flowAt, flowMission = nil, nil
    local function mission()
        if opt.mission then
            local ok, v = pcall(opt.mission)
            if ok and type(v) == "boolean" then return v end
            return nil
        end
        local now = vh.ticks()
        if not flowAt or now - flowAt >= FLOW_MS or now < flowAt then
            flowAt = now
            local ok, f = pcall(vh.flow_state)
            -- A held flow (ticking false) means a mission. Anything unreadable is unknown.
            flowMission = nil
            if ok and type(f) == "table" and type(f.ticking) == "boolean" then flowMission = not f.ticking end
        end
        return flowMission
    end

    -- The entity the game's own focus is locked on to: an opaque vh.entity (userdata, compared
    -- with ==), false for none, nil when unreadable.
    local function lockedOn()
        local player = call("PLAYER::GET_PLAYER_INDEX")
        if math.type(player) ~= "integer" then return nil end
        local any = bool("PLAYER::IS_PLAYER_TARGETTING_ANYTHING", player)
        if any == nil then return nil end
        if not any then return false end
        local ok, buf = pcall(vh.buffer, 16)
        if not ok or bool("PLAYER::GET_PLAYER_TARGET_ENTITY", player, buf) ~= true then return nil end
        local ok2, e = pcall(function() return buf:entity(0) end)
        if ok2 and e ~= nil and type(e) ~= "boolean" and type(e) ~= "string" then return e end
        return nil
    end

    -- Hard checks hold in every state, including while a handed-off menu is open.
    -- Soft checks guard only capture: aim, other people, this mod's other menus, other mods.
    local function eligibility()
        local ped = call("PLAYER::PLAYER_PED_ID")
        if ped == nil then return nil, nil, "no player" end
        local checks = {
            {"player dead", bool("ENTITY::IS_ENTITY_DEAD", ped), false},
            {"in a vehicle", bool("PED::IS_PED_IN_ANY_VEHICLE", ped, false, false, false), false},
            {"not on foot", bool("PED::IS_PED_ON_FOOT", ped), true},
            {"ragdoll", bool("PED::IS_PED_RAGDOLL", ped), false},
            {"phone", bool("PED::IS_PED_RUNNING_MOBILE_PHONE_TASK", ped, false), false},
            {"screen faded", bool("CAM::IS_SCREEN_FADED_OUT"), false},
            {"mission", mission(), false},
            {"ViceMenu", menu, false},
            {"game window", vh.mouse() ~= nil, true},
        }
        local function judge(list)
            for _, c in ipairs(list) do
                if c[2] == nil then return nil, c[1] .. " unknown" end
                if c[2] ~= c[3] then return false, c[1] end
            end
            return true
        end
        local safe, why = judge(checks)
        local p, f = vec(call("ENTITY::GET_ENTITY_COORDS", ped, true)), vec(call("ENTITY::GET_ENTITY_FORWARD_VECTOR", ped))
        local player = p and f and {x = p.x, y = p.y, z = p.z, fx = f.x, fy = f.y} or nil
        if safe ~= true then return safe, safe, why, player, false end
        local busy
        if type(opt.busy) == "function" then
            local ok, v = pcall(opt.busy)
            if ok and type(v) == "boolean" then busy = v end
        end
        -- Another mod's live claim wins if it is older, or as old and its owner sorts first.
        local now, foreign = vh.ticks(), false
        for name, c in pairs(claims) do
            if now - c.at < CLAIM_MS and now >= c.at then
                if not since or c.since < since or (c.since == since and name < owner) then foreign = true end
            else
                claims[name] = nil
            end
        end
        -- Armed: IS_PED_ARMED(ped, 7) as "any weapon type" is a hypothesis on this build. A host
        -- with a verified reading passes opt.armed(ped). Free aiming is not checked: unarmed LT
        -- may itself count as aiming, and the armed check already keeps weapons out.
        local armed
        if type(opt.armed) == "function" then
            local ok, v = pcall(opt.armed, ped)
            if ok then armed = v end
        else
            armed = bool("WEAPON::IS_PED_ARMED", ped, 7)
        end
        if type(armed) ~= "boolean" then armed = nil end
        local soft = {{"armed", armed, false}, {"another menu", busy, false}, {"another shop prompt", foreign, false}}
        local eligible, why2 = judge(soft)
        -- The core compares the lock with the selected shop's own clerk only.
        local locked = lockedOn()
        if eligible and locked == nil then eligible, why2 = nil, "focus target unknown" end
        return eligible, safe, why2, player, locked
    end

    local function shopList()
        local list = opt.shops
        if type(list) == "function" then
            local ok, v = pcall(list)
            list = ok and v or nil
        end
        return type(list) == "table" and list or {}
    end

    local lastClaim
    local function render(v, reader)
        if opt.render == false then return end
        if type(opt.render) == "function" then return opt.render(v, reader) end
        if not vh.draw or v.state == "idle" or v.state == "off" or v.state == "handoff" or not v.shop then return end
        local lines
        if v.state == "ready" or v.state == "blocked" then
            lines = {("Hold %s   %s"):format(reader.label("focus"), v.label)}
            if v.state == "blocked" and v.why then lines[#lines + 1] = v.why end
        elseif v.state == "holding" then
            lines = {("%s   %s"):format(v.label, string.rep("|", math.floor((v.progress or 0) * 10)))}
        else
            lines = {v.label}
            for _, o in ipairs(v.options or {}) do
                lines[#lines + 1] = ("%s   %s"):format(reader.label(o), o == "browse" and "Browse" or "Talk")
            end
            lines[#lines + 1] = ("Release %s or %s   Cancel"):format(reader.label("focus"), reader.label("cancel"))
            if v.notice then lines[#lines + 1] = v.notice end
        end
        vh.draw.rect(0.38, 0.72, 0.24, 0.03 + 0.03 * #lines, 0x101820c8)
        for i, s in ipairs(lines) do vh.draw.text(s, 0.39, 0.725 + 0.03 * (i - 1), 0.024, i == 1 and 0x68efd0ff or 0xf5f8ffff) end
    end

    local function deliver(list)
        for _, i in ipairs(list) do
            vh.log("Interaction", i.kind, i.shop, i.generation, i.token, i.reason or "")
            if opt.emit ~= false then pcall(vh.emit, A.EVENT, i) end
            if type(opt.on_intent) == "function" then
                local ok, err = pcall(opt.on_intent, i)
                if not ok then vh.log("Interaction consumer failed", tostring(err)) end
            end
        end
    end

    local session -- device bound when a hold starts
    function self.frame()
        if self.stopped then return end
        local pad, mouse = vh.pad(), vh.mouse()
        local raw = {pad = pad, mouse = mouse, key = function(k)
            local ok, v = pcall(vh.key_down, k)
            return ok and v == true
        end, control = function(i, h)
            return bool("PAD::IS_CONTROL_PRESSED", i, h)
        end}
        -- The device: the one bound to an open session, else the pad when present, else keys.
        local device = session or (profiles.pad.present(raw) and "pad") or "keyboard"
        local reader = profiles[device]
        local input = reader.read(raw)
        if device == "pad" and not session and not input.focus then
            local k = profiles.keyboard.read(raw)
            if k.focus then device, reader, input = "keyboard", profiles.keyboard, k end
        end
        local shops = shopList()
        local eligible, safe, why, player, locked = eligibility()
        local view, intents = machine:frame({tick = vh.ticks(), connected = reader.present(raw), device = device,
            eligible = eligible, safe = safe, why = why, player = player, targets = shops,
            focus = input.focus, browse = input.browse, talk = input.talk, cancel = input.cancel,
            conflict = input.conflict, locked = locked})
        session = (view.state == "holding" or view.state == "options" or view.state == "handoff") and device or nil
        self.view, self.device = view, device
        -- Capture: the pad navigation mask and bound keys, only while options are visible or a
        -- choice is still held. Blocks lapse by themselves 500 ms after the last request.
        if view.capture then
            local b = reader.blocks()
            if b.pad then vh.block_input("pad") end
            for _, k in ipairs(b.keys) do vh.block_input(k) end
        end
        if session then
            local now = vh.ticks()
            since = since or now
            if not lastClaim or now - lastClaim >= CLAIM_MS // 2 then
                lastClaim = now
                pcall(vh.emit, A.CLAIM, {owner = owner, shop = view.shop, since = since})
            end
        else
            since, lastClaim = nil, nil
        end
        deliver(intents)
        render(view, reader)
        return view, intents
    end
    -- The consumer closed the menu opened for this token.
    function self.closed(token) return machine:closed(token) end
    -- Unload or disable: cancel what the player saw, drop handlers, block nothing more.
    function self.stop(reason)
        if self.stopped then return {} end
        self.stopped = true
        local out = machine:stop(reason or "unloaded")
        deliver(out)
        for _, id in ipairs(handlers) do pcall(vh.off, id) end
        handlers = {}
        return out
    end
    return self
end

return A
