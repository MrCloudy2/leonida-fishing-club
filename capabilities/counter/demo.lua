-- E02c walkthrough. lua5.4 capabilities/counter/demo.lua prints a scripted visit.
-- lua5.4 capabilities/counter/demo.lua -i reads commands from stdin instead:
--   w s a b u (up, down, A, B, use)  near / far (walk)  mission / clear  app (phone upgrade)
--   ack / fail (host answers the last commit)  wait (one second)  q (quit)
-- Synthetic ledger, position and clock. No game, files or wallet.
package.path = "capabilities/counter/?.lua;"..package.path
local H = require("harness")
local c = H.counter.new{shop=H.shop, catalogue=H.cat, counter=H.COUNTER}
local host = H.host(H.state())
local tick, extra, last = 100000, {}, nil
local KEYS = {w="up", s="down", a="accept", b="back", u="use"}

local function frame(cmd)
    local inputs = {}
    if KEYS[cmd] then inputs = {{key=KEYS[cmd], down=true}, {key=KEYS[cmd], down=false}}
    elseif cmd == "near" then extra.metres = 1.5
    elseif cmd == "far" then extra.metres = 12
    elseif cmd == "mission" then extra.mission = true
    elseif cmd == "clear" then extra.mission = false
    elseif cmd == "app" then pcall(host.app, host, {kind="upgrade"}, tick); print("   (phone bought the cooler upgrade)")
    elseif cmd == "ack" or cmd == "fail" then
        if last then
            local stored = host:apply(last, cmd == "fail")
            c:acknowledge(last.token, stored)
            print("   (host "..(stored and "saved" or "did not save").." commit "..last.token..")")
            last = nil
        end
    elseif cmd ~= "wait" then return end
    tick = tick+(cmd == "wait" and 1000 or 400)
    local view, effects = c:step(H.env(host, tick, extra), inputs)
    print("> "..cmd)
    print(H.counter.text(view))
    for _, e in ipairs(effects) do
        last = e
        print("   (commit "..e.token.." proposed to the host: "..H.counter.describe(e.receipt)..")")
    end
end

if arg[1] == "-i" then
    frame("wait")
    for line in io.lines() do
        if line == "q" then break end
        frame(line)
    end
else
    -- Walk up, sell one of two identical Bluegill and the Bass, cancel a Coastal pass,
    -- try the held Shore pass, lose an upgrade offer to a phone purchase, then walk away
    -- and come back.
    for cmd in ([[far wait near u s s s s s s a s a s a a wait a ack a w w w w w a b
        w a s s s a app wait a far u near u]]):gmatch("%S+") do
        frame(cmd)
    end
end
