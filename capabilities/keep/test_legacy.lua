-- Failure case 2, reproduced against the unchanged Club/main.lua, then the same sequence
-- through the authority. Run from the repository root: lua5.4 capabilities/keep/test_legacy.lua
local K = dofile("capabilities/keep/authority.lua")
local files, notes, now, run = {}, {}, 0, 111
for _, name in ipairs({"species.txt", "guide.txt"}) do
    local f = assert(io.open("Club/" .. name)); files[name] = f:read("a"); f:close()
end
local hour, frame = 10, nil
vh = {session = function() return run end, read_file = function(n) return files[n] end,
    write_file = function(n, v) files[n] = v end, on_frame = function(fn) frame = fn end,
    log = function() end, ticks = function() return now end, notify = function(t) notes[#notes + 1] = t end,
    page = function() return {action = function() end, clear = function() end, info = function() end} end,
    native = function(name)
        local clock = {YEAR = 2026, MONTH = 4, DAY_OF_MONTH = 10, HOURS = hour, MINUTES = 0}
        return clock[name:match("GET_CLOCK_(.+)$")]
    end}
local KEY = "7EFE132328B8A025"  -- a Shore-tier species in Club/guide.txt
files["club.txt"] = "v1 111 0 0 0 1 0 - 0\nNone yet\nidle\nserial 0\ncup 1 0 0 0 0\nmember 1 2000000000 0 0 -\ncapacity 6\n"
files["landings.txt"] = "111\n"
local function tick(ms) now = now + (ms or 300); frame() end
local function land(seq) files["landings.txt"] = files["landings.txt"] .. seq .. " " .. KEY .. " 1.5 1\n" end
local function keepTicket() return files["phone.txt"]:match("\n!(%S+ keep)|Keep this fish") end
local function kept() local _, n = files["club.txt"]:gsub("\nkept ", ""); return n end

dofile("Club/main.lua")
tick()
land(1)
tick()
local seen = assert(keepTicket(), "keep offered")  -- what the prototype read from phone.txt
hour = 11                                         -- any republish (here the hour) replaces tickets
tick()
assert(keepTicket() ~= seen, "ticket replaced by the republish")
local before = #notes
files["action.txt"] = seen
tick()
assert(kept() == 0 and #notes == before, "reproduced: valid keep dropped silently after a republish")

land(2)
tick()
seen = assert(keepTicket())
now = now + 90000                                 -- the write lands just after the 90 s window
files["action.txt"] = seen
tick()
assert(kept() == 0 and #notes == before + 1, "reproduced: keep dropped silently at expiry")
land(3)
tick()
files["action.txt"] = assert(keepTicket())
tick()
assert(kept() == 1, "control: the current ticket keeps the fish")
print("keep legacy: ticket replaced and expired before validation reproduced OK")

-- Same sequence through the authority: the ticket belongs to the landing and failures are explicit.
local cooler, t = {}, 0
local auth = K.new({session = "111", generation = "g1", now = function() return t end,
    tierOf = function() return 1 end, licenceTier = function() return 1 end,
    capacity = function() return 6 end, stored = function() return #cooler end,
    store = function(e) cooler[#cooler + 1] = e; return true end,
    owner = function() return nil end, mission = function() return nil end})
auth:landed(1, KEY, 24)
local ticket = assert(auth:phoneTicket("111-300-1"))
t = t + 3600                                      -- republish with a new revision ticket
assert(auth:phoneTicket("111-3900-2") == ticket)
assert(auth:phoneKeep(ticket) and #cooler == 1)
auth:landed(2, KEY, 24)
ticket = assert(auth:phoneTicket("111-4000-3"))
t = t + 92000
local ok, why = auth:phoneKeep(ticket)
assert(not ok and why == "expired" and #cooler == 1)
print("keep legacy: landing-bound ticket survives republish, expiry is reported OK")
