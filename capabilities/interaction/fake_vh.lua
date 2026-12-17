-- A stand-in for the ViceHook 0.13 Lua surface the adapter uses, written from docs/lua-api.md and
-- src/input.cpp at 253970c: vh.pad merges every pad (buttons ORed, the larger trigger wins),
-- block_input("pad") masks only the D-pad, A and B, events reach handlers at the start of the
-- next frame, and vh.emit reaches every mod. One World holds the game; each mod gets its own vh.
local F = {}

-- Entities are opaque vh.entity userdata in 0.13, compared with __eq. Each read returns a new
-- object, so only == (never rawequal or integer checks) can match them.
local ENTITY = {__eq = function(a, b) return a.handle == b.handle end,
    __tostring = function(e) return "entity " .. e.handle end}
function F.entity(handle) return setmetatable({handle = handle}, ENTITY) end

local World = {}
World.__index = World

function F.world()
    local w = setmetatable({now = 1000, pads = {{}}, keys = {}, mouse = {x = 0.5, y = 0.5, inside = true},
        ped = 7, player = 0, pos = {x = 0, y = 0, z = 10}, fwd = {x = 0, y = 1, z = 0},
        dead = false, vehicle = false, foot = true, ragdoll = false, phone = false, faded = false,
        armed = false, target = nil, flow = {running = true, ticking = true, busy = false, active = 3},
        fail = {}, mods = {}, queue = {}, blocks = {}, emitted = {}}, World)
    return w
end

-- Merged pad, as vh.pad() reports it. nil when no pad is connected.
function World:pad()
    local any, out = false, {lt = 0, rt = 0}
    for _, p in ipairs(self.pads) do
        if p then
            any = true
            for k, v in pairs(p) do
                if k == "lt" or k == "rt" then out[k] = math.max(out[k], v) else out[k] = out[k] or v end
            end
        end
    end
    return any and out or nil
end

-- What the game would see from the pad this frame: blocked buttons masked.
function World:gameSees(button)
    local p = self:pad()
    if not p then return false end
    local nav = {up = true, down = true, left = true, right = true, a = true, b = true}
    if nav[button] and self.blocks.pad then return false end
    local v = p[button]
    if button == "lt" or button == "rt" then return (v or 0) > 0.12 end
    return v == true
end

function World:native(name, ...)
    if self.fail[name] then error("native failed: " .. name) end
    local a = {...}
    if name == "PLAYER::PLAYER_PED_ID" then return F.entity(self.ped) end
    if name == "PLAYER::GET_PLAYER_INDEX" then return self.player end
    if name == "ENTITY::IS_ENTITY_DEAD" then return self.dead end
    if name == "PED::IS_PED_IN_ANY_VEHICLE" then assert(#a == 4); return self.vehicle end
    if name == "PED::IS_PED_ON_FOOT" then return self.foot end
    if name == "PED::IS_PED_RAGDOLL" then return self.ragdoll end
    if name == "PED::IS_PED_RUNNING_MOBILE_PHONE_TASK" then return self.phone end
    if name == "CAM::IS_SCREEN_FADED_OUT" then return self.faded end
    if name == "WEAPON::IS_PED_ARMED" then return self.armed end
    if name == "ENTITY::GET_ENTITY_COORDS" then return {x = self.pos.x, y = self.pos.y, z = self.pos.z} end
    if name == "ENTITY::GET_ENTITY_FORWARD_VECTOR" then return {x = self.fwd.x, y = self.fwd.y, z = self.fwd.z} end
    if name == "PLAYER::IS_PLAYER_TARGETTING_ANYTHING" then return self.target ~= nil end
    if name == "PLAYER::GET_PLAYER_TARGET_ENTITY" then
        if not self.target then return false end
        a[2].value = type(self.target) == "number" and F.entity(self.target) or self.target
        return true
    end
    if name == "PAD::IS_CONTROL_PRESSED" then
        return self.controls and self.controls[a[2]] == true or false
    end
    error("unknown native " .. tostring(name))
end

-- Facing as a heading in degrees, 0 = +y, 90 = -x (the game's counter-clockwise convention).
function World:face(deg)
    local r = math.rad(deg)
    self.fwd = {x = -math.sin(r), y = math.cos(r), z = 0}
end

function World:post(name, value) self.queue[#self.queue + 1] = {name = name, value = value} end

-- One game frame: deliver last frame's events, run every mod's on_frame, record blocks.
function World:step(ms)
    self.now = self.now + (ms or 16)
    local q = self.queue
    self.queue = {}
    self.blocks = {}
    for _, m in ipairs(self.mods) do
        for _, e in ipairs(q) do
            for id, h in pairs(m.handlers) do
                if h.name == e.name or h.name == "*" then h.fn(e.name, e.value) end
            end
        end
    end
    for _, m in ipairs(self.mods) do
        m.draws = {}
        if m.frame then m.frame() end
    end
end

function World:mod(folder)
    local w = self
    local m = {handlers = {}, draws = {}, logs = {}, next = 0}
    local vh = {mod = {folder = folder, name = folder}}
    function vh.ticks() return w.now end
    function vh.pad() return w:pad() end
    function vh.mouse() return w.mouse end
    function vh.key_down(k)
        assert(type(k) == "string" and k:match("^[A-Z0-9_]+$"), "unknown key name")
        return w.keys[k] == true
    end
    function vh.block_input(what)
        assert(what == "pad" or what == "keyboard" or what == "mouse" or what:match("^[A-Z0-9_]+$"))
        w.blocks[what] = (w.blocks[what] or 0) + 1
    end
    function vh.native(name, ...) return w:native(name, ...) end
    function vh.buffer(size)
        local b = {size = size}
        function b.entity(self, off) assert(off == 0) return self.value end
        return b
    end
    function vh.flow_state()
        if w.fail.flow then error("flow unreadable") end
        return w.flow
    end
    function vh.on(name, fn) m.next = m.next + 1; m.handlers[m.next] = {name = name, fn = fn}; return m.next end
    function vh.off(id) local had = m.handlers[id] ~= nil; m.handlers[id] = nil; return had end
    function vh.emit(name, value)
        assert(type(name) == "string" and #name <= 128 and name:match("^[%w_:%.%-]+$"))
        w.emitted[#w.emitted + 1] = {from = folder, name = name, value = value}
        w:post(name, value)
        return true
    end
    function vh.log(...)
        local parts = {}
        for i = 1, select("#", ...) do parts[#parts + 1] = tostring(select(i, ...)) end
        m.logs[#m.logs + 1] = table.concat(parts, " ")
    end
    function vh.on_frame(fn) m.frame = fn end
    vh.draw = {
        rect = function() end,
        text = function(t) m.draws[#m.draws + 1] = t end,
    }
    function vh.read_file() return nil end
    -- vh.keep survives a mod reload, not a game restart.
    w.kept = w.kept or {}
    w.kept[folder] = w.kept[folder] or {}
    function vh.keep(k, v) w.kept[folder][k] = v end
    function vh.kept(k) return w.kept[folder][k] end
    -- Minimal vh.ui: windows draw their labels; World.back closes the next window shown (B).
    vh.ui = {
        window = function(title, _, _, _, fn)
            m.draws[#m.draws + 1] = "[" .. title .. "]"
            fn()
            if w.back then w.back = false; return false end
            return true
        end,
        label = function(t) m.draws[#m.draws + 1] = t end,
        focus = function(t) m.focus = t end,
    }
    m.vh = vh
    w.mods[#w.mods + 1] = m
    return m
end

return F
