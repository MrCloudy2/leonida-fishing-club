-- N03 · Supplier location registry. Lua 5.4, no I/O, no game calls, no money.
-- Holds the supplier sites, picks at most one active site from a measured player position
-- and stamps every quote and intent with the site's stable id and generation. Loadable with
-- ViceHook's text-only load(): no require, no globals.
local R = {VERSION = 1}

R.ID = "^[a-z][a-z0-9_]*$"
R.MAX_ID = 32
R.MAX_NAME = 40
R.SERVICES = {shop=true, sell=true, pass=true, upgrade=true, talk=true}
R.RADIUS = {default=4.0, min=1.0, max=12.0}       -- horizontal metres
R.VERTICAL = {default=2.5, min=0.5, max=10.0}     -- |dz| metres: a deck above or a road below
-- N05 · natural approach. facing: compass heading (game convention, 0 north, 90 west) from the
-- counter toward its customers. arc: how far either side of it a customer may stand. look: how
-- far the player's own heading may turn away from the counter on entry. pin: hovering point and
-- marker height above the counter. A site without facing accepts every side.
R.ARC = {default=180.0, min=10.0, max=180.0}
R.LOOK = {default=180.0, min=15.0, max=180.0}
R.PIN = {default=1.1, min=0.0, max=4.0}
R.EXIT_ARC = 20.0     -- an active site stays until arc + EXIT_ARC
R.EXIT = 1.5          -- hysteresis: an active site stays until radius + EXIT ...
R.EXIT_VERTICAL = 0.5 -- ... or vertical + EXIT_VERTICAL
R.TIE = 1e-6          -- equal distances within this pick the smaller id
R.GAP_MS = 1000       -- a longer silence (pause, load screen) invalidates
R.JUMP = 40.0         -- metres between consecutive samples counted as travel, whatever the time
R.SPEED = 90.0        -- metres per second above which a move is travel (fast travel, teleport)
R.MAX_COUNT = 2^53

local function finite(v) return type(v) == "number" and v == v and v > -1e7 and v < 1e7 end
-- Smallest angle between two headings, 0..180.
local function turn(a, b) local d = (a-b) % 360; return d > 180 and 360-d or d end
R.turn = turn
-- Heading (game convention) of the direction dx, dy: 0 is +y, 90 is -x.
local function heading(dx, dy) return math.deg(math.atan(-dx, dy)) % 360 end
R.heading = heading

local function point(p)
    if type(p) ~= "table" then return nil end
    local x, y, z = rawget(p, "x"), rawget(p, "y"), rawget(p, "z")
    if finite(x) and finite(y) and finite(z) then return {x=x+0.0, y=y+0.0, z=z+0.0} end
end
R.point = point

local function copy(t)
    if type(t) ~= "table" then return t end
    local n = {}
    for k, v in pairs(t) do n[k] = copy(v) end
    return n
end

local function bounded(v, spec)
    if v == nil then return spec.default end
    if finite(v) and v >= spec.min and v <= spec.max then return v+0.0 end
end

-- One catalogue entry, checked and copied. Returns site or nil, reason.
-- {id=, name=, services={shop=true,...}, radius=, vertical=, position={x,y,z}|nil,
--  synthetic=true|nil, measured=true|nil, enabled=true|false, source=}
function R.site(def)
    if type(def) ~= "table" then return nil, "site must be a table" end
    local id = def.id
    if type(id) ~= "string" or #id > R.MAX_ID or not id:match(R.ID) then return nil, "bad site id" end
    local name = def.name
    if type(name) ~= "string" or #name == 0 or #name > R.MAX_NAME then return nil, id..": bad name" end
    local services = {}
    for k, v in pairs(def.services or {shop=true}) do
        if not R.SERVICES[k] or v ~= true then return nil, id..": unknown service "..tostring(k) end
        services[k] = true
    end
    if services.sell or services.pass or services.upgrade then services.shop = true end
    local radius = bounded(def.radius, R.RADIUS)
    local vertical = bounded(def.vertical, R.VERTICAL)
    if not radius then return nil, id..": radius out of range" end
    if not vertical then return nil, id..": vertical out of range" end
    local position
    if def.position ~= nil then
        position = point(def.position)
        if not position then return nil, id..": bad position" end
    end
    if def.synthetic and def.measured then return nil, id..": synthetic and measured" end
    local facing
    if def.facing ~= nil then
        if not finite(def.facing) or def.facing < 0 or def.facing >= 360 then return nil, id..": facing out of range" end
        facing = def.facing+0.0
    end
    local arc, look, pin = bounded(def.arc, R.ARC), bounded(def.look, R.LOOK), bounded(def.pin, R.PIN)
    if not arc or not look or not pin then return nil, id..": arc, look or pin out of range" end
    if facing == nil and (arc < 180 or look < 180) then return nil, id..": arc and look need facing" end
    return {id=id, name=name, services=services, radius=radius, vertical=vertical, position=position,
        facing=facing, arc=arc, look=look, pin=pin,
        synthetic=def.synthetic == true or nil, measured=def.measured == true or nil,
        enabled=def.enabled == true, source=type(def.source) == "string" and def.source or nil}
end

-- Private measured overrides, one per line, kept outside Git by the host:
--   locations v1
--   site <id> <x> <y> <z> [enable|disable] [radius=<m>] [vertical=<m>] [facing=<deg>] [arc=<deg>]
--        [look=<deg>] [pin=<m>] [name=<Words_with_underscores>]
-- Coordinates are world metres read on a verified visit. Unknown ids, malformed lines and
-- a missing header produce errors; nothing in an erroneous line is applied.
local OPTIONS = {radius=true, vertical=true, facing=true, arc=true, look=true, pin=true}
function R.parse_overrides(text)
    local out, errors = {}, {}
    if type(text) ~= "string" then return out, {"no overrides"} end
    local header = false
    local n = 0
    for line in (text:gsub("\r", "").."\n"):gmatch("([^\n]*)\n") do
        n = n+1
        local s = line:match("^%s*(.-)%s*$")
        if s == "" or s:sub(1, 1) == "#" then
        elseif not header then
            if s == "locations v1" then header = true else errors[#errors+1] = "line "..n..": expected header"; break end
        else
            local words = {}
            for w in s:gmatch("%S+") do words[#words+1] = w end
            local o = {id=words[2], measured=true}
            local bad = words[1] ~= "site" or #words < 5 or #words > 13
            if not bad then
                o.position = point({x=tonumber(words[3]), y=tonumber(words[4]), z=tonumber(words[5])})
                bad = not o.position
                for i = 6, #words do
                    local w = words[i]
                    local k, v = w:match("^(%a+)=(%S+)$")
                    if w == "enable" and o.enabled == nil then o.enabled = true
                    elseif w == "disable" and o.enabled == nil then o.enabled = false
                    elseif OPTIONS[k] and o[k] == nil and tonumber(v) then o[k] = tonumber(v)
                    elseif k == "name" and o.name == nil and #v <= R.MAX_NAME and v:match("^[%w_'&%-]+$") then
                        o.name = v:gsub("_", " ")
                    else bad = true end
                end
            end
            if bad or type(o.id) ~= "string" then errors[#errors+1] = "line "..n..": malformed"
            else out[#out+1] = o end
        end
    end
    if not header and #errors == 0 and n > 0 and text:match("%S") then errors[#errors+1] = "missing header" end
    return out, errors
end

local Reg = {}
Reg.__index = Reg

-- catalogue: list of site definitions. opts.allow_synthetic lets synthetic example
-- coordinates activate (offline tests and walkthroughs only).
function R.new(catalogue, opts)
    opts = opts or {}
    local self = setmetatable({sites={}, order={}, generation=1, active=nil, last=nil, rebase=true,
        allow_synthetic=opts.allow_synthetic == true, log={}, errors={}}, Reg)
    for _, def in ipairs(catalogue or {}) do
        local s, why = R.site(def)
        if not s then self.errors[#self.errors+1] = why
        elseif self.sites[s.id] then self.errors[#self.errors+1] = s.id..": duplicate id"
        else self.sites[s.id] = s; self.order[#self.order+1] = s.id end
    end
    table.sort(self.order)
    return self
end

function Reg:note(text) self.log[#self.log+1] = text; if #self.log > 64 then table.remove(self.log, 1) end end

-- Applies parsed overrides. An override measures a known site; it never creates one. Applying
-- invalidates the active site, since positions may have moved under it.
function Reg:apply(overrides)
    local applied = 0
    for _, o in ipairs(overrides or {}) do
        local s = type(o) == "table" and self.sites[o.id]
        if not s then self.errors[#self.errors+1] = tostring(o and o.id)..": no such site"
        else
            local def = copy(s)
            def.position, def.measured, def.synthetic = o.position, true, nil
            for k in pairs(OPTIONS) do if o[k] ~= nil then def[k] = o[k] end end
            if o.name ~= nil then def.name = o.name end
            if o.enabled ~= nil then def.enabled = o.enabled end
            local n, why = R.site(def)
            if n then self.sites[o.id] = n; applied = applied+1
            else self.errors[#self.errors+1] = why end
        end
    end
    if applied > 0 then self:invalidate("overrides") end
    return applied
end

-- The existing E02h binding: vh.club_supplier is a host-measured Key Lento position.
function Reg:adopt_host(id, p)
    local at = point(p)
    if not at or not self.sites[id] then return false end
    return self:apply({{id=id, position=at, enabled=true}}) == 1
end

function Reg:enable(id, on)
    local s = self.sites[id]
    if not s then return false end
    s.enabled = on == true
    self:invalidate(on and "enabled" or "disabled")
    return true
end

function Reg:get(id) local s = self.sites[id]; return s and copy(s) or nil end

-- Why a site cannot activate, or nil when it can.
function Reg:blocked(id)
    local s = self.sites[id]
    if not s then return "unknown site" end
    if not s.enabled then return "disabled" end
    if not s.position then return "not measured" end
    if s.synthetic and not self.allow_synthetic then return "synthetic example" end
    if not s.synthetic and not s.measured then return "not measured" end
end

function Reg:eligible(service)
    local out = {}
    for _, id in ipairs(self.order) do
        local s = self.sites[id]
        if not self:blocked(id) and (not service or s.services[service]) then out[#out+1] = id end
    end
    return out
end

local function separation(s, p)
    local dx, dy = p.x-s.position.x, p.y-s.position.y
    return math.sqrt(dx*dx+dy*dy), math.abs(p.z-s.position.z)
end

-- How far (degrees) the player stands outside the counter's front sector, 0 when inside.
-- A player within 0.3 m of the counter point counts as in front.
local function aside(s, p)
    if not s.facing then return 0 end
    local dx, dy = p.x-s.position.x, p.y-s.position.y
    if dx*dx+dy*dy < 0.09 then return 0 end
    return math.max(0, turn(heading(dx, dy), s.facing)-s.arc)
end
R.aside = aside

-- Whether a player at p with heading h may enter s: inside the sector and, when the site asks
-- for it, turned toward the counter. An unknown heading fails a site that asks for one.
local function approaches(s, p, h)
    if aside(s, p) > 0 then return false end
    if s.look >= 180 then return true end
    if not finite(h) then return false end
    local dx, dy = s.position.x-p.x, s.position.y-p.y
    if dx*dx+dy*dy < 0.09 then return true end
    return turn(h % 360, heading(dx, dy)) <= s.look
end

-- Drops the active site and bumps the generation. Anything stamped earlier becomes stale.
-- The next sample only re-baselines; selection resumes from the one after.
function Reg:invalidate(reason)
    local was = self.active
    self.active, self.last, self.rebase = nil, nil, true
    self.generation = self.generation+1
    self:note(("invalidate %s gen %d%s"):format(tostring(reason), self.generation, was and " drop "..was or ""))
    return self.generation
end

local function change(self, id, reason)
    if id == self.active then return false end
    local was = self.active
    self.active = id
    self.generation = self.generation+1
    self:note(("%s -> %s gen %d (%s)"):format(was or "none", id or "none", self.generation, reason))
    return true
end

-- One sample per frame: {position={x,y,z,verified=true}, tick=<ms integer>, session=}.
-- Returns the active descriptor (or nil) and whether the active site or generation changed.
function Reg:update(sample)
    local gen = self.generation
    local p = type(sample) == "table" and sample.position
    local tick = type(sample) == "table" and sample.tick
    local at = type(p) == "table" and p.verified == true and point(p)
    if not at or math.type(tick) ~= "integer" or tick < 0 or tick > R.MAX_COUNT then
        if self.active or not self.rebase then self:invalidate(at and "clock unknown" or "position unknown") end
        return nil, gen ~= self.generation
    end
    local last = self.last
    if last then
        local why
        if sample.session ~= last.session then why = "session"
        elseif tick < last.tick then why = "clock backwards"
        elseif tick-last.tick > R.GAP_MS then why = "gap"
        else
            local dx, dy, dz = at.x-last.at.x, at.y-last.at.y, at.z-last.at.z
            local d = math.sqrt(dx*dx+dy*dy+dz*dz)
            local dt = (tick-last.tick)/1000
            if d > R.JUMP or (dt > 0 and d/dt > R.SPEED) or (dt == 0 and d > 1.0) then why = "travel" end
        end
        if why then
            self:invalidate(why)
            self.last, self.rebase = {at=at, tick=tick, session=sample.session}, false
            return nil, true
        end
    end
    self.last = {at=at, tick=tick, session=sample.session}
    if self.rebase then self.rebase = false; return self:describe(at), gen ~= self.generation end
    -- Keep the active site while it is eligible and within its exit bounds. Water or a vehicle
    -- (sample.blocked) drops it.
    local blocked = type(sample.blocked) == "string" and sample.blocked or nil
    if self.active then
        local s = self.sites[self.active]
        local h, v = separation(s, at)
        if self:blocked(s.id) or blocked or h > s.radius+R.EXIT or v > s.vertical+R.EXIT_VERTICAL
            or aside(s, at) > R.EXIT_ARC then
            change(self, nil, self:blocked(s.id) or blocked or "left")
        end
    end
    if not self.active and not blocked then
        local best, bd
        for _, id in ipairs(self.order) do   -- sorted: ties go to the smaller id
            if not self:blocked(id) then
                local s = self.sites[id]
                local h, v = separation(s, at)
                if h <= s.radius and v <= s.vertical and approaches(s, at, sample.heading)
                    and (not bd or h < bd-R.TIE) then best, bd = id, h end
            end
        end
        if best then change(self, best, "entered") end
    end
    return self:describe(at), gen ~= self.generation
end

function Reg:describe(at)
    if not self.active then return nil end
    local s = self.sites[self.active]
    local d = {id=s.id, name=s.name, generation=self.generation, services=copy(s.services),
        radius=s.radius, position=copy(s.position), facing=s.facing, pin=s.pin}
    if at then
        local dx, dy, dz = at.x-s.position.x, at.y-s.position.y, at.z-s.position.z
        d.metres = math.sqrt(dx*dx+dy*dy+dz*dz)
        d.horizontal, d.vertical = separation(s, at)
    end
    return d
end

function Reg:current() return self:describe(self.last and self.last.at) end

-- A stamp binds a quote, intent or commit to the site and generation it was made at.
function Reg:stamp(service)
    if not self.active then return nil, "no active site" end
    local s = self.sites[self.active]
    if service and not s.services[service] then return nil, "not offered at "..s.name end
    return {site=s.id, generation=self.generation, service=service}
end

-- Whether a stamp still holds: same active site, same generation, service still offered.
function Reg:check(stamp)
    if type(stamp) ~= "table" or type(stamp.site) ~= "string" or math.type(stamp.generation) ~= "integer" then
        return nil, "unstamped"
    end
    if not self.active then return nil, "no active site" end
    if stamp.site ~= self.active then return nil, "quote from another site" end
    if stamp.generation ~= self.generation then return nil, "site generation changed" end
    local s = self.sites[self.active]
    if self:blocked(s.id) then return nil, self:blocked(s.id) end
    if stamp.service and not s.services[stamp.service] then return nil, "not offered here" end
    return true
end

-- The ledger proximity for a stamped commit, measured from `position` to the stamped site.
-- The one Club ledger knows a single supplier id; the site check happens here, first.
function Reg:proximity(stamp, position, supplier, session, tick)
    local ok, why = self:check(stamp)
    if not ok then return nil, why end
    local at = type(position) == "table" and position.verified == true and point(position)
    if not at then return nil, "position unknown" end
    local s = self.sites[stamp.site]
    local h, v = separation(s, at)
    if h > s.radius or v > s.vertical then return nil, "too far from "..s.name end
    if aside(s, at) > R.EXIT_ARC then return nil, "behind "..s.name end
    local dx, dy, dz = at.x-s.position.x, at.y-s.position.y, at.z-s.position.z
    return {supplier=supplier, session=session, tick=tick, verified=true,
        metres=math.sqrt(dx*dx+dy*dy+dz*dz), site=s.id, generation=stamp.generation}
end

-- The N02 boundary: {kind="browse"|"talk"|"cancel", shop=<site id>, generation=<integer>}.
-- Returns the accepted intent or nil, reason. A stale cancel is accepted as a no-op close.
local KINDS = {browse="shop", talk="talk", cancel=false}
function Reg:intent(e)
    if type(e) ~= "table" or KINDS[e.kind] == nil then return nil, "unknown intent" end
    local stamp = {site=e.shop, generation=e.generation, service=KINDS[e.kind] or nil}
    local ok, why = self:check(stamp)
    if not ok then
        if e.kind == "cancel" then return {kind="cancel", shop=e.shop, generation=e.generation, stale=true} end
        return nil, why
    end
    return {kind=e.kind, shop=e.shop, generation=e.generation}
end

R.Registry = Reg
return R
