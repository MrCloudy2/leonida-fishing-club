-- N03 · ViceHook 0.13 glue for one Club Lua state. Loaded with load(text)(); no require.
-- attach(vh, reg, markers) subscribes to the game events that invalidate a site and returns
-- frame(position) for the mod's own frame. Uses only vh.on, vh.ticks, vh.session, vh.keep
-- and vh.kept. Failed removals carried through a Lua reload are only reported, never retried.
-- A new player ped may be a load, so its marker ids are forgotten, never removed:
-- a duplicate dot until the mod reloads is cosmetic, removing another mod's marker is not.
local KEEP = "n03_markers"
local INVALIDATE = {player_spawned=true, player_died=true, mission_started=true}
return function(vh, reg, markers)
    local session = vh.session and vh.session()
    local function now() local t = vh.ticks(); return math.type(t) == "integer" and t or nil end
    for name in pairs(INVALIDATE) do
        vh.on(name, function()
            reg:invalidate(name)
            if name == "player_spawned" and markers then markers:reset(name, now()) end
        end)
    end
    if markers and vh.kept then
        local n = markers:adopt(vh.kept(KEEP))
        if n > 0 and vh.log then vh.log("Supplier markers: "..n.." stranded before the reload") end
    end
    local g = {}
    -- N05: heading (degrees, game convention) and blocked ("water", "vehicle") come with the sample.
    function g.frame(position, heading, blocked)
        local t = now()
        local act = reg:update({position=position, tick=t, session=session, heading=heading, blocked=blocked})
        if markers and t then
            markers:sync(markers:want(reg), t)
            if markers.changed and vh.keep then vh.keep(KEEP, markers:carry()); markers.changed = false end
        end
        return act
    end
    function g.stop()
        if markers and now() then markers:clear(now()) end
        if markers and vh.keep then vh.keep(KEEP, markers:carry()) end
        reg:invalidate("stopped")
    end
    return g
end
