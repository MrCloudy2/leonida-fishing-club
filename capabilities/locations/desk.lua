-- N03 · One active supplier counter across many sites. Lua 5.4, no I/O, no money.
-- Binds the E02c counter controller to the registry's active site. A new site or generation
-- drops the open counter (an unconfirmed offer simply vanishes) and builds a fresh one. A
-- counter with an unanswered commit is kept only to settle it; no other site opens meanwhile.
-- Every commit effect leaves stamped with the site and generation it was confirmed at.
local D = {}

local Desk = {}
Desk.__index = Desk

-- o = {registry=, counter=<counter module>, shop=, catalogue=, dot_site="key_lento"}
function D.new(o)
    assert(o.registry and o.counter and o.shop and o.catalogue, "registry, counter, shop, catalogue")
    return setmetatable({reg=o.registry, counter=o.counter, shop=o.shop, cat=o.catalogue,
        dot_site=o.dot_site or "key_lento", desk=nil, bound=nil, old=nil, notice=nil, log={}}, Desk)
end

function Desk:note(s) self.log[#self.log+1] = s; if #self.log > 64 then table.remove(self.log, 1) end end

local NAV = {up=true, down=true, accept=true, back=true, pick=true}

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
        self.desk = self.counter.new{shop=self.shop, catalogue=self.cat, counter=act.position, radius=radius}
        self.bound = {site=act.id, generation=act.generation, name=act.name}
        self:note(("bind %s gen %d"):format(act.id, act.generation))
    end
end

-- env: the counter frame (tick, minute, owner, session, state, position, mission, eligible, why).
-- inputs: navigation edges for an open counter. intents: N02 {kind, shop, generation} list.
-- Returns view (nil when no counter), effects (stamped commits), talk (true when Dot may talk).
function Desk:frame(env, inputs, intents)
    local act = self.reg:current()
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
        e.stamp = {site=self.bound.site, generation=self.bound.generation, service="shop"}
    end
    view.title = self.bound.name
    if self.notice and view.screen == "closed" then view.notice = view.notice or self.notice end
    if #keys > 0 then self.notice = nil end
    return view, effects, talk
end

-- The host's answer for a commit (see counter:acknowledge). Routed to whichever counter holds it.
function Desk:acknowledge(token, stored)
    local d = self.desk and self.desk.pending and self.desk.pending.token == token and self.desk
        or self.old and self.old.pending and self.old.pending.token == token and self.old
    if d then d:acknowledge(token, stored) end
end

function Desk:site() return self.bound and self.bound.site end

D.Desk = Desk
return D
