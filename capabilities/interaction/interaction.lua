-- N02 · Contextual shop interaction core. Pure Lua 5.4, no game or renderer calls.
-- The adapter turns devices and game state into one logical sample per frame. This decides who
-- the player is addressing and emits only browse, talk or cancel intents for a stable shop id and
-- generation. It never prices, pays, writes a ledger or opens a menu itself.
local M = {CONTRACT = "interaction/1", VERSION = 1}

M.DEFAULTS = {
    hold_ms = 250,      -- focus held this long before options appear
    release_ms = 60,    -- focus must stay released this long to count (trigger dropouts)
    arm_ms = 120,       -- option buttons are ignored this long after options appear
    neutral_ms = 150,   -- every bound input released this long before a new hold counts
    gap_ms = 450,       -- a longer frame gap (pause, load, alt-tab) aborts
    radius = 2.5,       -- enter radius when a shop gives none
    exit_margin = 0.6,  -- leave at radius + margin (hysteresis)
    vertical = 1.8,     -- max height difference
    cone_enter = 50,    -- degrees either side of the player's forward vector
    cone_exit = 70,
    near = 0.35,        -- closer than this, facing is not judged
}

local ID = "^[a-z][a-z0-9_]*$"
local function finite(v) return type(v) == "number" and v == v and v > -1e7 and v < 1e7 end

-- A shop as the host registers it. Anything malformed is dropped, never guessed.
function M.target(t)
    if type(t) ~= "table" then return nil, "not a table" end
    local id, gen = rawget(t, "id"), rawget(t, "generation")
    if type(id) ~= "string" or #id > 32 or not id:match(ID) then return nil, "bad id" end
    if math.type(gen) ~= "integer" or gen < 1 then return nil, "bad generation" end
    local x, y, z = rawget(t, "x"), rawget(t, "y"), rawget(t, "z")
    if not (finite(x) and finite(y) and finite(z)) then return nil, "bad position" end
    local r = rawget(t, "radius")
    if r ~= nil and not (finite(r) and r >= 0.5 and r <= 10) then return nil, "bad radius" end
    local s = rawget(t, "services")
    if type(s) ~= "table" then return nil, "no services" end
    local browse, talk = rawget(s, "browse") == true, rawget(s, "talk") == true
    if not browse and not talk then return nil, "no services" end
    local label = rawget(t, "label")
    if label ~= nil and (type(label) ~= "string" or #label > 40) then return nil, "bad label" end
    local front, f = rawget(t, "front"), nil
    if front ~= nil then
        local fx, fy = type(front) == "table" and rawget(front, "x"), type(front) == "table" and rawget(front, "y")
        local n = finite(fx) and finite(fy) and math.sqrt(fx * fx + fy * fy) or 0
        if n < 1e-3 then return nil, "bad front" end
        f = {x = fx / n, y = fy / n}
    end
    -- The clerk: an opaque game entity (ViceHook userdata compared with ==) or an integer handle.
    local entity = rawget(t, "entity")
    local kind = type(entity)
    if entity ~= nil and kind ~= "userdata" and kind ~= "table" and math.type(entity) ~= "integer" then
        return nil, "bad entity"
    end
    return {id = id, generation = gen, x = x + 0.0, y = y + 0.0, z = z + 0.0, radius = r,
        services = {browse = browse, talk = talk}, label = label or id, front = f, entity = entity}
end

local function geometry(cfg, p, t)
    local dx, dy, dz = t.x - p.x, t.y - p.y, t.z - p.z
    local flat = math.sqrt(dx * dx + dy * dy)
    local angle = 0
    if flat >= cfg.near then
        local fn = math.sqrt(p.fx * p.fx + p.fy * p.fy)
        if fn < 1e-3 then return nil end
        local c = (dx * p.fx + dy * p.fy) / (flat * fn)
        angle = math.deg(math.acos(math.max(-1, math.min(1, c))))
    end
    -- Counters with a customer side: the player must stand in front of it.
    local side = not t.front or (-dx * t.front.x - dy * t.front.y) >= -0.05
    return {flat = flat, dz = math.abs(dz), angle = angle, side = side,
        distance = math.sqrt(flat * flat + dz * dz)}
end

local function fits(cfg, g, t, leaving, handoff)
    if not g then return false, "facing" end
    local r = (t.radius or cfg.radius) + (leaving and cfg.exit_margin or 0)
    if g.distance > r or g.dz > cfg.vertical + (leaving and 0.3 or 0) then return false, "walked away" end
    if handoff then return true end
    if not g.side then return false, "behind the counter" end
    if g.angle > (leaving and cfg.cone_exit or cfg.cone_enter) then return false, "facing away" end
    return true
end

local OPTIONS = {"browse", "talk"}
local INPUTS = {"focus", "browse", "talk", "cancel"}

function M.new(cfg)
    local c = {}
    for k, v in pairs(M.DEFAULTS) do c[k] = v end
    for k, v in pairs(cfg or {}) do if M.DEFAULTS[k] ~= nil and finite(v) and v >= 0 then c[k] = v end end
    return setmetatable({cfg = c, state = "idle", token = 0, last = nil, prev = {}, quiet = nil,
        current = nil, session = nil}, {__index = M})
end

-- Everything bound released continuously since `quiet`.
local function settle(self, s, now)
    local any = false
    for _, k in ipairs(INPUTS) do if s[k] then any = true end end
    if any then self.quiet = nil else self.quiet = self.quiet or now end
    return self.quiet and now - self.quiet >= self.cfg.neutral_ms
end

local function intent(self, kind, reason, extra)
    local ses = self.session
    local out = {v = M.VERSION, kind = kind, shop = ses.shop, generation = ses.generation,
        token = ses.token, reason = reason, device = ses.device}
    for k, v in pairs(extra or {}) do out[k] = v end
    return out
end

-- Ends any visible or handed-off session. Cancels only what the player saw.
local function abort(self, out, reason)
    if self.session and (self.state == "options" or self.state == "handoff") then
        out[#out + 1] = intent(self, "cancel", reason)
    end
    self.session, self.why = nil, reason
    if self.state ~= "off" then self.state = "blocked" end
end

local function choose(self, s, targets)
    local p, cfg, best, bestG = s.player, self.cfg, nil, nil
    -- Hysteresis: keep the current shop while it still fits the wider exit bounds.
    if self.current then
        for _, t in ipairs(targets) do
            if t.id == self.current.id and t.generation == self.current.generation then
                local g = geometry(cfg, p, t)
                if fits(cfg, g, t, true) then return t, g end
            end
        end
    end
    for _, t in ipairs(targets) do
        local g = geometry(cfg, p, t)
        if fits(cfg, g, t, false) then
            -- Most directly faced, then nearest, then id: fully deterministic.
            if not best or g.angle < bestG.angle - 1e-9
                or (math.abs(g.angle - bestG.angle) <= 1e-9 and (g.distance < bestG.distance - 1e-9
                or (math.abs(g.distance - bestG.distance) <= 1e-9 and t.id < best.id))) then
                best, bestG = t, g
            end
        end
    end
    return best, bestG
end

local function view(self, t, extra)
    local v = {state = self.state, why = self.why, token = self.session and self.session.token}
    if t then v.shop, v.generation, v.label, v.services = t.id, t.generation, t.label, t.services end
    for k, x in pairs(extra or {}) do v[k] = x end
    return v
end

-- One frame. s = {tick, connected, device, eligible, safe, why, player={x,y,z,fx,fy}, targets,
-- focus, browse, talk, cancel, conflict, locked}. locked: the entity the game's own focus is on,
-- or false for none; only the chosen shop's own clerk may be focused. eligible: every capture check passed (true, else false
-- or nil for unknown). safe: the hard subset that must still hold while a menu is handed off.
-- Returns the view and a list of intents.
function M:frame(s)
    local out, cfg = {}, self.cfg
    if self.state == "off" then return view(self, nil), out end
    local now = s and s.tick
    if math.type(now) ~= "integer" then abort(self, out, "clock"); return view(self, nil), out end
    local gap = self.last and now - self.last or 0
    self.last = now
    local edge = {}
    for _, k in ipairs(INPUTS) do
        edge[k] = s[k] == true and not self.prev[k]
        self.prev[k] = s[k] == true
    end
    local wasNeutral = self.neutral
    local neutral = settle(self, s, now)
    self.neutral = neutral
    if gap < 0 or gap >= cfg.gap_ms then abort(self, out, "paused"); return view(self, nil), out end
    if s.connected ~= true then abort(self, out, "controller disconnected"); return view(self, nil), out end
    if self.session and s.device ~= self.session.device then abort(self, out, "device changed"); return view(self, nil), out end

    local handoff = self.state == "handoff"
    local hard = handoff and s.safe or s.eligible
    if hard ~= true then
        abort(self, out, s.why or "eligibility unknown")
        self.current = nil
        return view(self, nil), out
    end
    if s.conflict and not handoff then abort(self, out, "controls"); return view(self, nil), out end

    local p = s.player
    if type(p) ~= "table" or not (finite(p.x) and finite(p.y) and finite(p.z) and finite(p.fx) and finite(p.fy)) then
        abort(self, out, "position unknown")
        return view(self, nil), out
    end
    local targets = {}
    for _, t in ipairs(type(s.targets) == "table" and s.targets or {}) do
        local ok = M.target(t)
        if ok then targets[#targets + 1] = ok end
    end

    -- An open session belongs to exactly one shop id and generation.
    local ses = self.session
    if ses then
        local live
        for _, t in ipairs(targets) do if t.id == ses.shop then live = t end end
        if not live or live.generation ~= ses.generation then
            abort(self, out, "stale shop"); self.current = nil
            return view(self, nil), out
        end
        local ok, why = fits(cfg, geometry(cfg, p, live), live, true, handoff)
        if not ok then
            abort(self, out, why); self.current = nil
            return view(self, nil), out
        end
        self.current = live
    end

    if handoff then
        -- The consumer owns its menu. Only the buttons still held from the choice are drained.
        local held = {}
        for _, k in ipairs(ses.held) do if s[k] then held[#held + 1] = k end end
        ses.held = held
        return view(self, self.current, {held = held, capture = #held > 0}), out
    end

    local t = ses and self.current or choose(self, s, targets)
    if not t then
        if self.state == "holding" then self.state = "blocked" end
        if self.state ~= "blocked" then self.state = "idle" end
        self.current = nil
        if self.state == "blocked" and neutral then self.state, self.why = "idle", nil end
        return view(self, nil), out
    end
    if self.current and (self.current.id ~= t.id or self.current.generation ~= t.generation) then
        self.why = nil   -- a different shop: earlier reasons no longer apply
    end
    self.current = t
    -- The game may lock its focus on a person. Only this shop's own clerk counts.
    if s.locked ~= nil and s.locked ~= false and not (t.entity ~= nil and s.locked == t.entity) then
        abort(self, out, "focused on someone else")
        return view(self, t), out
    end
    -- A hold belongs to one shop, generation and device. Any change needs a fresh, settled hold.
    if self.state == "holding" and (t.id ~= self.hold.shop or t.generation ~= self.hold.generation
        or s.device ~= self.hold.device) then
        self.state, self.why = "blocked", "shop changed"
        return view(self, t), out
    end

    if self.state == "blocked" then
        if not neutral then return view(self, t), out end
        self.state, self.why = "ready", nil
    end
    if self.state == "idle" then
        -- Arriving with focus or a button already held never counts as a request.
        self.state = neutral and "ready" or "blocked"
        if self.state == "blocked" then return view(self, t), out end
    end

    if self.state == "ready" then
        -- A hold starts only from a settled, fully released controller.
        if edge.focus and wasNeutral and not (s.browse or s.talk or s.cancel) then
            self.state, self.holdAt, self.releasedAt = "holding", now, nil
            self.hold = {shop = t.id, generation = t.generation, device = s.device}
        else
            return view(self, t), out
        end
    end

    if self.state == "holding" then
        if not s.focus then
            self.releasedAt = self.releasedAt or now
            if now - self.releasedAt >= cfg.release_ms then self.state = "ready" end
            return view(self, t, {progress = 0}), out
        end
        self.releasedAt = nil
        local held = now - self.holdAt
        if held < cfg.hold_ms then return view(self, t, {progress = held / cfg.hold_ms}), out end
        self.token = self.token + 1
        self.session = {shop = t.id, generation = t.generation, token = self.token, device = s.device,
            shown = now, armed = false, chord = false}
        self.state = "options"
        self.releasedAt = nil
    end

    -- Options are visible. Every pad navigation button is captured from here on.
    ses = self.session
    if not s.focus then
        self.releasedAt = self.releasedAt or now
        if now - self.releasedAt >= cfg.release_ms then
            abort(self, out, "released")
            return view(self, t), out
        end
    else
        self.releasedAt = nil
    end
    local down = (s.browse and 1 or 0) + (s.talk and 1 or 0) + (s.cancel and 1 or 0)
    if down >= 2 then ses.chord = true end
    if down == 0 then
        ses.chord = false
        if now - ses.shown >= cfg.arm_ms then ses.armed = true end
    end
    local function show(extra)
        extra = extra or {}
        extra.capture, extra.options = true, {}
        for _, k in ipairs(OPTIONS) do
            if t.services[k] then extra.options[#extra.options + 1] = k end
        end
        return view(self, t, extra)
    end
    -- A choice needs focus held right now, not a release still inside its debounce.
    if not ses.armed or ses.chord or not s.focus then return show({chord = ses.chord or nil}), out end
    if edge.cancel then
        abort(self, out, "back")
        return view(self, t), out
    end
    for _, k in ipairs(OPTIONS) do
        if edge[k] then
            if not t.services[k] then return show({notice = k .. " not offered here"}), out end
            local held = {}
            for _, h in ipairs(INPUTS) do if s[h] and h ~= "focus" then held[#held + 1] = h end end
            ses.held = held
            out[#out + 1] = intent(self, k, nil, {held = held})
            self.state = "handoff"
            return view(self, t, {held = held, capture = #held > 0}), out
        end
    end
    return show(), out
end

-- The consumer closed the menu it opened for this token. A new request needs a fresh hold.
function M:closed(token)
    if self.state ~= "handoff" or not self.session or self.session.token ~= token then return false end
    self.session, self.state, self.why = nil, "blocked", nil
    return true
end

-- Unload, disable or host shutdown. Cancels anything the player saw. Final.
function M:stop(reason)
    local out = {}
    abort(self, out, reason or "stopped")
    self.state, self.current = "off", nil
    return out
end

return M
