-- N03 test double for ViceHook 0.13's marker API, shaped after 253970c:
--   game   blips by number; freed numbers are reissued lowest first (worst case for stale ids)
--   core   one g_markers list shared by every mod and plugin, no owner check (src/spawn.cpp)
--   mod    each Lua mod's own list; marker_remove erases from it before asking the game, and
--          reload/disable removes what is still listed (menu/luahost.cpp)
-- Faults: keep[id]=n makes the game keep that blip for n removals; fail_add=n refuses n adds.
local F = {}
F.STYLES = {waypoint=0x85C4987B, friendly=0xFAAB68A9, objective=0x1857A152, safehouse=0xFA79D23F}

function F.world()
    local w = {blips={}, core={}, keep={}, fail_add=0, mods={}, route={waypoint=true, x=1, y=2},
        waypoint_adds=0, log={}}
    local function newId()
        local id = 1
        while w.blips[id] do id = id+1 end
        return id
    end
    function w.add(pos, style, owner)
        if w.fail_add > 0 then w.fail_add = w.fail_add-1; return 0 end
        if style == F.STYLES.waypoint then w.waypoint_adds = w.waypoint_adds+1 end
        local id = newId()
        w.blips[id] = {x=pos.x, y=pos.y, z=pos.z, style=style, owner=owner}
        w.core[id] = true
        return id
    end
    -- mapMarkerRemove: false unless listed in core and the game zeroes the id.
    function w.remove(id)
        if not w.core[id] or not w.blips[id] then return false end
        if (w.keep[id] or 0) > 0 then w.keep[id] = w.keep[id]-1; return false end
        w.blips[id], w.core[id] = nil, nil
        return true
    end
    -- A plugin (or another Lua mod) placing its own marker.
    function w.foreign(pos) return w.add(pos, F.STYLES.objective, "foreign") end
    -- Upstream did not test loads. Model the worst case: the game drops every blip, the core
    -- list keeps stale numbers, and the next blips reuse them.
    function w.load_save() w.blips = {} end
    -- Full plugin reload: mapMarkersDrop removes every listed marker, then forgets the list.
    function w.plugin_reload()
        for id in pairs(w.core) do w.remove(id) end
        w.core = {}
        for _, m in pairs(w.mods) do m.mine = {} end
    end
    function w.count(owner)
        local n = 0
        for _, b in pairs(w.blips) do if b.owner == owner then n = n+1 end end
        return n
    end

    -- One Lua mod's vh table (markers only).
    function w.mod(name)
        local m = {name=name, mine={}}
        w.mods[name] = m
        local function style(s)
            if s == nil then return F.STYLES.waypoint end
            if math.type(s) == "integer" then return s end
            local h = F.STYLES[s]
            if not h then error('marker style "'..tostring(s)..'": waypoint, friendly, objective, safehouse, or a style hash') end
            return h
        end
        local function vec(p)
            assert(type(p) == "table", "bad argument #1 (table expected)")
            return {x=tonumber(p.x) or 0, y=tonumber(p.y) or 0, z=tonumber(p.z) or 0}
        end
        m.vh = {
            marker_add=function(p, s)
                local id = w.add(vec(p), style(s), name)
                if id ~= 0 then m.mine[#m.mine+1] = id; return id end
                return nil
            end,
            marker_remove=function(id)
                assert(math.type(id) == "integer", "number has no integer representation")
                for i = #m.mine, 1, -1 do if m.mine[i] == id then table.remove(m.mine, i) end end
                return w.remove(id)
            end,
            marker_name=function(id, label)
                assert(math.type(id) == "integer")
                return w.core[id] == true and label ~= nil and label ~= 0
            end,
        }
        -- Reload Lua mods / turning the mod off: dropGameThings ignores results.
        function m.reload()
            for _, id in ipairs(m.mine) do w.remove(id) end
            m.mine = {}
        end
        return m
    end
    return w
end

return F
