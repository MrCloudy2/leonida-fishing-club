-- N02 example · how the Club would bind Key Lento on contract interaction/1. Not loaded by the
-- Club yet: integration is a separate, serial change to Club/main.lua. The one existing ledger
-- stays the only writer. Browse hands off to the storefront (N01, or the E02h supplier list),
-- Talk to Dot (QUEST02). This file only routes intents; it never prices, pays or writes.
return function(vh, ctx)
    -- ctx = {location=fn()->{x,y,z} or nil, generation=fn()->int, busy=fn()->bool,
    --        mission=fn()->bool|nil, browse=fn(intent)->bool, talk=fn(intent)->bool, cancel=fn(intent)}
    local A = ctx.adapter or require("vicehook")
    local open, adapter
    adapter = A.new(vh, {owner = "club",
        shops = function()
            local at = ctx.location()
            if not at then return {} end
            return {{id = "key_lento", generation = ctx.generation(), label = "Key Lento Tackle",
                x = at.x, y = at.y, z = at.z, services = {browse = true, talk = ctx.talk ~= nil}}}
        end,
        busy = ctx.busy, mission = ctx.mission,
        on_intent = function(i)
            if i.shop ~= "key_lento" or i.generation ~= ctx.generation() then return end
            if i.kind == "cancel" then
                if open == i.token then open = nil; ctx.cancel(i) end
            elseif (i.kind == "browse" and ctx.browse(i)) or (i.kind == "talk" and ctx.talk and ctx.talk(i)) then
                open = i.token
            else
                adapter.closed(i.token)   -- nothing opened: end the handoff at once
            end
        end})
    return {
        frame = adapter.frame,
        -- The storefront or Dot reports its window closed.
        closed = function() if open then adapter.closed(open); open = nil end end,
        stop = adapter.stop,
    }
end
