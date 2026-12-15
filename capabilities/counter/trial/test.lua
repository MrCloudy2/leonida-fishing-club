-- E02d trial offline test: runs the packaged CounterTrial main.lua under a fake `vh` (ViceMenu 0.9.0
-- Lua API subset) in a sandbox like ViceMenu's (restricted os, no io or require). No game.
-- Usage: lua5.4 test.lua <package CounterTrial folder>
local dir = assert(arg[1], "package folder")
local function slurp(path) local f = io.open(path, "rb"); if not f then return nil end local t = f:read("a"); f:close(); return t end

local failures = 0
local function check(name, ok, detail)
    if not ok then failures = failures+1; print("FAIL "..name..(detail and (" · "..tostring(detail)) or "")) end
end

-- Fake game: player position, clock, vehicle, ticks.
local game = {pos={x=500.0, y=-200.0, z=5.0}, now=5000000, vehicle=false, clock=true, coords=true}
local files, logs, notices, hotkeys, onFrame, pages = {}, {}, {}, {}, nil, {}
local fake = {}
function fake.read_file(name)
    assert(name:match("^[%w_%-%.]+$"), "bad name")
    return files[name] or slurp(dir.."/"..name)
end
function fake.write_file(name, text) assert(name == "trial.log", "only trial.log may be written: "..name); files[name] = text end
function fake.ticks() return game.now end
function fake.log(...) logs[#logs+1] = table.concat({...}, " ") end
function fake.notify(t) notices[#notices+1] = t end
function fake.version() return "0.9.0" end
function fake.hotkey(k, fn) hotkeys[k] = fn end
function fake.on_frame(fn) onFrame = fn end
function fake.native(name, ...)
    if name == "PLAYER::PLAYER_PED_ID" then return game.ped or "ped" end
    if name == "ENTITY::GET_ENTITY_COORDS" then
        if not game.coords then return nil end
        return {x=game.pos.x, y=game.pos.y, z=game.pos.z}
    end
    if name == "PED::IS_PED_IN_ANY_VEHICLE" then assert(select("#", ...) == 4); return game.vehicle end
    if name:match("^CLOCK::GET_CLOCK_") then
        if not game.clock then error("no handler") end
        local t = {YEAR=2026, MONTH=11, DAY_OF_MONTH=15, HOURS=12, MINUTES=game.minute or 30}
        return t[name:match("GET_CLOCK_(.+)$")]
    end
    error("unexpected native "..name)
end
function fake.page(title)
    local p = {title=title, items={}}
    function p:clear() self.items = {} end
    function p:info(t) self.items[#self.items+1] = {kind="info", label=t} end
    function p:action(l, fn) self.items[#self.items+1] = {kind="action", label=l, fn=fn} end
    function p:toggle(l, on, fn) self.items[#self.items+1] = {kind="toggle", label=l, on=on, fn=fn} end
    function p:open() self.opened = (self.opened or 0)+1 end
    pages[#pages+1] = p
    return p
end

local sandbox = {vh=fake, string=string, table=table, math=math, utf8=utf8, coroutine=coroutine,
    os={time=os.time, clock=os.clock, date=os.date, difftime=os.difftime},
    print=print, pairs=pairs, ipairs=ipairs, type=type, tostring=tostring, tonumber=tonumber,
    select=select, error=error, assert=assert, pcall=pcall, setmetatable=setmetatable,
    getmetatable=getmetatable, next=next, rawget=rawget, rawset=rawset, rawequal=rawequal}
sandbox.load = function(text, name, mode, env)
    assert(mode == "t", "text chunks only")
    return load(text, name, "t", env or sandbox)
end
sandbox._G = sandbox
local chunk = assert(load(assert(slurp(dir.."/main.lua")), "=main.lua", "t", sandbox))
chunk()

local page = pages[1]
local function frame(dt) game.now = game.now+(dt or 100); onFrame() end
local function item(prefix)
    for _, it in ipairs(page.items) do if it.label:sub(1, #prefix) == prefix then return it end end
end
local function press(prefix, dt)
    local it = item(prefix)
    check("item "..prefix, it ~= nil and it.fn ~= nil)
    if it and it.fn then if it.kind == "toggle" then it.fn(not it.on) else it.fn() end end
    frame(dt)
end
local function text() local t = {} for _, it in ipairs(page.items) do t[#t+1] = it.label end return table.concat(t, "\n") end
local function trialLog() return files["trial.log"] or "" end

check("selfcheck passed at load", trialLog():find("selfcheck 0 of %d+ failed") ~= nil, trialLog():match("selfcheck[^\n]*"))
check("no FAIL in selfcheck", not trialLog():find("FAIL "))
check("PAGEDOWN bound", hotkeys.PAGEDOWN ~= nil)
frame()
check("before placement only Place is offered", item("Place counter here") ~= nil and not item("Use the counter"))

for _, bad in ipairs({0/0, math.huge, -math.huge}) do
    game.pos.y = bad
    press("Place counter here")
    check("invalid position refused", item("Place counter here") ~= nil)
end
game.pos.y = -200.0
game.ped = 0
press("Place counter here")
check("missing ped refused", item("Place counter here") ~= nil)
game.ped = nil

-- Placement measures the player position.
hotkeys.PAGEDOWN(); frame()
check("placed at the measured position", trialLog():find("placed counter at the measured player position 500.00 %-200.00 5.00") ~= nil)
check("page opened", page.opened == 1)
check("synthetic label shown", text():find("TRIAL · synthetic ledger") ~= nil)
check("closed counter offers Use", item("Use the counter") ~= nil and text():find("Use the Club counter") ~= nil)

-- Unknown position (test toggle), then a real out-of-range reading.
press("TEST: report position unknown")
press("Use the counter")
check("unknown position keeps it closed", item("Use the counter") ~= nil and not item("Leave counter"), text())
press("TEST: report position unknown")
game.pos.x = 510.0; frame()
press("Use the counter")
check("10 m away keeps it closed", not item("Leave counter"))
game.pos.x = 502.0; frame()
press("Use the counter")
check("2 m away opens the list", item("Leave counter") ~= nil, text())
check("credit shown", text():find("Club credit   $400") ~= nil)

-- Select a fish, ask for the sale, Cancel.
press("[ ] Bluegill")
press("Sell 1 fish")
check("offer shows before and after", text():find("Club credit   $400 %-> %$") ~= nil, text())
press("Cancel")
check("Cancel back at the list", item("Leave counter") ~= nil)
press("Leave counter")
check("Leave closes", item("Use the counter") ~= nil and trialLog():find(" commit %d") == nil)

-- Confirmed sale, with a too-early confirm first.
press("Use the counter"); press("[ ] Bluegill"); press("Sell 1 fish", 50)
press("Confirm", 50)
check("confirm within 300 ms ignored", trialLog():find(" commit 1 ") == nil)
frame(400)
press("Confirm")
check("one commit", select(2, trialLog():gsub(" commit %d+ ", "")) == 1 and trialLog():find(" commit 1 Sold 1 fish") ~= nil, trialLog():match(" commit [^\n]*"))
check("after credit", trialLog():find("after  credit=410 ") ~= nil)
-- Repeated activation of the same position (held Enter) on the result and after.
frame(); check("result shows the receipt", text():find("Receipt r:e02d:1") ~= nil, text())
press("Continue"); frame()
check("Continue returns to the list", item("Leave counter") ~= nil)
check("repeat after result commits nothing more", trialLog():find(" commit 2 ") == nil)

-- Walk away with an open list, then a vehicle.
game.pos.x = 520.0; frame()
check("walking away closes", item("Use the counter") ~= nil)
game.pos.x = 501.0; game.vehicle = true; frame(); press("Use the counter")
check("in a vehicle it stays closed with a reason", text():find("Get out of the vehicle") ~= nil, text())
game.vehicle = nil; frame(); press("Use the counter")
check("missing vehicle state blocks entry", not item("Leave counter") and text():find("Vehicle state unknown"))
game.vehicle = false
game.minute = "bad"; frame()
game.minute = nil

-- Position read failure is unknown, not a reading at the origin.
game.coords = false; frame(); press("Use the counter")
check("failed coordinates keep it closed", item("Leave counter") == nil)
game.coords = true

press("Remove counter")
check("remove returns to placement", item("Place counter here") ~= nil)
check("only trial.log written", next(files) == "trial.log" and next(files, "trial.log") == nil)
for _, n in ipairs(notices) do check("notice is a trial notice", n:find("^Counter trial:") ~= nil, n) end

if failures > 0 then print(failures.." failures"); os.exit(1) end
print("counter trial: ok")
