-- E02e: the real Club app on the shared ledger. Runs the packaged script folder (flat, as
-- package.sh stages it) inside a sandbox shaped like ViceHook 0.9.0: no dofile, loadfile, io,
-- debug or require, text-only load, files by plain name only, write_file raises on failure.
-- Owner, stow, area and mission evidence are injected here only. No game, wallet or real save.
-- Usage: lua5.4 club_test.lua <staged script folder>
local dir = assert(arg[1], "usage: club_test.lua <staged script folder>")
local L = dofile("capabilities/shop/ledger/ledger.lua")
local shop = L.shop

local function slurp(path) local f = assert(io.open(path, "rb")); local t = f:read("a"); f:close(); return t end
local packaged = {}
for _, n in ipairs({"main.lua", "species.txt", "guide.txt", "shop.lua", "ledger.lua"}) do
    packaged[n] = slurp(dir.."/"..n)
end
assert(packaged["main.lua"] == slurp("Club/main.lua") and packaged["ledger.lua"] == slurp("capabilities/shop/ledger/ledger.lua"))
local cat = assert(shop.parse_catalogue(packaged["species.txt"], packaged["guide.txt"]))
local BLUEGILL, CHUB, BASS = "7EFE132328B8A025", "F2ECFE4F3DADC788", "763AEC56FEF02612"
local MIXED = {{BLUEGILL,"0.6"},{CHUB,"0.7"},{BASS,"1.2"},{BLUEGILL,"0.4"},{CHUB,"0.9"},
    {BASS,"6.2"},{BLUEGILL,"0.5"},{CHUB,"0.5"},{BASS,"0.8"},{BLUEGILL,"0.3"}}
local JASON, LUCIA = "acct1.slotA.l1.jason", "acct1.slotA.l1.lucia"

local passed = 0
local function case(name, fn) fn(); passed = passed+1; io.write("ok  ", name, "\n") end
local function copy(t) local n = {}; for k, v in pairs(t) do n[k] = v end; return n end

-- One Club process. world = {files, session, owner, mission, stow={[landing]=true}, fault}.
local function club(world)
    local files = world.files
    for n, t in pairs(packaged) do files[n] = files[n] or t end
    local c = {notes={}, now=0, world=world}
    local function safe(n) assert(type(n) == "string" and n:match("^[%w_%-][%w_%-%.]*$") and not n:find("..", 1, true), n) end
    local clock = {YEAR=2026, MONTH=5, DAY_OF_MONTH=10, HOURS=12, MINUTES=0}
    local evidence = world.owner ~= false and {
        identity=function() return world.owner and {owner=world.owner, verified=true} or nil end,
        landing_owner=function(landing)
            local owner=world.owner
            if world.landingOwners then owner=world.landingOwners[landing] end
            return owner and {owner=owner, verified=true, session=tostring(world.session), landing=landing} or nil
        end,
        mission=function(landing)
            if type(world.mission) == "function" then return world.mission(landing) end
            return world.mission
        end,
        stow=function(landing)
            local key = world.stow and world.stow[landing]
            return key and {verified=true, session=tostring(world.session), landing=landing, key=key.key, oz=key.oz} or nil
        end,
        area=function(landing) return {session=tostring(world.session), landing=landing, permitted=true} end,
    } or nil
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
            if k then return clock[k] end
            if name == "PLAYER::PLAYER_PED_ID" then return 1 end
            if name:find("INVENTORY_ID_FROM_PED") then return 7 end
            if name:find("ITEM_COUNT_WITH_ITEMID") then return 100 end
        end,
        page=function() return {clear=function() c.menu = {} end, info=function() end,
            action=function(_, label, fn) c.menu[label] = fn end} end,
        club_evidence=evidence,
    }
    local env = {vh=vh, string=string, table=table, math=math, utf8=utf8, coroutine=coroutine,
        os={time=os.time, clock=os.clock, date=os.date, difftime=os.difftime}}
    for _, k in ipairs({"assert","error","ipairs","next","pairs","pcall","rawequal","rawget","rawlen",
        "rawset","select","setmetatable","getmetatable","tonumber","tostring","type","xpcall"}) do env[k] = _G[k] end
    env.load = function(chunk, name, _, e) return load(chunk, name, "t", e or env) end
    env._G = env
    c.clock = clock
    assert(load(files["main.lua"], "=Club/main.lua", "t", env))()
    function c.tick() c.now = c.now+300; c.frame() end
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
    function c.press(label)
        local t = c.phone():match("\n!([^|\n]+)|"..label:gsub("%p", "%%%0"))
        assert(t, "no button "..label)
        files["action.txt"] = t
        c.tick()
    end
    function c.has(text) return c.phone():find(text, 1, true) ~= nil end
    return c
end

local function view(files, owner, session)
    local st = {read=function(n) return files[n] end, replace=function(n, t) files[n] = t; return true end}
    return L.load(st, cat, {owner=owner or JASON, session=tostring(session or 111), verified=true}), st
end
local function block(text)
    local out = {}
    for line in text:gmatch("([^\n]*)\n") do if line:match("^shop ") and not line:match("^shop rev") and not line:match("^shop end") then out[#out+1] = line end end
    return table.concat(out, "\n")
end
local function receipts(text)
    local out = {}
    for line in text:gmatch("shop receipt ([^\n]+)") do out[#out+1] = line end
    return table.concat(out, "\n")
end
local function wallet(text)
    local l1, l2, l3, l4 = text:match("^([^\n]*)\n([^\n]*)\n([^\n]*)\n([^\n]*)\n")
    return tonumber(l1:match("^v1 %S+ %d+ %d+ (%d+)")), l2, l3, l4
end

-- Shared lifecycle state for the cases below.
local life = {}

case("reward bound matches main.lua", function()
    local src = packaged["main.lua"]
    local most = 0
    for reward in src:gmatch('{"[^"]+", "[^"]+", %d+, (%d+)}') do most = math.max(most, tonumber(reward)) end
    assert(most == 150 and src:find("pending=pending+125", 1, true) and L.MAX_REWARD == most+125)
end)

case("no evidence: legacy Club unchanged, no ledger, no link offer", function()
    local w = {files={}, session=111, owner=false}
    local c = club(w)
    c.land(MIXED)
    assert(w.files["club.txt"]:match("^v1 111 10 10 420 ") and not w.files["club.txt"]:find("\nshop "))
    assert(w.files["shop-anchor.txt"] == nil and not c.has("Link Club ledger") and c.menu["Link Club ledger to this save"] == nil)
    -- Legacy keep flags survive import later as unsellable entries.
    life.legacy = copy(w.files)
end)

case("verified owner: explicit link, then pass, keep and upgrade through the ledger", function()
    local w = {files=copy(life.legacy), session=111, owner=JASON, mission=false, stow={}}
    local c = club(w)
    c.tick()
    assert(c.has("Link Club ledger to this save") and w.files["shop-anchor.txt"] == nil, "never imported silently")
    c.press("Link Club ledger to this save")
    local v = assert(view(w.files))
    assert(v.revision == 1 and v.state.pending == 420 and c.has("$420 pending"))
    c.press("Buy Shore 7d  $75")
    v = assert(view(w.files))
    assert(v.state.level == 1 and v.state.pending == 345 and #v.state.receipts == 1 and c.has("Shore owned"))
    -- A guide species with a verified stow can be kept; landing 11.
    w.stow[11] = {key=BLUEGILL, oz=9}
    c.land({{BLUEGILL, "0.6"}})
    assert(c.has("|Keep this fish"))
    c.press("Keep this fish")
    v = assert(view(w.files))
    assert(#v.state.cooler == 1 and v.state.cooler[1].id == "111:11" and v.state.cooler[1].legal and v.state.guard == 11)
    -- Without stow evidence the button is replaced by a reason; nothing is kept.
    c.land({{CHUB, "0.7"}})
    assert(c.has("!|Keep   /   Stow not verified"))
    -- Mission unknown blocks keeps and purchases.
    w.stow[13] = {key=BASS, oz=19}
    c.land({{BASS, "1.2"}})
    assert(c.has("|Keep this fish"))
    w.mission = nil
    c.clock.HOURS = 13; c.tick()   -- the hourly refresh republishes the page
    assert(c.has("!|Keep   /   Not during a mission"))
    local snap = w.files["club.txt"]
    c.press("Upgrade to 9 slots   $100")   -- mission still unknown
    assert(w.files["club.txt"] == snap and c.notes[#c.notes] == "Not during a mission")
    w.mission = false
    local credit = assert(view(w.files)).state.pending
    c.press("Upgrade to 9 slots   $100")
    v = assert(view(w.files))
    assert(v.state.capacity == 9 and v.state.pending == credit-100 and #v.state.receipts == 2)
    life.files, life.receipts, life.block = copy(w.files), receipts(w.files["club.txt"]), block(w.files["club.txt"])
end)

case("receipts, guard and ids survive later Club saves and a reload", function()
    local w = {files=copy(life.files), session=111, owner=JASON, mission=false, stow={}}
    local c = club(w)   -- reload: a new Lua state reading the committed files
    c.land({{CHUB, "0.5"}, {BASS, "6.2"}})
    local v = assert(view(w.files))
    assert(receipts(w.files["club.txt"]) == life.receipts)
    assert(v.state.guard == 11 and v.state.cooler[1].id == "111:11" and v.state.total == 15)
    local old = assert(L.shop.decode(life.block:gsub("shop ", ""):gsub("$", "\n"), cat))
    assert(v.state.serial == old.serial and v.state.serial == 2)
    -- Wallet header follows the shared balance; claim and wallet serial unchanged.
    local p, _, claim, serial = wallet(w.files["club.txt"])
    assert(p == v.state.pending and claim == "idle" and serial == "serial 0")
    -- A fresh start discards by ledger id too (landing 11 is the only entry).
    local d = copy(w.files)
    local cd = club({files=d, session=111, owner=JASON, mission=false})
    cd.tick(); cd.press("Discard first fish")
    assert(#assert(view(d)).state.cooler == 0)
    -- Kept landing 11 can never be kept again.
    local _, st = view(w.files)
    local why = select(2, L.keep(st, cat, v, {session="111", landing=11, key=BLUEGILL, oz=9},
        {owner=JASON, session="111", minute=v.state.expiry-1, area={session="111", landing=11, permitted=true}},
        {verified=true, session="111", landing=11, key=BLUEGILL, oz=9}))
    assert(why == "landing already kept", why)
    life.files = copy(w.files)
end)

case("legacy simulated keeps import as unsellable and stay that way", function()
    local w = {files={}, session=111, owner=false}
    local c = club(w)
    c.land(MIXED)
    -- Legacy play: buy Shore (legacy button) and keep a fish without any stow evidence.
    c.clock.HOURS = 13; c.tick()
    c.press("Buy Shore 7d  $75")
    c.land({{BLUEGILL, "0.6"}})
    c.press("Keep this fish")
    assert(w.files["club.txt"]:find("\nkept "..BLUEGILL.." 9 1\n", 1, true))
    w.owner = JASON; w.mission = false
    local c2 = club(w)
    c2.tick()
    c2.press("Link Club ledger to this save")
    local v = assert(view(w.files))
    assert(v.state.cooler[1].id:match("^legacy:") and v.state.cooler[1].legal == false)
    local ctx = {owner=JASON, session="111", tick=1000, minute=1, channel="shop",
        proximity={supplier=shop.supplier.id, session="111", tick=900, metres=1, verified=true}}
    local q, why = L.quote(v, cat, ctx, {kind="sell", ids={v.state.cooler[1].id}})
    assert(q == nil and why, "simulated keep quoted")
    -- main.lua may not flip a legacy flag either.
    local ls = {}
    for i, line in ipairs(v.club) do ls[i] = line:gsub("^(kept %x+ %d+ )1$", "%10") end
    local _, st = view(w.files)
    local snap = w.files["club.txt"]
    assert(select(2, L.save(st, cat, v, ls)) == "club save changes shop fields" and w.files["club.txt"] == snap)
    -- Discard through the ledger removes it; the flag line never flips.
    c2.press("Discard first fish")
    v = assert(view(w.files))
    assert(#v.state.cooler == 0 and not w.files["club.txt"]:find("\nkept ", 1, true))
end)

case("wallet claim: request, refusals while pending, paid settlement", function()
    local w = {files=copy(life.files), session=111, owner=JASON, mission=false, stow={}}
    local c = club(w)
    c.tick()
    local before = assert(view(w.files)).state.pending
    c.menu["Claim $"..before.." for current character"]()
    local p, _, claim, serial = wallet(w.files["club.txt"])
    assert(claim == ("claim 111 1 %d 100 %d"):format(before, c.now) and serial == "serial 1" and p == before)
    -- Shop actions refuse while the claim is open; buttons are gone.
    assert(c.has("!|Upgrade to 12 slots   $200   /   Claim pending") and not c.phone():find(" expand|", 1, true))
    local v = assert(view(w.files))
    assert(select(2, L.quote(v, cat, {owner=JASON, session="111", tick=1, minute=1, channel="app"}, {kind="upgrade"})) == "wallet claim pending")
    -- Landings still count while the claim is open.
    c.land({{BASS, "6.2"}})
    v = assert(view(w.files))
    local grown = v.state.pending
    assert(grown >= before and v.state.total == 16 and v.state.claim:match("^claim "))
    -- The bridge reports paid: credit drops by exactly the claimed amount, once.
    w.files["receipt.txt"] = v.state.claim:match("^claim (%d+ %d+ %d+ %d+)").." paid\n"
    c.tick(); c.tick()
    v = assert(view(w.files))
    assert(v.state.claim == "idle" and v.state.pending == grown-before)
    assert(receipts(w.files["club.txt"]) == life.receipts)
end)

case("pending claim across a restart: review, landings still saved, rollover after settling", function()
    local w = {files=copy(life.files), session=111, owner=JASON, mission=false, stow={}}
    local c = club(w)
    c.tick()
    local amount = assert(view(w.files)).state.pending
    c.menu["Claim $"..amount.." for current character"]()
    -- New process session while the claim is unknown.
    w.session = 222
    local c2 = club(w)
    c2.tick()
    local v = assert(view(w.files, JASON, 111))
    assert(v.state.session == "111" and w.files["club.txt"]:match("\nreview claim 111 1 "))
    c2.land({{CHUB, "0.9"}})
    v = assert(view(w.files, JASON, 111))
    assert(v.state.total == 16 and v.state.claim:match("^review "))
    assert(select(2, L.quote(v, cat, {owner=JASON, session="111", tick=1, minute=1, channel="app"}, {kind="upgrade"})) == "wallet claim pending")
end)

case("blocked payment keeps credit; then the session rolls over", function()
    local w = {files=copy(life.files), session=111, owner=JASON, mission=false, stow={}}
    local c = club(w)
    c.tick()
    local amount = assert(view(w.files)).state.pending
    c.menu["Claim $"..amount.." for current character"]()
    w.session = 222
    -- Bridge answered blocked before the restart: the new session settles it, then rolls over.
    local claim = w.files["club.txt"]:match("\n(claim [^\n]+)\n")
    w.files["receipt.txt"] = claim:match("^claim (%d+ %d+ %d+ %d+)").." blocked\n"
    local c2 = club(w)
    c2.tick()
    local v = assert(view(w.files, JASON, 222))
    assert(v.state.session == "222" and v.state.claim == "idle" and v.state.pending == amount and v.state.guard == 0)
    assert(receipts(w.files["club.txt"]) == life.receipts and v.state.past[#v.state.past] == "111")
end)

case("unknown owner, wrong owner and missing modules never write", function()
    for _, w in ipairs({
        {files=copy(life.files), session=111, owner=nil, why="Club save owner unknown"},
        {files=copy(life.files), session=111, owner=false, why="Club save owner unknown"},
        {files=copy(life.files), session=111, owner=LUCIA, why="wrong owner"},
    }) do
        local snap = copy(w.files)
        local c = club(w)
        c.land({{BASS, "6.2"}})
        assert(w.files["club.txt"] == snap["club.txt"] and w.files["shop-anchor.txt"] == snap["shop-anchor.txt"])
        assert(c.has("# CLUB NEEDS REVIEW\n"..w.why), w.why)
    end
    local w = {files=copy(life.files), session=111, owner=JASON}
    w.files["ledger.lua"] = "return nil"
    local snap = w.files["club.txt"]
    local c = club(w)
    c.land({{BASS, "6.2"}})
    assert(w.files["club.txt"] == snap and c.has("Club ledger files missing"))
end)

case("interrupted writes: failed and torn writes stop for review, a lost ack continues", function()
    -- Failed write: nothing landed. Club stops; a restart replays the journal exactly once.
    local w = {files=copy(life.files), session=111, owner=JASON, mission=false}
    local snap = w.files["club.txt"]
    w.fault = function(n) if n == "club.txt" then return "fail" end end
    local c = club(w)
    -- Two landings in one frame: after the first failure nothing else is attempted.
    w.writes = 0
    local j = w.files["landings.txt"]
    if not j or not j:match("^111\n") then j = "111\n" end
    local n = 0
    for id in j:gmatch("\n(%d+) ") do n = math.max(n, tonumber(id)) end
    w.files["landings.txt"] = j..(n+1).." "..BASS.." 6.2 1\n"..(n+2).." "..CHUB.." 0.5 1\n"
    c.tick()
    assert(w.files["club.txt"] == snap and c.has("# CLUB NEEDS REVIEW") and w.writes == 1)
    c.tick()
    assert(w.files["club.txt"] == snap and w.writes == 1, "no writes after review")
    w.fault = nil
    local c2 = club(w)
    c2.tick()
    local v = assert(view(w.files))
    assert(v.state.total == 15+2 and receipts(w.files["club.txt"]) == life.receipts)
    -- Lost acknowledgement: the new revision landed, Club confirms it by reading back.
    w.fault = function(n) if n == "club.txt" then return "lost" end end
    local rev = v.revision
    c2.land({{BLUEGILL, "0.3"}})
    w.fault = nil
    v = assert(view(w.files))
    assert(v.revision == rev+1 and not c2.has("# CLUB NEEDS REVIEW"))
    -- Torn write: the file locks; Club and every later start show review and never write.
    w.fault = function(n) if n == "club.txt" then return "torn" end end
    c2.land({{BLUEGILL, "0.4"}})
    w.fault = nil
    local torn = w.files["club.txt"]
    assert(c2.has("# CLUB NEEDS REVIEW") and assert(view(w.files)).locked)
    local c3 = club(w)
    c3.land({{BASS, "1.2"}})
    assert(w.files["club.txt"] == torn and c3.has("truncated or malformed file"))
end)

case("stale requests: an outside commit stops the Club instead of overwriting it", function()
    local w = {files=copy(life.files), session=111, owner=JASON, mission=false}
    local c = club(w)
    c.tick()
    -- A second writer (not allowed by the contract) commits a pass under the Club.
    local v, st = view(w.files)
    local ctx = {owner=JASON, session="111", tick=5, minute=1, channel="app"}
    local q = assert(L.quote(v, cat, ctx, {kind="upgrade"}))
    assert(L.confirm(st, cat, v, q, ctx))
    local outside = w.files["club.txt"]
    c.land({{BASS, "6.2"}})
    assert(w.files["club.txt"] == outside and c.has("# CLUB NEEDS REVIEW\nstale snapshot"))
end)

case("club save rules: no credit without landings, shop fields untouchable", function()
    local files = copy(life.files)
    local v, st = view(files)
    local base = {}
    for _, line in ipairs(v.club) do base[#base+1] = line end
    local function try(edit)
        local ls = {}
        for i, line in ipairs(base) do ls[i] = line end
        edit(ls)
        local fresh = assert(view(files))
        local snap = files["club.txt"]
        local ok, why = L.save(st, cat, fresh, ls)
        assert(ok == nil and files["club.txt"] == snap)
        return why
    end
    local function header(fn) return function(ls) local f = {ls[1]:match("^v1 (.-) (%d+) (%d+) (%d+) (.*)$")}; ls[1] = fn(f) end end
    assert(try(header(function(f) return ("v1 %s %s %s %d %s"):format(f[1], f[2], f[3], f[4]+1, f[5]) end)) == "club save not allowed")
    assert(try(header(function(f) return ("v1 %s %s %d %d %s"):format(f[1], f[2], f[3]+1, f[4]+276, f[5]) end)) == "club save not allowed")
    assert(try(header(function(f) return ("v1 %s %s %d %s %s"):format(f[1], f[2], f[3]-1, f[4], f[5]) end)) == "club save not allowed")
    assert(try(function(ls) for i, l in ipairs(ls) do if l:match("^member") then ls[i] = l:gsub("^member %d+", "member 3") end end end) == "club save changes shop fields")
    assert(try(function(ls) for i, l in ipairs(ls) do if l:match("^capacity") then ls[i] = "capacity 12" end end end) == "club save changes shop fields")
    assert(try(function(ls) for i, l in ipairs(ls) do if l:match("^kept") then ls[i] = l:gsub("1$", "0") end end end) == "club save changes shop fields")
    assert(try(function(ls) ls[#ls+1] = "shop end 0" end) == "malformed club save")
    assert(try(function(ls) ls[3] = "claim 111 9 1 1 1"; ls[4] = "serial 9" end) == "club save not allowed")
    assert(try(function(ls) ls[4] = "serial 7" end) == "club save not allowed")
    -- Claim rules on an open claim and on a legacy flag.
    local pend = assert(view(files)).state.pending
    local function claimLines(c3, s4, dp)
        return function(ls)
            local f = {ls[1]:match("^v1 (.-) (%d+) (%d+) (%d+) (.*)$")}
            ls[1] = ("v1 %s %s %s %d %s"):format(f[1], f[2], f[3], f[4]+(dp or 0), f[5])
            ls[3], ls[4] = c3, s4
        end
    end
    assert(try(claimLines(("claim 111 2 %d 1 1"):format(pend), "serial 2")) == "club save not allowed")
    assert(try(claimLines(("claim 111 7 %d 1 1"):format(pend), "serial 1")) == "club save not allowed")
    local fresh0 = assert(view(files))
    local open = {}
    for i, line in ipairs(base) do open[i] = line end
    claimLines(("claim 111 1 %d 1 1"):format(pend), "serial 1")(open)
    assert(L.save(st, cat, fresh0, open))
    for i, line in ipairs(open) do base[i] = line end
    assert(try(claimLines("idle", "serial 1", -1)) == "club save not allowed")
    assert(try(claimLines("idle", "serial 1", -pend+1)) == "club save not allowed")
    assert(try(claimLines("idle", "serial 2", -pend)) == "club save not allowed")
    assert(try(claimLines("review claim 111 1 "..pend.." 1 2", "serial 1")) == "club save not allowed")
    assert(try(claimLines("review "..open[3], "serial 1", 1)) == "club save not allowed")
    local paid = {}
    for i, line in ipairs(base) do paid[i] = line end
    claimLines("idle", "serial 1", -pend)(paid)
    assert(L.save(st, cat, assert(view(files)), paid))
    for i, line in ipairs(paid) do base[i] = line end
    -- A landing with the largest reward is allowed exactly.
    local fresh = assert(view(files))
    local ls = {}
    for i, line in ipairs(base) do ls[i] = line end
    local f = {ls[1]:match("^v1 (.-) (%d+) (%d+) (%d+) (.*)$")}
    ls[1] = ("v1 %s %d %d %d %s"):format(f[1], f[2]+1, f[3]+1, f[4]+275, f[5])
    assert(L.save(st, cat, fresh, ls))
end)


-- PR #25 review regressions ----------------------------------------------------------------
local function linked()
    local w = {files={}, session=111, owner=JASON, mission=false, stow={}}
    local c = club(w)
    c.land(MIXED)
    c.press("Link Club ledger to this save")
    assert(assert(view(w.files)).state.total == 10)
    return w, c
end

case("R1 owner change stops every managed step; no backlog replay on return", function()
    for _, other in ipairs({LUCIA, false}) do
        local w, c = linked()
        local snap = w.files["club.txt"]
        w.owner = other or nil
        c.land({{BLUEGILL, "0.6"}})
        assert(w.files["club.txt"] == snap and c.has("# CLUB NEEDS REVIEW\nClub save owner changed"))
        -- Jason returns in the same session: Lucia's landing is not credited, now or after a restart.
        w.owner = JASON
        c.land({{CHUB, "0.7"}})
        local c2 = club(w)
        c2.land({{BASS, "1.2"}})
        assert(w.files["club.txt"] == snap and c2.has("Club save owner changed this session"))
        -- A new session continues normally from Jason's last revision.
        w.session = 222
        local c3 = club(w)
        c3.land({{BASS, "1.2"}})
        assert(assert(view(w.files, JASON, 222)).state.total == 11)
    end
    -- Menu claim callback after an owner change.
    local w, c = linked()
    local snap = w.files["club.txt"]
    local claimNow = c.menu["Claim $420 for current character"]
    w.owner = LUCIA
    claimNow()
    assert(w.files["club.txt"] == snap and c.has("Club save owner changed"))
end)

case("R1 link offer is bound to the owner it was shown to (phone and menu)", function()
    for _, via in ipairs({"phone", "menu"}) do
        local w = {files={}, session=111, owner=JASON, mission=false}
        local c = club(w)
        c.land(MIXED)
        local menu = c.menu["Link Club ledger to this save"]
        local ticket = c.phone():match("\n!([^|\n]+)|Link Club ledger")
        w.owner = LUCIA
        if via == "phone" then w.files["action.txt"] = ticket; c.tick() else menu() end
        assert(w.files["shop-anchor.txt"] == nil and not w.files["club.txt"]:find("\nshop ", 1, true), via)
    end
end)

case("R2 missing anchor over a managed file: no legacy fallback", function()
    local w = linked()
    w.files["shop-anchor.txt"] = nil
    local snap = w.files["club.txt"]
    local c = club(w)
    c.land({{BLUEGILL, "0.6"}})
    assert(w.files["club.txt"] == snap and c.has("Club ledger anchor missing"))
    -- Same with no evidence provider at all.
    w.owner = false
    c = club(w)
    c.land({{BLUEGILL, "0.6"}})
    assert(w.files["club.txt"] == snap)
    -- Import fails after the club write: block without anchor. Review now and on restart.
    local f = {files={}, session=111, owner=JASON, mission=false}
    local cf = club(f)
    cf.land(MIXED)
    f.fault = function(n) if n == "shop-anchor.txt" then return "fail" end end
    cf.press("Link Club ledger to this save")
    f.fault = nil
    local blockOnly = f.files["club.txt"]
    assert(blockOnly:find("\nshop rev ", 1, true) and f.files["shop-anchor.txt"] == nil and cf.has("# CLUB NEEDS REVIEW"))
    cf.land({{CHUB, "0.5"}})
    local cr = club(f)
    cr.land({{CHUB, "0.5"}})
    assert(f.files["club.txt"] == blockOnly and cr.has("Club ledger anchor missing"))
end)

case("R2 a legacy Club rechecks before every write", function()
    local w = {files={}, session=111, owner=false}
    local c = club(w)
    c.land(MIXED)
    -- Another writer links the file under the running legacy Club.
    local x = copy(w.files)
    local cx = club({files=x, session=111, owner=JASON, mission=false})
    cx.press("Link Club ledger to this save")
    w.files["club.txt"], w.files["shop-anchor.txt"] = x["club.txt"], x["shop-anchor.txt"]
    c.land({{BLUEGILL, "0.6"}})
    assert(w.files["club.txt"] == x["club.txt"] and c.has("legacy save stopped"))
    -- Delayed anchor: block present, anchor not yet written.
    local y = {files={}, session=111, owner=false}
    local cy = club(y)
    cy.land(MIXED)
    y.files["club.txt"] = x["club.txt"]
    cy.land({{BLUEGILL, "0.6"}})
    assert(y.files["club.txt"] == x["club.txt"])
end)

case("R3 journal position and session cannot be rewound or forged", function()
    local w = linked()
    local v, st = view(w.files)
    local function forged(fn)
        local ls = {}
        for i, line in ipairs(v.club) do ls[i] = line end
        ls[1] = fn(ls[1])
        local snap = w.files["club.txt"]
        local ok, why = L.save(st, cat, assert(view(w.files)), ls)
        assert(ok == nil and why == "club save not allowed" and w.files["club.txt"] == snap, ls[1])
    end
    forged(function(h) return (h:gsub("^v1 111 10 ", "v1 111 0 ")) end)
    forged(function(h) return (h:gsub("^v1 111 10 ", "v1 999 0 ")) end)
    forged(function(h) return (h:gsub("^v1 111 10 ", "v1 222 0 ")) end)
    -- One landing needs one journal step.
    forged(function(h) local a, b, rest = h:match("^v1 111 10 (%d+) (%d+) (.*)$"); return ("v1 111 10 %d %d %s"):format(a+1, b, rest) end)
    -- The reported replay: restart still gives 10 landings and $420.
    local c = club(w)
    c.tick()
    local after = assert(view(w.files))
    assert(after.state.total == 10 and after.state.pending == 420)
    -- A real new session resets the position: the new journal counts from 1.
    w.session = 222
    local c2 = club(w)
    c2.land({{BLUEGILL, "0.6"}})
    local n = assert(view(w.files, JASON, 222))
    assert(n.state.total == 11 and n.club[1]:match("^v1 222 1 11 "))
end)

case("R3 new session with an open claim: position resets only for the real session", function()
    local w, c = linked()
    c.menu["Claim $420 for current character"]()
    w.session = 222
    local c2 = club(w)
    c2.land({{BLUEGILL, "0.6"}})
    local v, st = view(w.files, JASON, 222)
    assert(v.readonly and v.state.session == "111" and v.club[1]:match("^v1 222 1 11 "))
    local ls = {}
    for i, line in ipairs(v.club) do ls[i] = line end
    ls[1] = ls[1]:gsub("^v1 222 1 ", "v1 333 0 ")
    assert(select(2, L.save(st, cat, v, ls)) == "club save not allowed")
end)

case("R4 mission or unknown mission landings are never credited, now or later", function()
    for _, m in ipairs({true, "unknown"}) do
        local w, c = linked()
        w.mission = m == true or nil
        local before = assert(view(w.files)).state
        c.land({{BASS, "6.2"}, {BLUEGILL, "0.6"}, {CHUB, "0.7"}})
        local v = assert(view(w.files))
        assert(v.state.total == before.total and v.state.pending == before.pending and v.club[1]:match("^v1 111 13 "))
        w.mission = false
        c.tick(); c.tick()
        local c2 = club(w)
        c2.tick()
        v = assert(view(w.files))
        assert(v.state.total == before.total and v.state.pending == before.pending)
        -- Spending (claim) needs non-mission evidence too.
        w.mission = true
        local again = club(w)
        again.tick()
        again.menu["Claim $420 for current character"]()
        assert(assert(view(w.files)).state.claim == "idle")
    end
    -- Backlog after a restart: only landings verified as non-mission count.
    local w = linked()
    w.mission = function(landing) if landing == 12 then return false end end
    w.files["landings.txt"] = w.files["landings.txt"].."11 "..BASS.." 6.2 1\n12 "..BLUEGILL.." 0.6 1\n"
    local c = club(w)
    c.tick()
    local v = assert(view(w.files))
    assert(v.state.total == 11 and v.club[1]:match("^v1 111 12 11 "))
    -- Without an evidence provider the legacy Club still credits every landing.
    local l = {files={}, session=111, owner=false}
    club(l).land(MIXED)
    assert(l.files["club.txt"]:match("^v1 111 10 10 420 "))
end)

case("wrong or unknown owner at startup holds this session across reload", function()
    for _, other in ipairs({LUCIA, false}) do
        local w = linked()
        local before = w.files["club.txt"]
        w.owner = other
        club(w).land({{CHUB,"0.6"}})
        w.owner = JASON
        club(w).tick()
        assert(w.files["club.txt"] == before)
    end
end)

case("backlog needs individual landing ownership even when current owner matches", function()
    local w = linked()
    w.landingOwners = {[11]=LUCIA, [13]=JASON}
    club(w).land({{BLUEGILL,"0.6"}, {CHUB,"0.7"}, {BASS,"1.2"}})
    w.landingOwners = nil
    club(w).tick()
    local v = assert(view(w.files))
    assert(v.state.total == 11 and v.club[1]:match("^v1 111 13 11 "))
end)

case("out-of-range landing counts refuse without changing the ledger", function()
    local w = linked()
    local v, st = view(w.files)
    local ls = copy(v.club)
    ls[1] = ls[1]:gsub("^v1 111 10 10 ", "v1 111 11 "..string.rep("9", 40).." ")
    local saved, why = L.save(st, cat, v, ls)
    assert(not saved and why == "malformed club save" and w.files["club.txt"] == v.text)
end)

print("Club ledger OK  "..passed.." cases")
