-- E02g. The native host supplies an on-foot reading (or nil), a VhPad mask
-- (nil on disconnect), and explicit placement / suspension. No game writer.
local shop, counter, ledger, species, guide, log = ...
local cat = assert(shop.parse_catalogue(species, guide))
local host = ledger.host(shop, ledger.state(shop, cat, 0))
local c, armed, capturing, neutral, last, previous, pressedAt
local keys = {[1]="up", [2]="down", [8]="use", [4096]="accept", [8192]="back"}
local nav = 0x300f -- VH_BLOCK_PAD_NAV includes left too
local draining = false

return function(now, pos, pad, command)
    if command == "place" then
        assert(pos and pos.verified and not c)
        c = counter.new{shop=shop, catalogue=cat, counter=pos}
        log("placed "..string.format("%.3f %.3f %.3f", pos.x, pos.y, pos.z))
    end
    if not c then return false end
    local mask = (pad or 0) & nav
    local env = {tick=now, minute=0, position=pos, state=host.state, mission=false,
        owner=ledger.OWNER, session=ledger.SESSION, eligible=true}
    local why, distance = c:gate(env)
    if command == "place" or command == "resume" then
        armed, neutral = true, nil
    end
    -- Yield to ViceMenu, pause and phone entry outside capture. Require an
    -- explicit resume after a conflict. Never interpret the transition as Use.
    if command == "suspend" or (pad and (pad & 0x230 ~= 0 or
            (not capturing and mask & 1 ~= 0))) or (capturing and not pad) then
        if armed then log("suspended") end
        armed = false
    end
    env.eligible = armed == true and pad ~= nil
    local near = not why and env.eligible
    local inputs = {}
    if not near or mask ~= 0 then
        neutral = nil
    elseif not neutral then
        neutral = now
    end
    -- Block before displaying Use. A held key on arrival cannot open, confirm
    -- or repeat. Require a release between distinct actions and reject chords.
    local ready = near and capturing and previous == 0 and command ~= "resume"
    if near and not capturing and neutral and now-neutral >= 150 then
        capturing = true
    end
    if mask ~= previous then
        if pressedAt then log("release after "..(now-pressedAt).." ms"); pressedAt = nil end
        local key = ready and keys[mask]
        if key then
            inputs = {{key=key, down=true}, {key=key, down=false}}
            pressedAt = now
            log("edge "..key)
            if c.screen == "closed" and key == "back" then
                armed, near, env.eligible = false, false, false
            end
        end
        previous = mask
    end
    local view, effects = c:step(env, inputs)
    for _, e in ipairs(effects) do
        local stored = host:apply(e)
        c:acknowledge(e.token, stored)
        log("synthetic "..counter.describe(e.receipt).." applied="..tostring(stored ~= nil)
            .." "..ledger.summary(shop, host.state))
    end
    -- Drain a captured hold on exit, but do not claim new input out of range.
    draining = mask ~= 0 and (draining or (capturing and not near))
    capturing = near and capturing
    local block = capturing or draining

    local state = view.screen.." "..(view.focus or "").." "..(view.notice or "")
    if view.screen == "closed" then
        state = state.." "..(why or (not armed and "paused" or not pad and "no pad"
            or capturing and "Use" or "waiting"))
    end
    if state ~= last then
        log(state)
        last = state
        if distance then log(string.format("range %.2f m", distance)) end
    end
    if why then return block, nil, view end
    local lines = {}
    if not armed then
        lines[1] = "Paused   /   PgDn resume after closing other UI"
    elseif not pad then
        lines[1] = "Use unavailable   /   Connect a controller"
    elseif not capturing then
        lines[1] = "Release pad buttons"
    elseif view.screen == "closed" then
        lines[1] = "D-pad right   Use supplier      B   Pause trial"
    else
        for _, line in ipairs(view.info) do lines[#lines+1] = line end
        if view.screen == "list" then
            for _, r in ipairs(view.rows) do
                lines[#lines+1] = (r.id == view.focus and "> " or "   ")..r.label
                    ..(r.enabled and "" or "  ("..(r.reason or "Unavailable")..")")
            end
        end
        if view.notice then lines[#lines+1] = view.notice end
        if view.hint then lines[#lines+1] = view.hint end
    end
    return block, lines, view
end
