-- E02f: the packaged Club with the E02c counter on the Club's own ledger view. Runs the script
-- folder as package.sh stages it, inside a sandbox shaped like ViceHook (no dofile, io, debug or
-- require, text-only load, plain file names, write_file raises on failure). The owner, mission,
-- stow, position, location, eligibility and controller events are synthetic and live only here.
-- No game, controller, wallet or real save. Usage: lua5.4 test.lua <staged script folder>
local dir = assert(arg[1], "usage: test.lua <staged script folder>")
local L = dofile("capabilities/shop/ledger/ledger.lua")
local shop = L.shop

local function slurp(path) local f = assert(io.open(path, "rb")); local t = f:read("a"); f:close(); return t end
local packaged = {}
for _, n in ipairs({"main.lua", "species.txt", "guide.txt", "shop.lua", "ledger.lua", "counter.lua"}) do
    packaged[n] = slurp(dir.."/"..n)
end
assert(packaged["main.lua"] == slurp("Club/main.lua") and packaged["counter.lua"] == slurp("capabilities/counter/counter.lua"),
    "staged folder differs from the sources")
local cat = assert(shop.parse_catalogue(packaged["species.txt"], packaged["guide.txt"]))
local BLUEGILL, CHUB, BASS = "7EFE132328B8A025", "F2ECFE4F3DADC788", "763AEC56FEF02612"
local MIXED = {{BLUEGILL,"0.6"},{CHUB,"0.7"},{BASS,"1.2"},{BLUEGILL,"0.4"},{CHUB,"0.9"},
    {BASS,"6.2"},{BLUEGILL,"0.5"},{CHUB,"0.5"},{BASS,"0.8"},{BLUEGILL,"0.3"}}
local JASON, LUCIA = "acct1.slotA.l1.jason", "acct1.slotA.l1.lucia"
local SPOT = {x=100.0, y=-50.0, z=2.0}   -- made up; not a place in the game

local passed = 0
local function case(name, fn) fn(); passed = passed+1; io.write("ok  ", name, "\n") end
local function copy(t) local n = {}; for k, v in pairs(t) do n[k] = v end; return n end

-- One Club process. world = {files, session, owner, mission, stow, fault, desk}.
-- desk = {at=metres from the spot or nil, eligible, why, queue, onInputs, onPosition, location}.
local function club(world)
    local files = world.files
    for n, t in pairs(packaged) do files[n] = files[n] or t end
    local c = {notes={}, now=0, world=world, shows=0}
    local function safe(n) assert(type(n) == "string" and n:match("^[%w_%-][%w_%-%.]*$") and not n:find("..", 1, true), n) end
    local clock = {YEAR=2026, MONTH=5, DAY_OF_MONTH=10, HOURS=12, MINUTES=0}
    local evidence = world.owner ~= false and {
        identity=function()
            if world.onIdentity then world.onIdentity() end
            return world.owner and {owner=world.owner, verified=true} or nil
        end,
        landing_owner=function(landing)
            return world.owner and {owner=world.owner, verified=true, session=tostring(world.session), landing=landing} or nil
        end,
        mission=function() return world.mission end,
        stow=function(landing)
            local s = world.stow and world.stow[landing]
            return s and {verified=true, session=tostring(world.session), landing=landing, key=s.key, oz=s.oz} or nil
        end,
        area=function(landing) return {session=tostring(world.session), landing=landing, permitted=true} end,
    } or nil
    local d = world.desk
    local binding = d and {
        location=function() if d.location ~= nil then return d.location end return SPOT end,
        position=function()
            if d.onPosition then d.onPosition() end
            if d.raw ~= nil then return d.raw end
            return d.at and {x=SPOT.x+d.at, y=SPOT.y, z=SPOT.z, verified=true} or nil
        end,
        inputs=function()
            if d.onInputs then d.onInputs() end
            local q = d.queue or {}
            d.queue = {}
            return q
        end,
        eligible=function() return d.eligible, d.why end,
        show=function(v, text) c.view, c.text, c.shows = v, text, c.shows+1 end,
    }
    local vh = {
        session=function() return world.session end,
        read_file=function(n) safe(n); return files[n] end,
        write_file=function(n, v)
            safe(n); assert(type(v) == "string" and #v <= 4*1024*1024)
            if n == "club.txt" then world.writes = (world.writes or 0)+1 end
            local f = world.fault and world.fault(n, v)
            if f == "fail" then error("could not write "..n) end
            if f == "torn" then files[n] = v:sub(1, #v//2); error("could not write "..n) end
            files[n] = v
            if f == "lost" then error("could not write "..n) end
        end,
        on_frame=function(fn) c.frame = fn end,
        log=function() end, ticks=function() return c.now end,
        notify=function(t) c.notes[#c.notes+1] = t end,
        native=function(name)
            local k = name:match("^CLOCK::GET_CLOCK_(.+)$")
            if k then
                if c.clockError then error("clock unavailable") end
                return clock[k]
            end
            if name == "PLAYER::PLAYER_PED_ID" then return 1 end
            if name:find("INVENTORY_ID_FROM_PED") then return 7 end
            if name:find("ITEM_COUNT_WITH_ITEMID") then return 100 end
            error("unexpected native "..name)
        end,
        page=function() return {clear=function() c.menu = {} end, info=function() end,
            action=function(_, label, fn) c.menu[label] = fn end} end,
        club_evidence=evidence,
        club_counter=binding,
    }
    local env = {vh=vh, string=string, table=table, math=math, utf8=utf8, coroutine=coroutine,
        os={time=os.time, clock=os.clock, date=os.date, difftime=os.difftime}}
    for _, k in ipairs({"assert","error","ipairs","next","pairs","pcall","rawequal","rawget","rawlen",
        "rawset","select","setmetatable","getmetatable","tonumber","tostring","type","xpcall"}) do env[k] = _G[k] end
    env.load = function(chunk, name, _, e) return load(chunk, name, "t", e or env) end
    env._G = env
    c.clock = clock
    assert(load(files["main.lua"], "=Club/main.lua", "t", env))()
    function c.tick(ms) c.now = c.now+(ms or 300); c.frame() end
    function c.land(list)
        local text = files["landings.txt"]
        if not text or not text:match("^"..world.session.."\n") then text = world.session.."\n" end
        local n = 0
        for id in text:gmatch("\n(%d+) ") do n = math.max(n, tonumber(id)) end
        for _, l in ipairs(list) do
            n = n+1
            text = text..n.." "..l[1].." "..l[2].." 1\n"
            files["landings.txt"] = text
            c.tick()
        end
        return n
    end
    function c.phone() return files["phone.txt"] end
    function c.has(text) return c.phone():find(text, 1, true) ~= nil end
    function c.press(label)
        local t = c.phone():match("\n!([^|\n]+)|"..label:gsub("%p", "%%%0"))
        assert(t, "no button "..label)
        files["action.txt"] = t
        c.tick()
    end
    -- Controller edges through the binding: a press is a down edge and an up edge.
    function c.key(k, held)
        d.queue = d.queue or {}
        d.queue[#d.queue+1] = {key=k, down=true}
        if not held then d.queue[#d.queue+1] = {key=k, down=false} end
        c.tick()
    end
    function c.pick(id) d.queue = {{key="pick", id=id}}; c.tick() end
    function c.screen() return c.view and c.view.screen end
    function c.row(id)
        for _, r in ipairs(c.view and c.view.rows or {}) do if r.id == id then return r end end
    end
    function c.says(text) return c.text and c.text:find(text, 1, true) ~= nil end
    return c
end

local function view(files, owner, session)
    local st = {read=function(n) return files[n] end, replace=function(n, t) files[n] = t; return true end}
    return L.load(st, cat, {owner=owner or JASON, session=tostring(session or 111), verified=true}), st
end
local function desk() return {at=1.5, eligible=true, queue={}} end
local function price(key) return cat.guide[key].price end
local function receipts(files)
    local out = {}
    for line in files["club.txt"]:gmatch("shop receipt ([^\n]+)") do out[#out+1] = line end
    return out
end
-- Sells the given fish at the counter: open, select, sell, confirm. Leaves the result screen up.
local function sell(c, ids)
    if c.screen() ~= "list" then c.key("use") end
    assert(c.screen() == "list", c.text)
    for _, id in ipairs(ids) do c.pick("fish:"..id) end
    c.pick("sell")
    assert(c.screen() == "confirm", c.text)
    c.key("accept")
end

-- A managed ledger after ten legacy landings ($420, 100 XP), linked by Jason in session 111.
local base
do
    local w = {files={}, session=111, owner=false}
    club(w).land(MIXED)
    w.owner, w.mission = JASON, false
    local c = club(w)
    c.tick()
    c.press("Link Club ledger to this save")
    assert(assert(view(w.files)).state.pending == 420)
    base = copy(w.files)
end
-- Base plus a Shore pass and verified keeps of landings 11.. (Bluegill, Chub, Bass, ...).
local function stocked(n)
    local w = {files=copy(base), session=111, owner=JASON, mission=false, stow={}, desk=desk()}
    local c = club(w)
    c.tick()
    c.press("Buy Shore 7d  $75")
    local kinds = {{BLUEGILL, "0.6", 9}, {CHUB, "0.7", 11}, {BASS, "1.2", 19}}
    for i = 1, n do
        local k = kinds[(i-1)%3+1]
        local id = 10+i
        w.stow[id] = {key=k[1], oz=k[3]}
        c.land({{k[1], k[2]}})
        c.press("Keep this fish")
    end
    assert(#assert(view(w.files)).state.cooler == n)
    return w, c
end

case("unbound and legacy Clubs are unchanged; a bound legacy Club shows no counter", function()
    local plain = {files={}, session=111, owner=false}
    club(plain).land(MIXED)
    local bound = {files={}, session=111, owner=false, desk=desk()}
    local c = club(bound)
    c.land(MIXED)
    c.key("use")
    for _, n in ipairs({"club.txt", "phone.txt", "logbook.txt"}) do assert(plain.files[n] == bound.files[n], n) end
    assert(c.shows == 0 and bound.files["shop-anchor.txt"] == nil, "counter appeared without a ledger")
    -- Managed but unbound: the E02e Club exactly, no counter module loaded.
    local w = {files=copy(base), session=111, owner=JASON, mission=false}
    local c2 = club(w)
    c2.land({{BASS, "6.2"}})
    assert(assert(view(w.files)).state.total == 11 and c2.view == nil)
end)

case("earn, pass, keep a verified catch, sell once at the counter, upgrade, phone and reload", function()
    local w = {files=copy(base), session=111, owner=JASON, mission=false, stow={}, desk=desk()}
    local c = club(w)
    c.tick()
    -- Earn: ten more landings complete contracts. Then the pass on the phone app.
    c.land(MIXED)
    local v = assert(view(w.files))
    assert(v.state.total == 20 and v.state.pending > 420)
    c.press("Buy Shore 7d  $75")
    -- Keep a verified legal catch, landing 21.
    w.stow[21] = {key=BASS, oz=19}
    c.land({{BASS, "1.2"}})
    c.press("Keep this fish")
    v = assert(view(w.files))
    assert(#v.state.cooler == 1 and v.state.cooler[1].id == "111:21" and v.state.cooler[1].legal)
    local credit, serial = v.state.pending, v.state.serial
    -- At the counter: the prompt, then the list from the Club's own view.
    assert(c.view.prompt == "Use the Club counter", c.text)
    c.key("use")
    assert(c.screen() == "list" and c.says("Club credit   $"..credit) and c.row("fish:111:21").enabled)
    -- D-pad: down from the first row moves focus; pick then sells exactly that fish.
    c.key("down")
    assert(c.view.focus == "pass:2")
    sell(c, {"111:21"})
    assert(c.screen() == "result" and c.says("Sold 1 fish   +$"..price(BASS)) and c.says("Receipt r:111:"..(serial+1)), c.text)
    v = assert(view(w.files))
    assert(v.state.pending == credit+price(BASS) and #v.state.cooler == 0 and v.state.serial == serial+1)
    local r = receipts(w.files)
    assert(r[#r]:find(" sell ", 1, true) and r[#r]:find("111:21", 1, true))
    -- The phone shows the same balance and the empty cooler at once.
    assert(c.has("$"..v.state.pending.." pending") and c.has("# STORED   /   0 OF 6"))
    -- Upgrade at the counter.
    c.key("accept")
    c.pick("upgrade")
    c.key("accept")
    assert(c.says("Cooler upgraded   -$100"), c.text)
    v = assert(view(w.files))
    assert(v.state.capacity == 9 and v.state.pending == credit+price(BASS)-100 and c.has("0 OF 9"))
    -- Wallet header line follows the shared balance for the bridge.
    assert(tonumber(w.files["club.txt"]:match("^v1 %S+ %d+ %d+ (%d+)")) == v.state.pending)
    -- Reload: a new Lua state reads the same revision; the counter opens with the same credit.
    local files = copy(w.files)
    local w2 = {files=files, session=111, owner=JASON, mission=false, desk=desk()}
    local c2 = club(w2)
    c2.tick()
    assert(c2.has("$"..v.state.pending.." pending") and c2.has("0 OF 9"))
    c2.key("use")
    assert(c2.says("Club credit   $"..v.state.pending) and c2.says("Cooler to 12 slots"))
    assert(files["club.txt"] == w.files["club.txt"], "a reload wrote")
    -- A new session continues from the same receipts.
    local w3 = {files=copy(w.files), session=222, owner=JASON, mission=false, desk=desk()}
    club(w3).tick()
    local v3 = assert(view(w3.files, JASON, 222))
    assert(v3.state.pending == v.state.pending and v3.state.serial == v.state.serial)
end)

case("no pass and expiry: keeps refuse, sales still work, a pass bought at the counter keeps", function()
    local w = {files=copy(base), session=111, owner=JASON, mission=false, stow={[11]={key=BLUEGILL, oz=9}}, desk=desk()}
    local c = club(w)
    c.land({{BLUEGILL, "0.6"}})
    assert(c.has("!|Keep   /   Buy Shore licence to keep this fish"))
    c.key("use")
    assert(c.says("Pass   none"))
    c.pick("pass:1")
    c.key("accept")
    assert(c.says("Pass bought   -$75"), c.text)
    c.clock.HOURS = 13; c.tick()
    c.press("Keep this fish")
    local v = assert(view(w.files))
    assert(v.state.level == 1 and #v.state.cooler == 1)
    -- Expiry: eight game days later the pass is expired; keeps refuse, the fish still sells.
    c.clock.DAY_OF_MONTH = 18; c.tick()
    w.stow[12] = {key=CHUB, oz=11}
    c.land({{CHUB, "0.7"}})
    assert(c.has("!|Keep   /   Buy Shore licence to keep this fish"))
    c.key("accept")   -- leave the result screen
    assert(c.says("Shore expired"), c.text)
    sell(c, {"111:11"})
    assert(c.says("Sold 1 fish"), c.text)
    c.key("accept")
    c.pick("pass:1")
    c.key("accept")
    assert(c.says("Pass bought"), c.text)
    v = assert(view(w.files))
    assert(#v.state.cooler == 0 and v.state.level == 1 and v.state.expiry > 0)
end)

case("full cooler: keep refuses until a counter sale frees a slot", function()
    local w, c = stocked(6)
    w.stow[17] = {key=BASS, oz=19}
    c.land({{BASS, "1.2"}})
    assert(c.has("!|Keep   /   Cooler full"))
    sell(c, {"111:11"})
    assert(c.says("Sold 1 fish"))
    c.tick()
    c.press("Keep this fish")
    local v = assert(view(w.files))
    assert(#v.state.cooler == 6 and v.state.cooler[6].id == "111:17")
end)

case("duplicates: held and repeated confirms, spam while saving, a sold fish never sells again", function()
    local w, c = stocked(2)
    local credit = assert(view(w.files)).state.pending
    c.key("use"); c.pick("fish:111:11"); c.pick("sell")
    -- The A that is still held from opening the offer is a repeat; a fresh A within 300 ms is ignored.
    w.desk.queue = {{key="accept", down=true}}; c.tick(100)
    w.desk.queue = {{key="accept", down=false}}; c.tick(50)
    w.desk.queue = {{key="accept", down=true}, {key="accept", down=false}}; c.tick(50)
    assert(c.screen() == "confirm" and #receipts(w.files) == 1)
    w.desk.queue = {{key="accept", down=true}, {key="accept", down=false}, {key="accept", down=true},
        {key="accept", down=false}, {key="pick", id="confirm"}}
    c.tick(300)
    assert(c.says("Sold 1 fish") and #receipts(w.files) == 2)
    for _ = 1, 5 do c.key("accept"); c.pick("sell"); c.pick("confirm") end
    local v = assert(view(w.files))
    assert(#receipts(w.files) == 2 and v.state.pending == credit+price(BLUEGILL) and #v.state.cooler == 1)
    assert(c.row("fish:111:11") == nil and c.row("fish:111:12"))
end)

case("cancel and leave change nothing", function()
    local w, c = stocked(1)
    local snap, writes = w.files["club.txt"], w.writes
    c.key("use"); c.pick("fish:111:11"); c.pick("sell")
    c.key("back")
    assert(c.screen() == "list" and c.says("Cancelled. Nothing changed"))
    c.pick("pass:2")   -- Coastal needs 250 XP: refused with a reason
    assert(c.screen() == "list")
    c.pick("leave")
    assert(c.screen() == "closed")
    c.key("use"); c.key("back")
    assert(c.screen() == "closed" and w.files["club.txt"] == snap and w.writes == writes)
end)

case("competing app purchase: a stale offer drops; same-frame purchases both apply once", function()
    local w, c = stocked(1)
    local credit = assert(view(w.files)).state.pending
    c.key("use"); c.pick("upgrade")
    assert(c.screen() == "confirm")
    c.press("Upgrade to 9 slots   $100")   -- the phone app buys it first
    c.tick()                               -- the offer drops on the next frame
    assert(c.screen() == "list" and c.says("Your Club credit or cooler changed"), c.text)
    c.pick("confirm")   -- no offer is open: nothing to confirm
    local v = assert(view(w.files))
    assert(v.state.capacity == 9 and v.state.pending == credit-100 and #receipts(w.files) == 2)
    -- Counter sale and an app press in the same frame. The sale commits first and republishes
    -- the phone, so the older button ticket does nothing. A fresh press applies once.
    c.pick("fish:111:11"); c.pick("sell")
    w.desk.queue = {{key="pick", id="confirm"}}
    w.files["action.txt"] = c.phone():match("\n!([^|\n]+)|Upgrade to 12 slots")
    c.tick()
    v = assert(view(w.files))
    assert(c.says("Sold 1 fish"), c.text)
    assert(v.state.capacity == 9 and v.state.pending == credit-100+price(BLUEGILL) and #v.state.cooler == 0)
    c.tick()
    assert(#receipts(w.files) == 3, "stale phone ticket applied")
    c.press("Upgrade to 12 slots   $200")
    v = assert(view(w.files))
    assert(v.state.capacity == 12 and v.state.pending == credit-100+price(BLUEGILL)-200 and #receipts(w.files) == 4)
end)

case("walking away and remote sales: closed counter, and the commit re-measures", function()
    local w, c = stocked(2)
    local snap = w.files["club.txt"]
    w.desk.at = 12
    c.key("use")
    assert(c.screen() == "closed" and c.view.prompt == nil, "remote counter opened")
    w.desk.at = 3.5
    c.key("use"); c.pick("fish:111:11"); c.pick("sell")
    w.desk.at = 6
    c.tick()
    assert(c.screen() == "closed" and c.says("You walked away. Nothing was sold or bought"))
    -- The controller sees 1.5 m, but the Club's own reading at commit is 9 m: refused.
    w.desk.at = 1.5
    c.key("use"); c.pick("fish:111:11"); c.pick("sell")
    local n = 0
    w.desk.onPosition = function() n = n+1; if n == 2 then w.desk.at = 9 end end
    c.key("accept")
    w.desk.onPosition = nil
    c.tick()
    assert(c.says("Not saved. Nothing changed"), c.text)
    -- Unverified or missing readings never open it.
    w.desk.at = 1.5; w.desk.raw = {x=SPOT.x, y=SPOT.y, z=SPOT.z}
    c.key("accept"); c.key("use")
    assert(c.screen() == "closed")
    w.desk.raw = nil
    assert(w.files["club.txt"] == snap and #receipts(w.files) == 1)
end)

case("owner and mission changes close the counter and refuse at commit", function()
    for _, flip in ipairs({"owner", "mission", "unknown mission", "eligibility"}) do
        local w, c = stocked(1)
        local snap = w.files["club.txt"]
        c.key("use"); c.pick("fish:111:11"); c.pick("sell")
        -- Changed between frames: the counter closes the offer.
        local function change()
            if flip == "owner" then w.owner = LUCIA
            elseif flip == "mission" then w.mission = true
            elseif flip == "unknown mission" then w.mission = nil
            else w.desk.eligible, w.desk.why = false, "Get out of the vehicle" end
        end
        change(); c.tick()
        assert(c.screen() == "closed" and c.says("Nothing was sold or bought"), flip)
        assert(w.files["club.txt"] == snap, flip)
        if flip ~= "owner" then
            -- Changed after the controller read its frame, on the confirm frame itself: the
            -- controller proposes, and the Club's own re-check at commit refuses.
            w.mission, w.desk.eligible, w.desk.why = false, true, nil
            c.tick(); c.key("use"); c.pick("fish:111:11"); c.pick("sell")
            assert(c.screen() == "confirm", flip)
            w.desk.queue = {{key="pick", id="confirm"}}
            local n = 0
            w.onIdentity = function() n = n+1; if n == 2 then change(); w.onIdentity = nil end end
            c.tick()
            assert(n == 2 and c.screen() ~= "confirm", flip)
            w.mission, w.desk.eligible, w.desk.why = false, true, nil
            c.tick()
            assert(c.says("Not saved. Nothing changed"), flip..": "..tostring(c.text))
            assert(w.files["club.txt"] == snap and #receipts(w.files) == 1, flip)
        end
    end
    -- Owner change on the confirm frame: the Club stops for review and nothing is written.
    local w, c = stocked(1)
    local snap = w.files["club.txt"]
    c.key("use"); c.pick("fish:111:11"); c.pick("sell")
    w.desk.queue = {{key="pick", id="confirm"}}
    local n = 0
    w.onIdentity = function() n = n+1; if n == 2 then w.owner = LUCIA; w.onIdentity = nil end end
    c.tick()
    assert(w.files["club.txt"] == snap and c.has("# CLUB NEEDS REVIEW"), c.text)
    w.owner = JASON
    c.tick(); c.key("use")
    assert(c.screen() == "closed" and w.files["club.txt"] == snap)
end)

case("pending wallet claim blocks every counter commit", function()
    local w, c = stocked(1)
    local credit = assert(view(w.files)).state.pending
    c.key("use"); c.pick("fish:111:11"); c.pick("sell")
    c.menu["Claim $"..credit.." for current character"]()
    c.tick()
    assert(c.screen() == "list" and c.says("Wallet claim pending"), c.text)
    c.pick("sell")
    assert(c.screen() == "list" and c.says("Finish the wallet claim in ViceMenu first"), c.text)
    assert(#receipts(w.files) == 1 and #assert(view(w.files)).state.cooler == 1)
end)

case("a claim opened between proposal and commit refuses at commit", function()
    local w, c = stocked(1)
    c.key("use"); c.pick("fish:111:11"); c.pick("sell")
    local credit = assert(view(w.files)).state.pending
    w.desk.queue = {{key="pick", id="confirm"}}
    local n = 0
    -- Re-entrant on purpose: the ViceMenu claim runs inside the commit's owner check.
    w.onIdentity = function()
        n = n+1
        if n == 2 then w.onIdentity = nil; c.menu["Claim $"..credit.." for current character"]() end
    end
    c.tick(); c.tick()
    local v = assert(view(w.files))
    assert(v.state.claim:match("^claim ") and #v.state.cooler == 1 and #receipts(w.files) == 1)
    assert(c.says("Not saved. Nothing changed") or c.says("Wallet claim pending"), c.text)
end)

case("stale write: a second writer under the Club is never overwritten", function()
    local w, c = stocked(1)
    c.key("use"); c.pick("upgrade")
    -- Another writer commits a new revision behind the Club's view.
    local v, st = view(w.files)
    local ctx = {owner=JASON, session="111", tick=1, minute=1, channel="app"}
    assert(L.confirm(st, cat, v, assert(L.quote(v, cat, ctx, {kind="upgrade"})), ctx))
    local outside = w.files["club.txt"]
    c.key("accept")
    c.tick()   -- the refusal settles against the Club's last view on the next frame
    assert(c.says("Not saved. Nothing changed"), c.text)
    assert(w.files["club.txt"] == outside and c.has("# CLUB NEEDS REVIEW\nstale snapshot"))
end)

case("torn, failed and lost writes: unknown results are never retried, a readback settles", function()
    -- Torn: the commit may have landed. Review, "not confirmed", no second write, ever.
    local w, c = stocked(1)
    local writes
    w.fault = function(n) if n == "club.txt" then return "torn" end end
    c.key("use"); c.pick("fish:111:11"); c.pick("sell"); c.key("accept")
    writes = w.writes
    assert(c.has("# CLUB NEEDS REVIEW") and c.screen() == "pending", c.text)
    local told = false
    for _ = 1, 40 do
        c.tick(); c.key("accept"); c.pick("sell"); c.pick("confirm")
        told = told or c.says("Save not confirmed yet")
    end
    assert(told and c.screen() == "closed" and c.view.prompt == "Club needs review", c.text)
    assert(w.writes == writes, "retried an unknown write")
    w.fault = nil
    local c2 = club({files=w.files, session=111, owner=JASON, mission=false, desk=desk()})
    c2.tick(); c2.key("use")
    assert(c2.has("# CLUB NEEDS REVIEW") and c2.shows == 0, "counter offered on a locked ledger")
    -- Failed: nothing landed. Review, nothing sold; a restart shows the old cooler.
    w, c = stocked(1)
    w.fault = function(n) if n == "club.txt" then return "fail" end end
    c.key("use"); c.pick("fish:111:11"); c.pick("sell"); c.key("accept")
    w.fault = nil
    assert(c.has("# CLUB NEEDS REVIEW"))
    assert(#assert(view(w.files)).state.cooler == 1)
    -- Lost acknowledgement: written but raised. The readback holds the exact receipt: Saved.
    w, c = stocked(1)
    local credit = assert(view(w.files)).state.pending
    w.fault = function(n) if n == "club.txt" then return "lost" end end
    c.key("use"); c.pick("fish:111:11"); c.pick("sell"); c.key("accept")
    w.fault = nil
    assert(c.says("Sold 1 fish"), c.text)
    assert(not c.has("# CLUB NEEDS REVIEW") and assert(view(w.files)).state.pending == credit+price(BLUEGILL))
end)

case("simulated keeps and illicit entries are not bought at the counter", function()
    local w = {files={}, session=111, owner=false}
    local c = club(w)
    c.land(MIXED)
    c.clock.HOURS = 13; c.tick()
    c.press("Buy Shore 7d  $75")
    c.land({{BLUEGILL, "0.6"}})
    c.press("Keep this fish")   -- legacy, simulated keep
    w.owner, w.mission, w.desk = JASON, false, desk()
    local c2 = club(w)
    c2.tick()
    c2.press("Link Club ledger to this save")
    c2.tick()
    c2.key("use")
    local row = c2.row("fish:legacy:111:1")
    assert(row and not row.enabled and row.reason == "Not bought here", c2.text)
    assert(c2.row("sell").enabled == false)
    c2.pick("fish:legacy:111:1"); c2.pick("sell")
    assert(c2.screen() == "list" and #receipts(w.files) == 0)
end)

case("malformed binding values never throw or write", function()
    local junk = {nil, false, 1, "x", {}, {x="1", y=0, z=0}, {x=0/0, y=0, z=0}, {x=1e300, y=0, z=0},
        setmetatable({}, {__index=function() error("boom") end})}
    for i = 1, #junk+1 do
        local w, c = stocked(1)
        local snap = w.files["club.txt"]
        local j = junk[i]
        w.desk.raw = j
        w.desk.queue = {j, {key="use"}, {key=j}, {key="pick", id=j}}
        c.tick()
        w.desk.eligible, w.desk.why = j, j
        c.key("use"); c.pick("sell"); c.key("accept")
        assert(w.files["club.txt"] == snap, i)
    end
    -- A binding without a usable location stays off; one whose calls raise never stops the Club.
    local w = {files=copy(base), session=111, owner=JASON, mission=false, desk=desk()}
    w.desk.location = {x="far"}
    local c = club(w)
    c.key("use")
    assert(c.shows == 0)
    w.desk.onInputs = function() error("controller gone") end
    w.desk.location = nil
    c.key("use")
    c.land({{BASS, "6.2"}})
    assert(assert(view(w.files)).state.total == 11)
end)

-- Game minutes as Club/main.lua counts them (zero-based month).
local function gm(y, m, d, h, n)
    m = m+1
    if m < 3 then y = y-1; m = m+12 end
    return (365*y+y//4-y//100+y//400+(153*(m-3)+2)//5+d)*1440+h*60+n
end

case("review #28 · 1: a pass at the counter needs the game clock read again at commit", function()
    local faults = {
        {"unknown", function(c) c.clock.HOURS = nil end},
        {"raising", function(c) c.clockError = true end},
        {"not an integer", function(c) c.clock.MINUTES = 1.5 end},
        {"backwards", function(c) c.clock.HOURS = 11 end},
        {"jump ahead", function(c) c.clock.HOURS = 14 end},
        {"out of range", function(c) c.clock.MONTH = 12 end},
    }
    for _, f in ipairs(faults) do
        local w = {files=copy(base), session=111, owner=JASON, mission=false, desk=desk()}
        local c = club(w)
        c.tick()
        local snap = w.files["club.txt"]
        c.key("use"); c.pick("pass:1")
        assert(c.screen() == "confirm", f[1])
        f[2](c)   -- the Club's cached minute is still the good 12:00 reading
        c.key("accept")
        c.tick()
        assert(w.files["club.txt"] == snap and #receipts(w.files) == 0, f[1])
        assert(assert(view(w.files)).state.pending == 420 and c.says("Not saved. Nothing changed"), f[1]..": "..tostring(c.text))
    end
    -- A sale needs no clock: it still works with the clock unknown.
    local w, c = stocked(1)
    c.clock.HOURS = nil
    sell(c, {"111:11"})
    assert(c.says("Sold 1 fish"), c.text)
    -- A valid clock that moved on since the cached reading: the term starts at the new minute.
    w = {files=copy(base), session=111, owner=JASON, mission=false, desk=desk()}
    c = club(w)
    c.tick()
    c.key("use"); c.pick("pass:1")
    c.clock.MINUTES = 30
    c.key("accept")
    local v = assert(view(w.files))
    assert(v.state.level == 1 and v.state.pending == 345, c.text)
    assert(v.state.expiry == gm(2026, 5, 10, 12, 30)+7*1440, "expiry from a cached minute")
    -- The reviewer's exact repro.
    w = {files=copy(base), session=111, owner=JASON, mission=false, desk=desk()}
    c = club(w); c.tick(); c.key("use"); c.pick("pass:1"); c.clock.HOURS = nil; c.key("accept")
    assert(#receipts(w.files) == 0 and assert(view(w.files)).state.pending == 420)
end)

case("review #28 · 2: an owner change seen on a short frame holds the session", function()
    for _, gone in ipairs({LUCIA, "unknown"}) do
        local w, c = stocked(1)
        local snap = w.files["club.txt"]
        -- Shorter than the Club's 250 ms poll: only the counter frame sees it.
        w.owner = gone ~= "unknown" and gone or nil
        c.tick(10)
        w.owner = JASON
        c.tick(10)
        assert(w.files["club-hold.txt"] == "hold 111\n", gone)
        assert(c.has("# CLUB NEEDS REVIEW\nClub save owner changed"), gone)
        -- No sale after returning.
        c.key("use"); c.pick("fish:111:11"); c.pick("sell"); c.pick("confirm"); c.tick()
        assert(c.screen() == "closed" and #receipts(w.files) == 1, gone)
        -- No credit for landings made after the change, before or after a same-session restart.
        w.stow[12] = {key=BASS, oz=19}
        c.land({{BASS, "6.2"}})
        assert(w.files["club.txt"] == snap, gone)
        local c2 = club({files=w.files, session=111, owner=JASON, mission=false, stow={}, desk=desk()})
        c2.land({{BASS, "6.2"}})
        c2.key("use")
        assert(c2.has("Club save owner changed this session") and c2.shows == 0, gone)
        assert(w.files["club.txt"] == snap and #receipts(w.files) == 1, gone)
        -- A new game session continues from the last revision, without the held landings.
        local w3 = {files=w.files, session=222, owner=JASON, mission=false, desk=desk()}
        club(w3).tick()
        local v = assert(view(w.files, JASON, 222))
        assert(v.state.session == "222" and v.state.total == 11 and #v.state.cooler == 1, gone)
    end
    -- The reviewer's exact repro.
    local w, c = stocked(1)
    w.owner = LUCIA; c.tick(10); w.owner = JASON; c.tick(10)
    assert(w.files["club-hold.txt"] == "hold 111\n")
    c.key("use"); c.pick("fish:111:11"); c.pick("sell"); c.key("accept")   -- sell(c, ...) by hand
    assert(c.screen() == "closed")
    assert(#receipts(w.files) == 1 and #assert(view(w.files)).state.cooler == 1)
end)

io.write(passed, " cases passed\n")
