-- N03 · Supplier map markers for the ViceHook 0.13 Lua API (V02). Lua 5.4, no I/O.
-- One marker per enabled, measured site. Markers are decoration: no result here ever changes
-- shopping, quotes or proximity. Call everything from the mod's own frame (the script thread).
--
-- Real semantics this follows (ViceHook 253970c, menu/luahost.cpp and src/spawn.cpp):
--  * vh.marker_add(pos, style) defaults to the waypoint style. We always pass a style and
--    never the waypoint. An unknown style name raises. A 0 from the game comes back as nil.
--  * vh.marker_remove(id) drops the id from the mod's own list before asking the game. When
--    the game keeps the marker it returns false, the core still holds the id, and the mod's
--    reload or disable no longer removes it. So a failed removal stays ours to retry.
--  * The core list is shared by every mod and plugin and checks no owner. After a successful
--    removal the game may hand the same number to someone else, so a removed or forgotten id is
--    never touched again.
--  * Mod reload or disable removes the mod's listed markers. Upstream never tested save loads.
local M = {}

M.STYLES = {objective=true, friendly=true, safehouse=true, fishing=true}   -- never "waypoint"
-- N05 · "fishing": an objective dot with the game's fishing activity style added. Live on VODKA
-- 0.7.5 the fish drew on the minimap only, so the Club uses "objective" (both maps).
M.FISHING = "blip_style_activity_fishing"
M.WAYPOINT = 0x85C4987B
M.RETRIES = 3            -- removal attempts per id, then the id is stranded and left alone
M.ADD_RETRIES = 3        -- creation attempts per site and world, then no dot for that site
M.BACKOFF_MS = 1000
M.SETTLE_MS = 2000       -- after a world reset, wait before creating again
M.MAX = 4                -- markers at once

local Markers = {}
Markers.__index = Markers

local function same(a, b) return a.x == b.x and a.y == b.y and a.z == b.z end

-- adapter = {add(pos, style) -> id|nil, remove(id) -> bool, name(id, label) -> bool (optional)}
-- opts = {style=, label=, max=, session=}
function M.new(adapter, opts)
    opts = opts or {}
    local style = opts.style or "objective"
    if not M.STYLES[style] then error("marker style must be objective, friendly or safehouse") end
    local self = setmetatable({adapter=adapter, style=style, label=opts.label, max=opts.max or M.MAX,
        session=opts.session, owned={}, pending={}, adds={}, stranded={}, world=1, settle=nil,
        calls={add=0, remove=0, name=0, look=0}, log={}, changed=false}, Markers)
    if type(adapter) ~= "table" or type(adapter.add) ~= "function" or type(adapter.remove) ~= "function" then
        self.adapter, self.unsupported = nil, true   -- never create what we could not remove
    end
    return self
end

function Markers:note(s) self.log[#self.log+1] = s; if #self.log > 64 then table.remove(self.log, 1) end end

-- Every id this instance may still touch.
function Markers:tracked(id)
    for site, m in pairs(self.owned) do if m.id == id then return "owned", site end end
    for i, p in ipairs(self.pending) do if p.id == id then return "pending", i end end
end

function Markers:call(what, ...)
    self.calls[what] = self.calls[what]+1
    local ok, a = pcall(self.adapter[what], ...)
    if ok then return a end
    self:note(what.." raised")
end

-- One removal attempt for an id we still own. Failure keeps it pending for a later frame.
function Markers:drop(id, site, now)
    if self:call("remove", id) == true then
        self:note(("removed %s #%d"):format(site, id))
        self.changed = true
        return true
    end
    self.pending[#self.pending+1] = {id=id, site=site, tries=1, next=now+M.BACKOFF_MS, world=self.world}
    self:note(("removal pending %s #%d"):format(site, id))
    self.changed = true
    return false
end

-- wanted: list of {id=<site>, position={x,y,z}} for enabled, measured sites only.
function Markers:sync(wanted, now)
    if self.unsupported then return self:status() end
    assert(math.type(now) == "integer", "integer ms")
    -- 1. Retry failed removals of this world, a bounded number of times.
    local keep = {}
    for _, p in ipairs(self.pending) do
        if p.world ~= self.world then
            -- unreachable: reset() clears pending
        elseif now < p.next then keep[#keep+1] = p
        elseif self:call("remove", p.id) == true then
            self:note(("removed %s #%d on retry %d"):format(p.site, p.id, p.tries)); self.changed = true
        else
            p.tries, p.next = p.tries+1, now+M.BACKOFF_MS*(p.tries+1)
            if p.tries >= M.RETRIES then
                self.stranded[#self.stranded+1] = p.id
                self:note(("stranded %s #%d: the game kept it; left for the plugin reload"):format(p.site, p.id))
                self.changed = true
            else keep[#keep+1] = p end
        end
    end
    self.pending = keep
    -- 2. Remove markers of sites no longer wanted or moved.
    local want = {}
    for _, w in ipairs(wanted or {}) do
        if type(w) == "table" and type(w.id) == "string" and type(w.position) == "table" then want[w.id] = w end
    end
    local sites = {}
    for site in pairs(self.owned) do sites[#sites+1] = site end
    table.sort(sites)
    for _, site in ipairs(sites) do
        local m, w = self.owned[site], want[site]
        if not w or not same(m.at, w.position) then
            self.owned[site] = nil
            self:drop(m.id, site, now)
        end
    end
    -- 3. Create missing ones, sorted by site id, after any settle period.
    if self.settle and now < self.settle then return self:status() end
    self.settle = nil
    local ids = {}
    for site in pairs(want) do ids[#ids+1] = site end
    table.sort(ids)
    local count = 0
    for _ in pairs(self.owned) do count = count+1 end
    for _, site in ipairs(ids) do
        local a = self.adds[site] or {tries=0, next=0}
        self.adds[site] = a
        if not self.owned[site] and count < self.max and a.tries < M.ADD_RETRIES and now >= a.next then
            local at = want[site].position
            local id = self:call("add", {x=at.x, y=at.y, z=at.z}, want[site].style=="fishing" and "fishing" or self.style)
            if math.type(id) == "integer" and id ~= 0 then
                local kind, where = self:tracked(id)
                if kind == "owned" then
                    -- The game cannot hand out a live id twice. Something else is wrong: stop.
                    self:note("duplicate id #"..id.."; markers stopped")
                    self.unsupported = true
                    return self:status()
                elseif kind == "pending" then
                    -- The pending id was freed elsewhere and reissued to us: never remove it as old.
                    table.remove(self.pending, where)
                    self:note("pending #"..id.." was freed elsewhere")
                end
                self.owned[site] = {id=id, at={x=at.x, y=at.y, z=at.z}}
                self.adds[site] = nil
                -- ViceHook 0.18: a colour of its own for this destination, when the host has it.
                if want[site].colour and self.adapter.look then self:call("look", id, want[site]) end
                count = count+1
                self.changed = true
                if self.label and self.adapter.name and self:call("name", id, self.label) ~= true then
                    self:note("unnamed "..site)
                end
                self:note(("added %s #%d"):format(site, id))
            else
                a.tries, a.next = a.tries+1, now+M.BACKOFF_MS*(a.tries+1)
                self:note(("no marker for %s (attempt %d)"):format(site, a.tries))
            end
        end
    end
    return self:status()
end

-- Orderly cleanup: disable, unload, or before a known load. Failures stay pending for sync().
function Markers:clear(now)
    if self.unsupported then return true end
    local sites = {}
    for site in pairs(self.owned) do sites[#sites+1] = site end
    table.sort(sites)
    local clean = true
    for _, site in ipairs(sites) do
        local m = self.owned[site]
        self.owned[site] = nil
        clean = self:drop(m.id, site, now) and clean
    end
    return clean and #self.pending == 0
end

-- The world changed under us (save load, new player ped, session change). Any id we held may
-- already be gone and reissued to another owner, so forget every id without a call. If one
-- still exists, the host removes it when this mod reloads or stops (the mod's own list).
function Markers:reset(reason, now)
    local n = #self.pending
    for _ in pairs(self.owned) do n = n+1 end
    self.owned, self.pending, self.adds = {}, {}, {}
    self.world = self.world+1
    self.settle = now and now+M.SETTLE_MS or nil
    self.changed = true
    self:note(("world reset (%s): forgot %d ids"):format(tostring(reason), n))
end

-- What to keep through a Lua reload (vh.keep). Only ids whose removal failed: the host's
-- reload removes the listed ones, and the failed ones are no longer listed there.
function Markers:carry()
    local ids = {}
    for _, p in ipairs(self.pending) do ids[#ids+1] = p.id end
    return {session=self.session, pending=ids}
end

-- After a Lua reload: carried ids are counted as stranded and never touched. Nothing proves a
-- number still belongs to us once our state is gone (a load or another owner may reissue it).
function Markers:adopt(kept)
    if type(kept) ~= "table" or kept.session == nil or kept.session ~= self.session
        or type(kept.pending) ~= "table" then return 0 end
    local n = 0
    for _, id in ipairs(kept.pending) do
        if math.type(id) == "integer" and id ~= 0 and n < 8 then
            self.stranded[#self.stranded+1] = id
            n = n+1
        end
    end
    if n > 0 then self:note(("carried %d stranded ids; left for the plugin reload"):format(n)) end
    return n
end

function Markers:status()
    local shown = {}
    for site in pairs(self.owned) do shown[#shown+1] = site end
    table.sort(shown)
    return {shown=shown, pending=#self.pending, stranded=#self.stranded, unsupported=self.unsupported == true}
end

-- The enabled, measured sites of a registry, for sync().
function M.wanted(reg)
    local out = {}
    for _, id in ipairs(reg:eligible()) do
        local s = reg.sites[id]
        out[#out+1] = {id=id, name=s.name, pin=s.pin, position={x=s.position.x, y=s.position.y, z=s.position.z}}
    end
    return out
end

function Markers:want(reg) return M.wanted(reg) end

-- The adapter over ViceHook 0.13's Lua API. nil when add or remove is missing.
function M.vh(vh)
    if type(vh) ~= "table" or type(vh.marker_add) ~= "function" or type(vh.marker_remove) ~= "function" then
        return nil
    end
    local a = {
        add=function(p, style)
            assert(M.STYLES[style])
            local at = {x=p.x, y=p.y, z=p.z}
            if style == "fishing" then
                -- Live (N05): the fishing style alone drew on the minimap only, and adding the
                -- objective style after it showed the pink dot on both maps. Try the reverse: the
                -- objective dot first (drawn on both maps), then the fishing style on the same marker.
                local id = vh.marker_add(at, "objective")
                if math.type(id) ~= "integer" or id == 0 then return nil end
                local hash = type(vh.joaat) == "function" and vh.joaat(M.FISHING)
                if type(vh.native) == "function" and math.type(hash) == "integer" then
                    local done, added = pcall(vh.native, "MAP::_BLIP_ADD_STYLE", id, hash)
                    if vh.log then vh.log("Supplier marker", id, "fishing style added", tostring(done), tostring(added)) end
                end
                return id
            end
            local id = vh.marker_add(at, style)
            if math.type(id) == "integer" and id ~= 0 then return id end
        end,
        remove=function(id) return vh.marker_remove(id) == true end,
    }
    if type(vh.marker_colour) == "function" then
        a.look = function(id, w) return vh.marker_colour(id, w.colour) == true end
    end
    if type(vh.marker_name) == "function" then
        a.name = function(id, label) return vh.marker_name(id, label) == true end
    end
    return a
end

M.Markers = Markers
return M
