-- E02b tests. Run from the repository root: lua5.4 capabilities/shop/ledger/test.lua
local L = dofile("capabilities/shop/ledger/ledger.lua")
local shop = L.shop

local function read(path)
    local f = assert(io.open(path)); local t = f:read("a"); f:close(); return t
end
local speciesText, guideText = read("Club/species.txt"), read("Club/guide.txt")
local cat = assert(shop.parse_catalogue(speciesText, guideText))
local BLUEGILL, CHUB, BASS = "7EFE132328B8A025", "F2ECFE4F3DADC788", "763AEC56FEF02612"
local MINUTE = 3000000
local JASON = {owner="acct1.slotA.l1.jason", session="111", verified=true}
local LUCIA = {owner="acct1.slotA.l1.lucia", session="111", verified=true}

local passed = 0
local function case(name, fn) fn(); passed = passed+1; io.write("ok  ", name, "\n") end
local function refuses(want, ok, why)
    assert(ok == nil, "expected refusal '"..want.."'")
    assert(why == want, "expected '"..want.."' got '"..tostring(why).."'")
end
local function copyFiles(t) local n = {}; for k, v in pairs(t) do n[k] = v end; return n end
local function same(a, b)
    for k, v in pairs(a) do if b[k] ~= v then return false end end
    for k in pairs(b) do if a[k] == nil then return false end end
    return true
end

-- In-memory storage. fault(name, text, n) may return:
--   "fail"  nothing written, error returned      "throw" nothing written, raises
--   "torn"  half the text written, raises        "lost"  whole text written, raises
local function memory(files, fault)
    local n = 0
    return {
        read=function(name) return files[name] end,
        replace=function(name, text)
            n = n+1
            local f = fault and fault(name, text, n)
            if f == "fail" then return nil, "io" end
            if f == "throw" then error("io") end
            if f == "torn" then files[name] = text:sub(1, #text//2); error("torn") end
            files[name] = text
            if f == "lost" then error("lost acknowledgement") end
            return true
        end,
    }
end

-- Runs the unchanged Club/main.lua. Returns its files after the landings.
local function playClub(landings, files, session)
    files = files or {}
    files["species.txt"], files["guide.txt"] = speciesText, guideText
    local frame, now = nil, 0
    vh = {session=function() return session or 111 end, read_file=function(n) return files[n] end,
        write_file=function(n, v) files[n] = v end, on_frame=function(fn) frame = fn end,
        log=function() end, ticks=function() return now end, notify=function() end,
        page=function() return {action=function() end, clear=function() end, info=function() end} end}
    dofile("Club/main.lua")
    local text = (session or 111).."\n"
    for i, l in ipairs(landings) do
        text = text..i.." "..l[1].." "..l[2].." 1\n"
        files["landings.txt"] = text
        now = now+300
        frame()
    end
    vh = nil
    return files
end
local MIXED = {{BLUEGILL,"0.6"},{CHUB,"0.7"},{BASS,"1.2"},{BLUEGILL,"0.4"},{CHUB,"0.9"},
    {BASS,"6.2"},{BLUEGILL,"0.5"},{CHUB,"0.5"},{BASS,"0.8"},{BLUEGILL,"0.3"}}

local function app(extra)
    local c = {owner=JASON.owner, session="111", tick=100000, minute=MINUTE, channel="app"}
    for k, v in pairs(extra or {}) do c[k] = v end
    return c
end
local function counter(extra)
    local c = app(extra); c.channel = "shop"
    c.proximity = {supplier=shop.supplier.id, session=c.session, tick=c.tick-100, metres=2, verified=true}
    return c
end
local function catchOf(landing, key, oz, session)
    return {session=session or "111", landing=landing, key=key, oz=oz}
end
local function stowOf(c) return {verified=true, session=c.session, landing=c.landing, key=c.key, oz=c.oz} end
local function keepCtx(landing, session)
    session = session or "111"
    return {owner=JASON.owner, session=session, minute=MINUTE, area={session=session, landing=landing, permitted=true}}
end
local function wallet(text)
    -- What wallet.inc reads: pending from line 1, line 3 must be the claim, serial on line 4.
    local ls = {}
    for line in text:gmatch("([^\n]*)\n") do ls[#ls+1] = line end
    return tonumber(ls[1]:match("^v1 %S+ %d+ %d+ (%d+)")), ls[2], ls[3], ls[4]
end
local function clubLines(text)
    local out = {}
    for line in text:gmatch("([^\n]*)\n") do
        if line:sub(1, 5) ~= "shop " then out[#out+1] = line end
    end
    return out
end

-- The dock loop on real Club output ---------------------------------------------------------
local loop = {}

case("real Club output: import, pass, verified keep, sale, upgrade, reload", function()
    local files = playClub(MIXED)
    local original = files["club.txt"]
    local p0, catch0, claim0, serial0 = wallet(original)
    assert(p0 == 420 and claim0 == "idle" and serial0 == "serial 0")
    local st = memory(files)
    refuses("needs import", L.load(st, cat, JASON))
    local v = assert(L.import(st, cat, JASON))
    assert(v.revision == 1 and v.state.pending == 420 and v.state.total == 10)
    refuses("already imported", L.import(st, cat, JASON))
    -- Every main.lua line survives the import unchanged.
    local before = clubLines(files["club.txt"])
    local orig = {}
    for line in original:gmatch("([^\n]*)\n") do orig[#orig+1] = line end
    assert(#before == #orig)
    for i, line in ipairs(orig) do assert(before[i] == line, line) end

    local q = assert(L.quote(v, cat, app(), {kind="pass", tier=1}))
    v = assert(L.confirm(st, cat, v, q, app({tick=100100})))
    assert(v.state.level == 1 and v.state.pending == 345 and v.revision == 2)
    local c1, c2 = catchOf(11, BLUEGILL, 9), catchOf(12, BLUEGILL, 9)
    refuses("stow unverified", L.keep(st, cat, v, c1, keepCtx(11), nil))
    refuses("stow unverified", L.keep(st, cat, v, c1, keepCtx(11), {verified=true, session="111", landing=11, key=BLUEGILL, oz=10}))
    v = assert(L.keep(st, cat, v, c1, keepCtx(11), stowOf(c1)))
    v = assert(L.keep(st, cat, v, c2, keepCtx(12), stowOf(c2)))
    assert(#v.state.cooler == 2 and v.state.guard == 12)
    local sq = assert(L.quote(v, cat, counter({tick=100200}), {kind="sell", ids={"111:11"}}))
    local sold, receipt = assert(L.confirm(st, cat, v, sq, counter({tick=100300})))
    assert(receipt.credit == 10 and sold.state.pending == 355 and #sold.state.cooler == 1)
    assert(sold.state.cooler[1].id == "111:12")
    local uq = assert(L.quote(sold, cat, counter({tick=100400}), {kind="upgrade"}))
    v = assert(L.confirm(st, cat, sold, uq, counter({tick=100500})))
    assert(v.state.capacity == 9 and v.state.pending == 255)
    -- Reload gives the same complete revision.
    local r = assert(L.load(st, cat, JASON))
    assert(r.revision == v.revision and shop.encode(r.state) == shop.encode(v.state))
    -- Wallet lines: pending follows the shop, catch and claim lines and the wallet serial stay.
    local p, catchLine, claim, serial = wallet(files["club.txt"])
    assert(p == 255 and catchLine == catch0 and claim == "idle" and serial == serial0)
    assert(r.state.serial == 3, "shop serial is separate from the wallet serial")
    -- Replay after reload: no write, original receipt.
    local text = files["club.txt"]
    local x, why, prior = L.confirm(st, cat, r, sq, counter({tick=100600}))
    assert(x == nil and why == "already applied" and prior.id == receipt.id and files["club.txt"] == text)
    loop.files = files
end)

case("main.lua still reads the ledger file", function()
    local files = copyFiles(loop.files)
    playClub({}, files)
    assert(files["phone.txt"]:find("# STORED   /   1 OF 9", 1, true))
    assert(files["phone.txt"]:find("$255 pending", 1, true))
    assert(files["phone.txt"]:find("Shore owned", 1, true) == nil)   -- clock absent in the harness
end)

case("main.lua without a verified owner never writes a managed ledger (E02e)", function()
    local files = copyFiles(loop.files)
    local club, anchor = files["club.txt"], files["shop-anchor.txt"]
    playClub({{CHUB, "0.5"}}, files, 222)   -- no club_evidence: owner unknown
    assert(files["club.txt"] == club and files["shop-anchor.txt"] == anchor)
    assert(files["phone.txt"]:find("# CLUB NEEDS REVIEW\nClub save owner unknown", 1, true))
end)

case("an older legacy writer drops the shop block; the ledger locks and never regenerates it", function()
    local files = copyFiles(loop.files)
    -- What a 0.3.1 main.lua writes after a landing: every line except the shop block.
    files["club.txt"] = table.concat(clubLines(files["club.txt"]), "\n").."\n"
    assert(files["club.txt"]:find("\ncapacity 9\n", 1, true) and files["club.txt"]:find("\nkept "..BLUEGILL.." 9 1\n", 1, true))
    local st = memory(files)
    local v = L.load(st, cat, JASON)
    assert(v.locked == "shop metadata discarded")
    refuses("already imported", L.import(st, cat, JASON))
    refuses("shop metadata discarded", L.quote(v, cat, app(), {kind="upgrade"}))
end)

case("unknown owner, wrong character, unverified catch and pending claim are refused", function()
    local files = copyFiles(loop.files)
    local st = memory(files)
    local snap = copyFiles(files)
    refuses("unknown owner", L.load(st, cat, nil))
    refuses("unknown owner", L.load(st, cat, {owner=JASON.owner, session="111"}))
    refuses("unknown owner", L.load(st, cat, {owner="a b", session="111", verified=true}))
    refuses("wrong owner", L.load(st, cat, LUCIA))
    refuses("unknown owner", L.import(st, cat, {owner=JASON.owner, session="111", verified=false}))
    assert(same(files, snap), "refusals write nothing")
    local v = assert(L.load(st, cat, JASON))
    local c = catchOf(13, BLUEGILL, 9)
    refuses("stow unverified", L.keep(st, cat, v, c, keepCtx(13), {verified="yes", session="111", landing=13, key=BLUEGILL, oz=9}))
    refuses("stow unverified", L.keep(st, cat, v, c, keepCtx(13), {verified=true, session="111", landing=14, key=BLUEGILL, oz=9}))
    local lucia = app(); lucia.owner = LUCIA.owner
    refuses("unknown context", L.quote(v, cat, lucia, {kind="upgrade"}))
    assert(same(files, snap))
    -- A pending wallet claim imported from main.lua blocks every shop action.
    local claimFiles = playClub(MIXED)
    claimFiles["club.txt"] = claimFiles["club.txt"]:gsub("\nidle\nserial 0\n", "\nclaim 111 1 420 120 77\nserial 1\n")
    local cst = memory(claimFiles)
    local cv = assert(L.import(cst, cat, JASON))
    assert(cv.state.claim == "claim 111 1 420 120 77")
    refuses("wallet claim pending", L.quote(cv, cat, app(), {kind="pass", tier=1}))
    local p, _, claim, serial = wallet(claimFiles["club.txt"])
    assert(p == 420 and claim == "claim 111 1 420 120 77" and serial == "serial 1")
end)

case("legacy simulated keeps and unrelated records are preserved, never sold", function()
    local files = {["club.txt"]=read("tests/ledger/legacy.txt")}
    local st = memory(files)
    local v = assert(L.import(st, cat, {owner="acct1.slotA.l1.jason", session="888", verified=true}))
    assert(#v.state.cooler == 2 and not v.state.cooler[1].legal and not v.state.cooler[2].legal)
    local id = v.state.cooler[1].id
    assert(id:match("^legacy:"))
    local c = app({session="888"})
    local q = shop.quote(v.state, cat, {owner=c.owner, session="888", tick=1, minute=0, channel="shop",
        proximity={supplier=shop.supplier.id, session="888", tick=1, metres=1, verified=true}}, {kind="sell", ids={id}})
    assert(q == nil)
    -- An upgrade rewrites only the shop-owned fields; the kept flags stay 1 and 0.
    local uq = assert(L.quote(v, cat, c, {kind="upgrade"}))
    local n = assert(L.confirm(st, cat, v, uq, c))
    local text = files["club.txt"]
    assert(text:find("\nkept 8B19306E7F81E808 66 1\nkept 8B19306E7F81E808 66 0\n", 1, true))
    assert(text:find("\ncapacity 12\n", 1, true) and n.state.pending == 145)
    for _, line in ipairs({"cup 4 1 66 106 106", "order 8B19306E7F81E808 16", "fish 8B19306E7F81E808 16 66 106",
            "recent Atlantic Spadefish  4 lb 2 oz", "Atlantic Spadefish 4 lb 2 oz", "serial 7"}) do
        assert(text:find("\n"..line.."\n", 1, true), line)
    end
    assert(text:find("\nmember 2 1234567 1234500 1 C70D3751ADB2F360\n", 1, true))
    -- Reload keeps legacy entries unsellable.
    local r = assert(L.load(st, cat, {owner="acct1.slotA.l1.jason", session="888", verified=true}))
    assert(not r.state.cooler[1].legal)
end)

case("older supported snapshots import once", function()
    -- Early v1: two lines, no claim or serial. main.lua upgrades it the same way.
    local files = {["club.txt"]="v1 111 3 3 75 2 0 - 22\nBluegill 1 lb 6 oz\n"}
    local st = memory(files)
    local v = assert(L.import(st, cat, JASON))
    assert(v.state.pending == 75 and v.state.capacity == 6 and v.state.level == 0)
    local p, _, claim, serial = wallet(files["club.txt"])
    assert(p == 75 and claim == "idle" and serial == "serial 0")
    assert(files["club.txt"]:find("\nmember 0 0 0 0 -\ncapacity 6\n", 1, true))
    refuses("already imported", L.import(st, cat, JASON))
    -- Claim-era file without membership lines.
    local f2 = {["club.txt"]="v1 111 3 3 75 2 0 - 22\nBluegill 1 lb 6 oz\nidle\nserial 2\ncup 1 3 22 0 0\nrecent Bluegill  1 lb 6 oz\n"}
    local v2 = assert(L.import(memory(f2), cat, JASON))
    assert(v2.state.pending == 75 and f2["club.txt"]:find("\ncup 1 3 22 0 0\nmember 0 0 0 0 -\ncapacity 6\n", 1, true))
    -- Malformed legacy input is refused and nothing is written.
    for _, bad in ipairs({"v1 111 3 3 75 2 0 - 22\n", "v2 x\n", "v1 111 3 3 75 2 0 - 22\nx\nidle\nserial 0\nkept badrow\n"}) do
        local f = {["club.txt"]=bad}
        assert(L.import(memory(f), cat, JASON) == nil and f["club.txt"] == bad and f[L.ANCHOR] == nil)
    end
end)

-- Storage failures ---------------------------------------------------------------------------
local function fresh()
    local files = playClub(MIXED)
    local st = memory(files)
    return files, assert(L.import(st, cat, JASON))
end

case("truncation anywhere locks for review", function()
    local files, v = fresh()
    local st = memory(files)
    v = assert(L.confirm(st, cat, v, assert(L.quote(v, cat, app(), {kind="pass", tier=1})), app()))
    local text = files["club.txt"]
    for k = 1, #text-1 do
        files["club.txt"] = text:sub(1, k)
        local r = L.load(st, cat, JASON)
        assert(r and r.locked, "prefix "..k.." loaded")
    end
    files["club.txt"] = text
    assert(not assert(L.load(st, cat, JASON)).locked)
    files[L.ANCHOR] = files[L.ANCHOR]:sub(1, 10)
    assert(L.load(st, cat, JASON).locked == "anchor unreadable")
end)

case("competing stale snapshots and restored backups", function()
    local files, v = fresh()
    local st = memory(files)
    local a = assert(L.load(st, cat, JASON))
    local b = assert(L.load(st, cat, JASON))
    local backup = files["club.txt"]
    local qa = assert(L.quote(a, cat, app(), {kind="pass", tier=1}))
    local qb = assert(L.quote(b, cat, app(), {kind="upgrade"}))
    assert(L.confirm(st, cat, a, qa, app()))
    refuses("stale snapshot", L.confirm(st, cat, b, qb, app()))
    -- The superseded view cannot be reused either.
    refuses("superseded", L.quote(a, cat, app(), {kind="upgrade"}))
    local after = files["club.txt"]
    -- Restoring the older club.txt alone (without the save) locks.
    files["club.txt"] = backup
    assert(L.load(st, cat, JASON).locked == "older snapshot than anchor")
    -- A different file at the same revision locks.
    files["club.txt"] = after
    local cur = assert(L.load(st, cat, JASON))
    local fork = L.render(cur.club, (function()
        local s = shop.decode(shop.encode(cur.state), cat); s.capacity = 9; s.pending = s.pending-100; return s end)(),
        cur.revision, cur.state, ("0"):rep(16))
    files["club.txt"] = fork
    assert(L.load(st, cat, JASON).locked == "competing snapshot")
end)

case("session changes close the old session through the shop rules", function()
    local files, v = fresh()
    local st = memory(files)
    v = assert(L.confirm(st, cat, v, assert(L.quote(v, cat, app(), {kind="pass", tier=1})), app()))
    local c = catchOf(11, BLUEGILL, 9)
    v = assert(L.keep(st, cat, v, c, keepCtx(11), stowOf(c)))
    local s2 = {owner=JASON.owner, session="222", verified=true}
    local n = assert(L.load(st, cat, s2))
    assert(n.state.session == "222" and n.state.guard == 0 and n.state.past[1] == "111" and n.revision == v.revision+1)
    local c2 = catchOf(1, BLUEGILL, 9, "222")
    n = assert(L.keep(st, cat, n, c2, keepCtx(1, "222"), stowOf(c2)))
    assert(#n.state.cooler == 2)
    -- Going back to a closed session locks instead of reopening its landings.
    assert(L.load(st, cat, JASON).locked == "session already closed")
end)

case("interrupted writes reload as one complete revision or lock", function()
    for _, mode in ipairs({"fail", "throw", "torn", "lost"}) do
        for _, target in ipairs({L.CLUB, L.ANCHOR}) do
            local files, v = fresh()
            local oldText, oldAnchor = files["club.txt"], files[L.ANCHOR]
            local armed = true
            local st = memory(files, function(name)
                if armed and name == target then armed = false; return mode end
            end)
            local q = assert(L.quote(v, cat, app(), {kind="pass", tier=1}))
            local n, why = L.confirm(st, cat, v, q, app())
            if target == L.CLUB then
                assert(n == nil and why == "ambiguous write" and v.locked == "ambiguous write")
            elseif mode == "torn" then
                -- The club write landed but the anchor is torn: no receipt, a clear uncertainty.
                assert(n == nil and why == "uncertain: anchor unreadable", why)
            else
                assert(n, "an anchor failure after the club write still commits")
            end
            local r = L.load(memory(files), cat, JASON)
            local written = files["club.txt"] ~= oldText
            if mode == "torn" and target == L.CLUB then
                assert(r.locked == "truncated or malformed file")
            elseif mode == "torn" then
                assert(r.locked == "anchor unreadable")
            elseif written then
                assert(not r.locked and r.revision == 2 and r.state.level == 1 and r.state.pending == 345, mode)
            else
                assert(not r.locked and r.revision == 1 and r.state.level == 0 and r.state.pending == 420, mode)
            end
            if target == L.ANCHOR and (mode == "fail" or mode == "throw") then
                -- Anchor lags one revision; the next commit repairs it.
                assert(files[L.ANCHOR] == oldAnchor and r.revision == 2)
                local u = assert(L.confirm(memory(files), cat, r, assert(L.quote(r, cat, app(), {kind="upgrade"})), app()))
                assert(u.revision == 3 and files[L.ANCHOR]:find(" 3 ", 1, true))
            end
        end
    end
end)

case("random operations with injected faults never duplicate credit or lose a fish", function()
    local rng = 4242
    local function rand(n) rng = (rng*1103515245+12345) % 2147483648; return (rng >> 16) % n + 1 end
    local files, v = fresh()
    local modes = {"fail", "throw", "torn", "lost"}
    local fault
    local st = memory(files, function(name)
        if fault and fault[2] == name then local f = fault[1]; fault = nil; return f end
    end)
    local good = {club=files["club.txt"], anchor=files[L.ANCHOR]}
    local prev, rev = v.state, v.revision
    local start, credit, debit, landing, locks, commits = v.state.pending, 0, 0, 10, 0, 0
    local sold, quotes = {}, {}
    local function lastId(s) local r = s.receipts[#s.receipts]; return r and r.id end
    for step = 1, 2000 do
        local tick = 200000+step*10
        v = L.load(st, cat, JASON)
        if v.locked then
            -- Manual review: restore the last complete revision of both files.
            assert(v.locked == "truncated or malformed file" or v.locked == "anchor unreadable", v.locked)
            locks = locks+1
            files["club.txt"], files[L.ANCHOR] = good.club, good.anchor
            v = assert(L.load(st, cat, JASON))
            assert(not v.locked and v.revision == rev)
        end
        if rand(8) == 1 then fault = {modes[rand(4)], rand(2) == 1 and L.CLUB or L.ANCHOR} end
        local op = rand(6)
        if op == 1 then
            landing = landing+1
            local c = catchOf(landing, ({BLUEGILL, CHUB, BASS})[rand(3)], rand(40))
            L.keep(st, cat, v, c, keepCtx(landing), stowOf(c))
        elseif op == 2 and #v.state.cooler > 0 then
            local q = L.quote(v, cat, counter({tick=tick}), {kind="sell", ids={v.state.cooler[rand(#v.state.cooler)].id}})
            if q then quotes[#quotes+1] = q end
        elseif op == 3 then
            local q = L.quote(v, cat, app({tick=tick, minute=MINUTE+step}),
                rand(2) == 1 and {kind="upgrade"} or {kind="pass", tier=rand(2)})
            if q then quotes[#quotes+1] = q end
        elseif #quotes > 0 then
            local q = rand(3) == 1 and quotes[rand(#quotes)] or quotes[#quotes]
            L.confirm(st, cat, v, q, q.channel == "app" and app({tick=tick, minute=MINUTE+step}) or counter({tick=tick}))
        end
        fault = nil
        -- Observe storage only. Each revision must be exactly one step after the last good one.
        local cur = L.load(memory(files), cat, JASON)
        if not cur.locked and cur.revision ~= rev then
            assert(cur.revision == rev+1, "one revision per commit")
            commits = commits+1
            if lastId(cur.state) ~= lastId(prev) then
                local r = cur.state.receipts[#cur.state.receipts]
                credit, debit = credit+r.credit, debit+r.debit
                for _, id in ipairs(r.items) do assert(not sold[id], "sold twice"); sold[id] = true end
            end
            prev, rev = cur.state, cur.revision
            good = {club=files["club.txt"], anchor=files[L.ANCHOR]}
        end
        if not cur.locked then
            assert(cur.state.pending == start+credit-debit, "credit conserved")
            for _, e in ipairs(cur.state.cooler) do assert(not sold[e.id], "sold fish back in cooler") end
        end
    end
    assert(credit > 0 and debit > 0 and locks > 0 and commits > 100, "commits "..commits.." locks "..locks.." credit "..credit.." debit "..debit)
end)

case("a lagging anchor is repaired before the next commit, never left two behind", function()
    local files, v = fresh()
    local failAnchor = 1
    local st = memory(files, function(name)
        if name == L.ANCHOR and failAnchor > 0 then failAnchor = failAnchor-1; return "fail" end
    end)
    v = assert(L.confirm(st, cat, v, assert(L.quote(v, cat, app(), {kind="pass", tier=1})), app()))
    assert(v.revision == 2 and v.anchorLag and files[L.ANCHOR]:find(" 1 ", 1, true))
    -- The repair itself fails: the commit refuses and club.txt stays at revision 2.
    failAnchor = 1
    local text = files["club.txt"]
    refuses("anchor write failed", L.confirm(st, cat, v, assert(L.quote(v, cat, app(), {kind="upgrade"})), app()))
    assert(files["club.txt"] == text)
    -- Next attempt repairs and commits.
    local r = assert(L.load(st, cat, JASON))
    r = assert(L.confirm(st, cat, r, assert(L.quote(r, cat, app(), {kind="upgrade"})), app()))
    assert(r.revision == 3 and not r.anchorLag and files[L.ANCHOR]:find(" 3 ", 1, true))
end)

case("edits, gaps, missing anchors and disagreeing fields lock", function()
    local files, v = fresh()
    local st = memory(files)
    local text = files["club.txt"]
    -- Re-seal a text with a valid digest after editing it, as a careless tool might.
    local function reseal(t)
        local body = t:gsub("shop end %x+\n$", "")
        return body.."shop end "..L.digest(body).."\n"
    end
    files["club.txt"] = text:gsub("\ncapacity 6\n", "\ncapacity 9\n", 1)
    assert(L.load(st, cat, JASON).locked == "truncated or malformed file")
    local anchor0 = files[L.ANCHOR]
    files["club.txt"] = reseal(text:gsub("\ncapacity 6\n", "\ncapacity 9\n", 1))
    assert(L.load(st, cat, JASON).locked == "competing snapshot")
    -- Both files edited consistently: the club fields no longer match the shop block.
    local function both(t)
        files["club.txt"] = reseal(t)
        files[L.ANCHOR] = ("anchor v1 %s 1 %s\n"):format(JASON.owner, L.digest(files["club.txt"]))
    end
    both(text:gsub("\ncapacity 6\n", "\ncapacity 9\n", 1))
    assert(L.load(st, cat, JASON).locked == "club and shop disagree")
    both(text:gsub("^v1 (%d+) (%d+) (%d+) 420 ", "v1 %1 %2 %3 9420 "))
    assert(L.load(st, cat, JASON).locked == "club and shop disagree")
    files[L.ANCHOR] = anchor0
    files["club.txt"] = reseal(text:gsub("\nshop rev 1 ", "\nshop rev 3 "))
    assert(L.load(st, cat, JASON).locked == "revision gap")
    files["club.txt"] = text
    local anchor = files[L.ANCHOR]
    files[L.ANCHOR] = nil
    assert(L.load(st, cat, JASON).locked == "anchor missing")
    files[L.ANCHOR] = anchor:gsub(JASON.owner, "other.owner")
    refuses("wrong owner", L.load(st, cat, JASON))
    files[L.ANCHOR] = anchor
    files["club.txt"] = nil
    assert(L.load(st, cat, JASON).locked == "club file missing")
end)

-- Review regressions (PR #21) ---------------------------------------------------------

case("R1 pending or review claims block every mutation, including keeps", function()
    for _, claim in ipairs({"claim 111 1 420 120 77", "review claim 111 1 420 120 77"}) do
        local files = playClub(MIXED)
        files["club.txt"] = files["club.txt"]:gsub("\nidle\nserial 0\n", "\n"..claim.."\nserial 1\n")
            :gsub("\nmember 0 0 ", "\nmember 1 4000000 ")
        local st = memory(files)
        local v = assert(L.import(st, cat, JASON))
        assert(v.state.level == 1 and v.state.claim == claim)
        local text, anchor = files["club.txt"], files[L.ANCHOR]
        local c = catchOf(11, BLUEGILL, 9)
        refuses("wallet claim pending", L.keep(st, cat, v, c, keepCtx(11), stowOf(c)))
        refuses("wallet claim pending", L.commit(st, cat, v, {kind="rollover", session="222"}))
        assert(files["club.txt"] == text and files[L.ANCHOR] == anchor)
        -- A new session does not roll over while the claim is open; the view is read-only.
        local r = assert(L.load(st, cat, {owner=JASON.owner, session="222", verified=true}))
        assert(r.readonly == "wallet claim pending" and r.state.session == "111")
        refuses("wallet claim pending", L.keep(st, cat, r, catchOf(1, BLUEGILL, 9, "222"), keepCtx(1, "222"),
            stowOf(catchOf(1, BLUEGILL, 9, "222"))))
        refuses("wallet claim pending", L.quote(r, cat, app({session="222"}), {kind="upgrade"}))
        assert(files["club.txt"] == text and files[L.ANCHOR] == anchor)
    end
end)

case("R2 both files are rechecked and each revision is bound to its predecessor", function()
    local files, v = fresh()
    local st = memory(files)
    v = assert(L.confirm(st, cat, v, assert(L.quote(v, cat, app(), {kind="pass", tier=1})), app()))
    local text = files["club.txt"]
    -- Anchor deleted after loading: the keep refuses and nothing is regenerated.
    files[L.ANCHOR] = nil
    local c = catchOf(11, BLUEGILL, 9)
    refuses("stale snapshot", L.keep(st, cat, v, c, keepCtx(11), stowOf(c)))
    assert(files[L.ANCHOR] == nil and files["club.txt"] == text)
    assert(L.load(st, cat, JASON).locked == "anchor missing")
    -- Same before an anchor repair: a lagging view whose anchor changed underneath refuses.
    local f2, v2 = fresh()
    local fails = 1
    local s2 = memory(f2, function(name) if name == L.ANCHOR and fails > 0 then fails = 0; return "fail" end end)
    v2 = assert(L.confirm(s2, cat, v2, assert(L.quote(v2, cat, app(), {kind="pass", tier=1})), app()))
    assert(v2.anchorLag)
    local saved = f2[L.ANCHOR]
    f2[L.ANCHOR] = nil
    refuses("stale snapshot", L.keep(s2, cat, v2, c, keepCtx(11), stowOf(c)))
    assert(f2[L.ANCHOR] == nil)
    f2[L.ANCHOR] = saved
    -- Branch A at revision 3 with the anchor of an unrelated revision 2 from branch B.
    local base = fresh()
    local a, b = copyFiles(base), copyFiles(base)
    local sa, sb = memory(a), memory(b)
    local va = assert(L.load(sa, cat, JASON))
    va = assert(L.confirm(sa, cat, va, assert(L.quote(va, cat, app(), {kind="pass", tier=1})), app()))
    va = assert(L.confirm(sa, cat, va, assert(L.quote(va, cat, app(), {kind="upgrade"})), app()))
    local vb = assert(L.load(sb, cat, JASON))
    vb = assert(L.confirm(sb, cat, vb, assert(L.quote(vb, cat, app(), {kind="upgrade"})), app()))
    assert(va.revision == 3 and vb.revision == 2)
    local mixed = {["club.txt"]=a["club.txt"], [L.ANCHOR]=b[L.ANCHOR]}
    assert(L.load(memory(mixed), cat, JASON).locked == "not a successor of the anchor")
    -- Control: A's own revision 2 anchor accepts A's revision 3 as its direct successor.
    local a2 = copyFiles(base)
    local s3 = memory(a2)
    local w = assert(L.load(s3, cat, JASON))
    w = assert(L.confirm(s3, cat, w, assert(L.quote(w, cat, app(), {kind="pass", tier=1})), app()))
    local ok = {["club.txt"]=a["club.txt"], [L.ANCHOR]=a2[L.ANCHOR]}
    local r = assert(L.load(memory(ok), cat, JASON))
    assert(not r.locked and r.revision == 3 and r.anchorLag)
end)

case("R3 commits accept only shop operations on the stored base", function()
    local files, v = fresh()
    local st = memory(files)
    local text = files["club.txt"]
    -- A raw state, even a valid one for another owner, is not an operation.
    local foreign = shop.new(LUCIA.owner, "111")
    refuses("unknown operation", L.commit(st, cat, v, foreign))
    refuses("unknown operation", L.commit(st, cat, v, {kind="state", state=v.state}))
    refuses("unknown operation", L.commit(st, cat, v, nil))
    -- Cross-ledger proposals: a quote made on Lucia's ledger cannot be confirmed on Jason's.
    local lf = playClub(MIXED)
    local lst = memory(lf)
    local lv = assert(L.import(lst, cat, LUCIA))
    local lctx = app(); lctx.owner = LUCIA.owner
    local lq = assert(L.quote(lv, cat, lctx, {kind="pass", tier=1}))
    refuses("unknown context", L.confirm(st, cat, v, lq, lctx))
    refuses("unknown context", L.confirm(st, cat, v, lq, app()))
    -- A mutated view cannot supply the base: the stored state decides.
    local m = assert(L.load(st, cat, JASON))
    m.state.pending, m.state.guard, m.state.level, m.state.expiry = 99999, 0, 3, MINUTE*2
    local c = catchOf(11, BASS, 9)
    refuses("no pass", L.keep(st, cat, m, c, keepCtx(11), stowOf(c)))
    m = assert(L.load(st, cat, JASON))
    m.owner = LUCIA.owner
    refuses("wrong owner", L.commit(st, cat, m, {kind="rollover", session="222"}))
    m = assert(L.load(st, cat, JASON))
    m.text = m.text:gsub("420", "421")
    refuses("stale snapshot", L.commit(st, cat, m, {kind="rollover", session="222"}))
    assert(files["club.txt"] == text)
    -- Rollover only through the explicit operation, never back, never to the same session.
    m = assert(L.load(st, cat, JASON))
    refuses("unknown session", L.commit(st, cat, m, {kind="rollover", session="111"}))
    -- Guards and serials never go backwards across a real sequence.
    m = assert(L.confirm(st, cat, m, assert(L.quote(m, cat, app(), {kind="pass", tier=1})), app()))
    local c1 = catchOf(11, BLUEGILL, 9)
    m = assert(L.keep(st, cat, m, c1, keepCtx(11), stowOf(c1)))
    local g, s = m.state.guard, m.state.serial
    local stale = catchOf(10, BLUEGILL, 9)
    refuses("landing already kept", L.keep(st, cat, m, stale, keepCtx(10), stowOf(stale)))
    m = assert(L.load(st, cat, {owner=JASON.owner, session="222", verified=true}))
    assert(m.state.guard == 0 and m.state.serial == s and m.state.past[1] == "111" and g == 11)
end)

case("R4 import write faults never raise and never report success", function()
    local expect = {
        [L.CLUB]={fail="uncertain: club write failed", throw="uncertain: club write failed",
            torn="uncertain: club write failed", lost="uncertain: club write failed"},
        [L.ANCHOR]={fail="uncertain: anchor write failed", throw="uncertain: anchor write failed",
            torn="uncertain: anchor write failed", lost="uncertain: anchor write failed"},
    }
    local after = {
        [L.CLUB]={fail="needs import", throw="needs import", torn="truncated or malformed file", lost="anchor missing"},
        [L.ANCHOR]={fail="anchor missing", throw="anchor missing", torn="anchor unreadable", lost=false},
    }
    for _, target in ipairs({L.CLUB, L.ANCHOR}) do
        for _, mode in ipairs({"fail", "throw", "torn", "lost"}) do
            local files = playClub(MIXED)
            local original = files["club.txt"]
            local st = memory(files, function(name) if name == target then return mode end end)
            local ok, v, why = pcall(L.import, st, cat, JASON)
            assert(ok, "import raised")
            assert(v == nil and why == expect[target][mode], target.." "..mode.." "..tostring(why))
            local r, err = L.load(memory(files), cat, JASON)
            local want = after[target][mode]
            if want == false then
                assert(r and not r.locked and r.revision == 1, "lost anchor ack still lands")
            elseif want == "needs import" then
                assert(r == nil and err == want and files["club.txt"] == original)
                assert(L.import(memory(files), cat, JASON), "a clean retry imports")
            else
                assert(r and r.locked == want, target.." "..mode.." "..tostring(r and r.locked))
            end
        end
    end
    -- The reported reproduction.
    local ok, v, why = pcall(L.import, memory(playClub(MIXED), function() return "throw" end), cat, JASON)
    assert(ok and v == nil and why == "uncertain: club write failed")
end)

case("acknowledged but missing write cannot advance the anchor", function()
    local files, v = fresh()
    local before = copyFiles(files)
    local st = memory(files)
    local replace = st.replace
    st.replace = function(name, text)
        if name == L.CLUB then return true end
        return replace(name, text)
    end
    local q = assert(L.quote(v, cat, app(), {kind="pass", tier=1}))
    refuses("ambiguous write", L.confirm(st, cat, v, q, app()))
    assert(same(before, files))
end)

print(("Ledger OK  %d cases"):format(passed))
