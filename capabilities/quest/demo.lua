-- QUEST01 offline demo. The quest runs through the V02 adapter on the fake vh.ui, against the
-- real counter and ledger in memory. Scripted by default; -i plays commands from stdin.
-- Run from the repository root: lua5.4 capabilities/quest/demo.lua [-i]
local W = dofile("capabilities/quest/world.lua")
local A = dofile("capabilities/quest/adapter.lua")
local F = dofile("capabilities/quest/fake_vh.lua")
local Q = W.Q

local w = W.new()
w.metres = 60
local vh = F.new()
local ui = A.new(vh)
local noted, phoned = 0, 0

-- One frame: the adapter reads the fake pad and draws, the quest and counter step.
local function frame(ms, counterInputs)
    vh.frame(ms or 100)
    local inputs = ui:frame(w.questView)
    w:frame(inputs, counterInputs, ms or 100)
end
local function settle(n) for _ = 1, n or 4 do frame(100) end end
local function press(button) vh.padState[button] = true; frame(400); vh.padState[button] = false; settle(3) end

local function show()
    print("---------------------------------------------------------------- "..(w.metres <= 4 and "at the dock" or "away")
        ..(w.mission ~= false and ", mission" or ""))
    for i = phoned+1, #w.phone do print("PHONE  Dot Calloway: "..w.phone[i]) end
    for i = noted+1, #w.notes do print("NOTICE "..w.notes[i]) end
    phoned, noted = #w.phone, #w.notes
    for _, t in ipairs(vh.drawn) do print("  | "..t) end
    if w.questView and w.questView ~= "crash" then print(Q.text(w.questView)) end
    local s = w.view and w.view.state
    if s then print(("ledger: $%d credit, %d XP, pass %d, cooler %d/%d, receipts %d"):format(
        s.pending, s.total*W.shop.XP_PER_FISH, s.level, #s.cooler, s.capacity, #s.receipts)) end
end

local function counter(picks)
    local was = w.metres
    w.metres = 1.5
    frame(400, W.USE)
    for _, id in ipairs(picks) do frame(400, W.pick(id)) end
    print(W.counter.text(w.deskView))
    frame(400, W.pick("leave"))
    w.metres = was
end
local function legal()
    for _, e in ipairs(w.view.state.cooler) do if e.legal then return e.id end end
end

local commands = {
    a=function() press("a") end, b=function() press("b") end,
    up=function() press("up") end, down=function() press("down") end,
    use=function() press("right") end,
    phone=function() frame(400); w:frame(W.pick("phone"), nil, 100); settle(2) end,
    land=function(arg) w:land(arg == "bass" and W.BASS or W.BLUEGILL, arg == "bass" and 40 or 12,
        {keep=arg == "keep" or arg == "bass", credit=10}); settle() end,
    grind=function(n) for _ = 1, tonumber(n) or 9 do w:land(W.BLUEGILL, 12, {credit=10}) end; settle() end,
    pass=function() counter({"pass:1", "confirm"}) end,
    sell=function() local id = legal(); if id then counter({"fish:"..id, "sell", "confirm"}) else print("no legal fish") end end,
    cancel=function() local id = legal(); if id then counter({"fish:"..id, "sell", "cancel"}) end end,
    near=function() w.metres = 1.5; settle() end, far=function() w.metres = 60; settle() end,
    mission=function(arg) w.mission = arg == "on"; settle() end,
    reload=function() w:reload(tostring(tonumber(w.session)+1)); settle() end,
    wait=function() settle(10) end,
    show=function() end,
}

local script = {
    "show", "land", "phone", "a", "a", "b", "a",           -- invited by the first catch, intro, skip, accept
    "a", "grind 9", "near", "pass", "far", "land bass",    -- shortfalls, buy the pass, keep a fish
    "mission on", "mission off", "cancel", "near", "use", "a", "sell", "wait", "reload",
}

local function run(line)
    local cmd, arg = line:match("^(%S+)%s*(.*)$")
    local f = cmd and commands[cmd]
    if not f then print("commands: a b up down use phone land [keep|bass] grind n pass sell cancel near far mission on|off reload wait show quit"); return end
    print("\n>> "..line)
    f(arg)
    show()
end

if arg[1] == "-i" then
    settle(2); show()
    io.write("> ")
    for line in io.lines() do
        if line == "quit" then break end
        run(line)
        io.write("> ")
    end
else
    for _, line in ipairs(script) do run(line) end
end
