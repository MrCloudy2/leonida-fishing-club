-- N03 · One active supplier counter across many sites. Lua 5.4, no I/O, no money.
-- Binds the E02c counter controller to the registry's active site. A new site or generation
-- drops the open counter (an unconfirmed offer simply vanishes) and builds a fresh one. A
-- counter with an unanswered commit is kept only to settle it; no other site opens meanwhile.
-- Every commit gets a desk-wide id. The site, generation, service, base and exact quote are
-- recorded here, apart from the effect table the host can change. The host must call
-- authorize(effect) before writing and acknowledge(id, stored) once afterwards.
local D = {}

-- Deterministic text of a plain value: tables, strings, numbers, booleans.
local function text(v, depth)
    depth = depth or 0
    assert(depth < 8, "too deep")
    local t = type(v)
    if t == "table" then
        local keys = {}
        for k in pairs(v) do keys[#keys+1] = k end
        table.sort(keys, function(a, b) return type(a)..tostring(a) < type(b)..tostring(b) end)
        local out = {}
        for _, k in ipairs(keys) do out[#out+1] = text(k, depth+1).."="..text(v[k], depth+1) end
        return "{"..table.concat(out, ",").."}"
    elseif t == "string" then return ("%q"):format(v)
    elseif t == "number" then return math.type(v) == "integer" and tostring(v) or ("%.17g"):format(v)
    elseif t == "boolean" then return tostring(v) end
    error("unexpected "..t)
end
D.text = text

local Desk = {}
Desk.__index = Desk

-- o = {registry=, counter=<counter module>, shop=, catalogue=, dot_site="key_lento", tabs=true|nil}
function D.new(o)
    assert(o.registry and o.counter and o.shop and o.catalogue, "registry, counter, shop, catalogue")
    return setmetatable({reg=o.registry, counter=o.counter, shop=o.shop, cat=o.catalogue, tabs=o.tabs == true,
        dot_site=o.dot_site or "key_lento", desk=nil, bound=nil, old=nil, notice=nil, log={},
        serial=0, issued={}}, Desk)
end

function Desk:note(s) self.log[#self.log+1] = s; if #self.log > 64 then table.remove(self.log, 1) end end

-- N05: "use" opens the bound counter (or switches tabs) and "talk" switches tabs back, exactly
-- as on the walk-up supplier. They reach only the counter of the live site and generation.
local NAV = {up=true, down=true, accept=true, back=true, pick=true, next=true, prev=true, use=true, talk=true}

-- Drops the bound counter when the active site or generation moved on.
function Desk:rebind(act)
    local b = self.bound
    if b and (not act or act.id ~= b.site or act.generation ~= b.generation) then
        if self.desk.screen ~= "closed" then
            self.notice = self.desk.offer and "Left "..b.name..". Nothing was sold or bought" or "Left "..b.name
        end
        if self.desk.pending then self.old = self.desk end
        self:note(("unbind %s gen %d%s"):format(b.site, b.generation, self.desk.pending and " (commit pending)" or ""))
        self.desk, self.bound = nil, nil
    end
    if act and act.services.shop and not self.desk and not self.old then
        -- The one Club ledger accepts a sale within shop.supplier.radius; a wider site is capped.
        local radius = math.min(act.radius, self.shop.supplier.radius)
        self.desk = self.counter.new{shop=self.shop, catalogue=self.cat, counter=act.position, radius=radius, services=act.services,
            tabs=self.tabs}
        self.bound = {site=act.id, generation=act.generation, name=act.name}
        self:note(("bind %s gen %d"):format(act.id, act.generation))
    end
end

-- env: the counter frame (tick, minute, owner, session, state, position, mission, eligible, why).
-- inputs: navigation edges for an open counter. intents: N02 {kind, shop, generation} list.
-- Returns view (nil when no counter), effects (stamped commits), talk (true when Dot may talk).
function Desk:frame(env, inputs, intents)
    local act = self.reg:current()
    -- Records whose counter settled or was dropped can no longer be authorized or answered.
    for id, r in pairs(self.issued) do
        if not (r.counter.pending and r.counter.pending.token == r.token) then self.issued[id] = nil end
    end
    self:rebind(act)
    if self.old then
        -- Settle only. Its screen closes on its own once the player is away from its site.
        local _, late = self.old:step(env, {})
        assert(#late == 0, "a settling counter cannot propose")
        if not self.old.pending then
            self.notice = self.old.notice or (self.old.result and self.old.result.text) or self.notice
            self:note("previous commit settled: "..tostring(self.notice))
            self.old = nil
            self:rebind(act)
        end
    end
    local keys, talk = {}, false
    for _, raw in ipairs(intents or {}) do
        local i, why = self.reg:intent(raw)
        if not i then self:note("intent refused: "..tostring(why))
        elseif i.kind == "talk" then
            talk = i.shop == self.dot_site and self.desk ~= nil and self.desk.screen == "closed"
        elseif i.kind == "browse" and self.desk and self.desk.screen == "closed" then
            keys[#keys+1], keys[#keys+2] = {key="use", down=true}, {key="use", down=false}
        elseif i.kind == "cancel" and not i.stale and self.desk and self.desk.screen ~= "closed" then
            keys[#keys+1], keys[#keys+2] = {key="back", down=true}, {key="back", down=false}
        end
    end
    for _, e in ipairs(inputs or {}) do
        if type(e) == "table" and NAV[e.key] then keys[#keys+1] = e end
    end
    if not self.desk then
        if self.old and (intents and #intents > 0) then self.notice = self.counter.WAITING end
        return nil, {}, false
    end
    local view, effects = self.desk:step(env, keys)
    for _, e in ipairs(effects) do
        self.serial = self.serial+1
        self.issued[self.serial] = {counter=self.desk, token=e.token, site=self.bound.site,
            generation=self.bound.generation, service=e.quote.kind, base=e.base, quote=text(e.quote)}
        e.token = self.serial
        -- informational copy only; authorize() never reads it
        e.stamp = {site=self.bound.site, generation=self.bound.generation, service=e.quote.kind}
    end
    view.title = self.bound.name
    if self.notice and view.screen == "closed" then view.notice = view.notice or self.notice end
    if #keys > 0 then self.notice = nil end
    return view, effects, talk
end

-- Before writing: the recorded stamp for this commit, once. The effect's own stamp is ignored;
-- its base and quote must equal what the counter proposed. Returns stamp or nil, reason.
function Desk:authorize(e)
    local r = type(e) == "table" and math.type(e.token) == "integer" and self.issued[e.token]
    if not r then return nil, "unknown commit" end
    if r.authorized then return nil, "already authorized" end
    if r.answered then return nil, "already answered" end
    if not (r.counter.pending and r.counter.pending.token == r.token) then return nil, "commit no longer pending" end
    local ok, q = pcall(text, e.quote)
    if e.base ~= r.base or not ok or q ~= r.quote then return nil, "commit changed" end
    r.authorized = true
    return {site=r.site, generation=r.generation, service=r.service}
end

-- The host's single answer for a commit id. A repeated, unknown or stale id changes nothing.
function Desk:acknowledge(id, stored)
    local r = math.type(id) == "integer" and self.issued[id]
    if not r or r.answered then return false end
    r.answered = true
    if not (r.counter.pending and r.counter.pending.token == r.token) then return false end
    return r.counter:acknowledge(r.token, stored)
end

function Desk:site() return self.bound and self.bound.site end

-- The counter that holds an unanswered commit, if any (the settling one first).
function Desk:pending()
    if self.old and self.old.pending then return self.old end
    if self.desk and self.desk.pending then return self.desk end
end

-- The open counter's screen, "closed" without one.
function Desk:screen() return self.desk and self.desk.screen or "closed" end

D.Desk = Desk
return D
