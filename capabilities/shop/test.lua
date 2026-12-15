-- E02a tests. Run from the repository root: lua5.4 capabilities/shop/test.lua
package.path = "capabilities/shop/?.lua;"..package.path
local shop = require("shop")

local function read(path)
    local f = assert(io.open(path)); local t = f:read("a"); f:close(); return t
end
local speciesText, guideText, clubSource = read("Club/species.txt"), read("Club/guide.txt"), read("Club/main.lua")
local cat = assert(shop.parse_catalogue(speciesText, guideText))

local passed = 0
local function case(name, fn) fn(); passed = passed+1; io.write("ok  ", name, "\n") end
local function refuses(want, ok, why)
    assert(ok == nil, "expected refusal '"..want.."'")
    assert(why == want, "expected '"..want.."' got '"..tostring(why).."'")
end

-- Real catalogue keys.
local BLUEGILL, CHUB, BASS = "7EFE132328B8A025", "F2ECFE4F3DADC788", "763AEC56FEF02612"
local PICKEREL = "04739EA95782A9C9"
assert(cat.guide[BLUEGILL].tier == 1 and cat.guide[PICKEREL].tier == 2)
local OWNER, MINUTE = "slot-test", 3000000

case("rules match Club/main.lua", function()
    local l = clubSource:match("local licences=(%b{})")
    assert(l == '{{"Shore",100,75},{"Coastal",250,200},{"Offshore",500,450}}', l)
    for i, t in ipairs(shop.licences) do
        assert(l:find('"'..t.name..'",'..t.xp..','..t.price, 1, true))
        assert(i <= 3)
    end
    assert(clubSource:match("local upgrades=(%b{})") == "{[6]={9,100},[9]={12,200}}")
    assert(clubSource:find("level,expiry=i,minute+7*1440", 1, true) and shop.TERM == 7*1440)
    assert(clubSource:find("total*10", 1, true) and shop.XP_PER_FISH == 10)
    assert(clubSource:find("local capacity=6\n", 1, true))
    local n = 0
    for _ in pairs(cat.guide) do n = n+1 end
    assert(n == 35)
end)

-- Runs the unchanged Club/main.lua with synthetic landings and returns club.txt.
local function playClub(landings)
    local files = {["species.txt"]=speciesText, ["guide.txt"]=guideText}
    local frame, now = nil, 0
    vh = {session=function() return 111 end, read_file=function(n) return files[n] end,
        write_file=function(n, v) files[n] = v end, on_frame=function(fn) frame = fn end,
        log=function() end, ticks=function() return now end, notify=function() end,
        page=function() return {action=function() end, clear=function() end, info=function() end} end}
    dofile("Club/main.lua")
    local text = "111\n"
    for i, l in ipairs(landings) do
        text = text..i.." "..l[1].." "..l[2].." 1\n"
        files["landings.txt"] = text
        now = now+300
        frame()
    end
    vh = nil
    return files["club.txt"]
end

local function single(n)
    local t = {}
    for i = 1, n do t[i] = {BLUEGILL, "0.5"} end
    return t
end

local base   -- state after the worst-case first pass, shared by later cases
local function ctx(extra)
    local c = {owner=OWNER, session="111", tick=100000, minute=MINUTE, channel="shop",
        proximity={supplier=shop.supplier.id, session="111", tick=99800, metres=2.5, verified=true}}
    for k, v in pairs(extra or {}) do c[k] = v end
    return c
end
local function app(extra)
    local c = ctx(extra); c.channel = "app"; c.proximity = nil; return c
end

case("first pass is reachable by releasing fish, worst case", function()
    -- One species, every fish under 5 lb: Mixed Bag never completes, Heavy Lifter is never reached.
    local nine = assert(shop.from_club(playClub(single(9)), OWNER, cat))
    assert(nine.total == 9 and nine.pending == 75 and nine.level == 0 and #nine.cooler == 0)
    local st = shop.pass_status(nine, 1, MINUTE)
    assert(st.xpShort == 10 and st.creditShort == 0 and st.price == 75)
    refuses("needs 100 XP", shop.quote(nine, cat, app(), {kind="pass", tier=1}))

    local s = assert(shop.from_club(playClub(single(10)), OWNER, cat))
    assert(s.total == 10 and s.pending == 75, s.pending)
    assert(shop.pass_status(s, 1, MINUTE).xpShort == 0)
    local q = assert(shop.quote(s, cat, app(), {kind="pass", tier=1}))
    local n, r = assert(shop.confirm(s, cat, q, app({tick=100500})))
    assert(n.level == 1 and n.expiry == MINUTE+7*1440 and n.pending == 0 and r.debit == 75)
    -- Exactly enough credit: Coastal now needs 150 more XP and $200.
    local c = shop.pass_status(n, 2, MINUTE)
    assert(c.xpShort == 150 and c.creditShort == 200 and not c.held)
    base = n
end)

case("mixed catches reach the first pass with credit to spare", function()
    local mixed = {{BLUEGILL,"0.6"},{CHUB,"0.7"},{BASS,"1.2"},{BLUEGILL,"0.4"},{CHUB,"0.9"},
        {BASS,"6.2"},{BLUEGILL,"0.5"},{CHUB,"0.5"},{BASS,"0.8"},{BLUEGILL,"0.3"}}
    local s = assert(shop.from_club(playClub(mixed), OWNER, cat))
    assert(s.total == 10 and s.pending == 75+120+150+75, s.pending)
end)

local function catchOf(landing, key, oz) return {session="111", landing=landing, key=key, oz=oz} end
local function keepCtx(landing, permitted, minute)
    if minute == nil then minute = MINUTE end
    return {owner=OWNER, session="111", minute=minute,
        area={session="111", landing=landing, permitted=permitted}}
end

case("pass at retention", function()
    local s = base
    refuses("no pass", shop.can_keep(shop.from_club(playClub(single(10)), OWNER, cat), cat,
        catchOf(11, BLUEGILL, 10), keepCtx(11, true)))
    refuses("pass expired", shop.can_keep(s, cat, catchOf(11, BLUEGILL, 10), keepCtx(11, true, s.expiry)))
    refuses("needs Coastal pass", shop.can_keep(s, cat, catchOf(11, PICKEREL, 20), keepCtx(11, true)))
    refuses("game clock unknown", shop.can_keep(s, cat, catchOf(11, BLUEGILL, 10), keepCtx(11, true, false)))
    local unknown = keepCtx(11, true); unknown.area = nil
    refuses("eligibility unknown", shop.can_keep(s, cat, catchOf(11, BLUEGILL, 10), unknown))
    -- Permission for another landing, or a guide spot, is not permission for this catch.
    refuses("eligibility unknown", shop.can_keep(s, cat, catchOf(11, BLUEGILL, 10), keepCtx(10, true)))
    local spot = keepCtx(11, true); spot.area = {session="111", landing=11, spot=cat.guide[BLUEGILL].spot}
    refuses("eligibility unknown", shop.can_keep(s, cat, catchOf(11, BLUEGILL, 10), spot))
    refuses("not permitted here", shop.can_keep(s, cat, catchOf(11, BLUEGILL, 10), keepCtx(11, false)))
    refuses("unknown species", shop.can_keep(s, cat, catchOf(11, "DEADBEEF", 10), keepCtx(11, true)))
    refuses("unknown context", shop.can_keep(s, cat, catchOf(11, BLUEGILL, 10),
        {owner="other", session="111", minute=MINUTE, area={session="111", landing=11, permitted=true}}))
    refuses("unknown context", shop.can_keep(s, cat, {session="222", landing=11, key=BLUEGILL, oz=10}, keepCtx(11, true)))
    -- Fill the cooler, then the seventh is refused.
    for i = 11, 16 do s = assert(shop.keep(s, cat, catchOf(i, BLUEGILL, 8), keepCtx(i, true))) end
    assert(#s.cooler == 6)
    refuses("cooler full", shop.keep(s, cat, catchOf(17, BLUEGILL, 8), keepCtx(17, true)))
    refuses("landing already kept", shop.can_keep(s, cat, catchOf(16, BLUEGILL, 8), keepCtx(16, true)))
    base = s
end)

case("quote and sell legal fish once at the supplier", function()
    local s = base
    local before = shop.encode(s)
    local q = assert(shop.quote(s, cat, ctx(), {kind="sell", ids={"111:11", "111:13"}}))
    assert(q.credit == 2*cat.guide[BLUEGILL].price)
    assert(shop.encode(s) == before, "quote must not change state")
    -- Cancelling is simply not confirming: the state still holds both fish.
    assert(#s.cooler == 6)
    local n, r = assert(shop.confirm(s, cat, q, ctx({tick=101000, proximity={supplier=shop.supplier.id,
        session="111", tick=100900, metres=3.9, verified=true}})))
    assert(shop.encode(s) == before, "confirm must not change its input")
    assert(n.pending == s.pending+20 and #n.cooler == 4 and r.credit == 20 and #r.items == 2)
    for _, e in ipairs(n.cooler) do assert(e.id ~= "111:11" and e.id ~= "111:13") end
    -- Repeated identical fish: 111:12 has the same species and weight as the sold ones and stays.
    local left = {}
    for _, e in ipairs(n.cooler) do left[e.id] = true end
    assert(left["111:12"] and left["111:14"] and left["111:15"] and left["111:16"])
    -- Replay returns the original receipt and changes nothing.
    local again, why, prior = shop.confirm(n, cat, q, ctx({tick=101100}))
    assert(again == nil and why == "already applied" and prior.id == r.id)
    -- Reload, then replay.
    local reloaded = assert(shop.decode(shop.encode(n), cat))
    assert(shop.encode(reloaded) == shop.encode(n))
    local again2, why2 = shop.confirm(reloaded, cat, q, ctx({tick=101200}))
    assert(again2 == nil and why2 == "already applied")
    -- A sold fish cannot be kept again under the same landing.
    refuses("landing already kept", shop.can_keep(n, cat, catchOf(11, BLUEGILL, 8), keepCtx(11, true)))
    base = n
end)

case("interrupted confirm leaves the fish and credit unchanged, then applies once", function()
    local s = base
    local q = assert(shop.quote(s, cat, ctx(), {kind="sell", ids={"111:12"}}))
    local lost = assert(shop.confirm(s, cat, q, ctx({tick=100100})))
    lost = nil   -- the caller crashed before storing the new state
    assert(#s.cooler == 4)
    local n = assert(shop.confirm(s, cat, q, ctx({tick=100200})))
    assert(n.pending == s.pending+10 and #n.cooler == 3)
    refuses("already applied", shop.confirm(n, cat, q, ctx({tick=100300})))
end)

case("proximity, ownership, claim and channel are rechecked at confirmation", function()
    local s = base
    local q = assert(shop.quote(s, cat, ctx(), {kind="sell", ids={"111:12"}}))
    local function at(p) local c = ctx({tick=100500}); c.proximity = p; return c end
    local function prox(t) local p = {supplier=shop.supplier.id, session="111", tick=100400, metres=1, verified=true}
        for k, v in pairs(t) do p[k] = v end; return p end
    refuses("proximity unknown", shop.confirm(s, cat, q, at(nil)))
    refuses("proximity unknown", shop.confirm(s, cat, q, at(prox({verified=false}))))
    refuses("proximity unknown", shop.confirm(s, cat, q, at(prox({supplier="supplier-2"}))))
    refuses("proximity unknown", shop.confirm(s, cat, q, at(prox({session="222"}))))
    refuses("proximity stale", shop.confirm(s, cat, q, at(prox({tick=99000}))))
    refuses("proximity stale", shop.confirm(s, cat, q, at(prox({tick=100600}))))
    refuses("too far from supplier", shop.confirm(s, cat, q, at(prox({metres=4.01}))))
    refuses("too far from supplier", shop.confirm(s, cat, q, at(prox({metres=0/0}))))
    refuses("unknown context", shop.confirm(s, cat, q, ctx({tick=100500, owner="slot-other"})))
    refuses("unknown context", shop.confirm(s, cat, q, ctx({tick=100500, session="222"})))
    refuses("unknown context", shop.confirm(s, cat, q, app({tick=100500})))
    refuses("quote expired", shop.confirm(s, cat, q, ctx({tick=100000+shop.QUOTE_MS+1,
        proximity=prox({tick=100000+shop.QUOTE_MS})})))
    refuses("quote stale", shop.confirm(s, cat, q, ctx({tick=99000, proximity=prox({tick=98900})})))
    local claimed = shop.decode(shop.encode(s):gsub("\nclaim idle\n", "\nclaim claim 111 1 5 120 77\n"), cat)
    refuses("wallet claim pending", shop.quote(claimed, cat, ctx(), {kind="sell", ids={"111:12"}}))
    refuses("quote stale", shop.confirm(claimed, cat, q, ctx({tick=100500})))
    refuses("sell at the supplier", shop.quote(s, cat, app(), {kind="sell", ids={"111:12"}}))
end)

case("competing app purchase makes the shop quote stale", function()
    local s = base
    local q = assert(shop.quote(s, cat, ctx(), {kind="sell", ids={"111:12"}}))
    -- Not enough credit for the upgrade yet: sell first in another quote, then upgrade in the app.
    assert(s.pending < 100)
    local rich = assert(shop.decode(shop.encode(s):gsub("\npending %d+\n", "\npending 150\n"), cat))
    local qs = assert(shop.quote(rich, cat, ctx(), {kind="sell", ids={"111:12"}}))
    local qa = assert(shop.quote(rich, cat, app(), {kind="upgrade"}))
    local a = assert(shop.confirm(rich, cat, qa, app({tick=100100})))
    assert(a.capacity == 9 and a.pending == 50)
    refuses("quote stale", shop.confirm(a, cat, qs, ctx({tick=100200})))
    -- The other order: the shop sale wins, the app upgrade quote goes stale.
    local b = assert(shop.confirm(rich, cat, qs, ctx({tick=100200})))
    refuses("quote stale", shop.confirm(b, cat, qa, app({tick=100300})))
    -- A keep after quoting also stales it.
    local k = assert(shop.keep(s, cat, catchOf(20, BLUEGILL, 9), keepCtx(20, true)))
    refuses("quote stale", shop.confirm(k, cat, q, ctx({tick=100200})))
end)

case("selection is validated", function()
    local s = base
    refuses("nothing selected", shop.quote(s, cat, ctx(), {kind="sell", ids={}}))
    refuses("duplicate selection", shop.quote(s, cat, ctx(), {kind="sell", ids={"111:12", "111:12"}}))
    refuses("fish not in cooler", shop.quote(s, cat, ctx(), {kind="sell", ids={"111:11"}}))
    refuses("unknown request", shop.quote(s, cat, ctx(), {kind="buy-lure"}))
    refuses("unknown pass", shop.quote(s, cat, app(), {kind="pass", tier=4}))
    refuses("unknown quote", shop.confirm(s, cat, nil, ctx()))
    -- A forged quote with a higher price is refused.
    local q = assert(shop.quote(s, cat, ctx(), {kind="sell", ids={"111:12"}}))
    q.credit, q.items[1].price = 500, 500
    refuses("quote stale", shop.confirm(s, cat, q, ctx({tick=100100})))
    -- A changed catalogue price between quote and confirm is refused.
    local q2 = assert(shop.quote(s, cat, ctx(), {kind="sell", ids={"111:12"}}))
    local cat2 = assert(shop.parse_catalogue(speciesText, guideText:gsub(BLUEGILL.."|1|10|", BLUEGILL.."|1|11|")))
    refuses("quote stale", shop.confirm(s, cat2, q2, ctx({tick=100100})))
end)

case("illicit entries are never quoted or sold", function()
    local club = "v1 111 1 12 300 1 0 - 0\nNone\nidle\nserial 0\ncup 1 0 0 0 0\n"..
        "member 1 9999999 0 0 -\ncapacity 6\nkept "..BLUEGILL.." 8 0\nkept "..BLUEGILL.." 8 1\n"
    local s = assert(shop.from_club(club, OWNER, cat))
    assert(s.cooler[1].legal == false and s.cooler[2].legal == true)
    refuses("not a legal entry", shop.quote(s, cat, ctx(), {kind="sell", ids={s.cooler[1].id}}))
    refuses("not a legal entry", shop.quote(s, cat, ctx(), {kind="sell", ids={s.cooler[2].id, s.cooler[1].id}}))
    -- Turning the entry legal after quoting changes the fingerprint.
    local q = assert(shop.quote(s, cat, ctx(), {kind="sell", ids={s.cooler[2].id}}))
    local t = shop.decode(shop.encode(s):gsub(" 8 1\n", " 8 0\n"), cat)
    refuses("quote stale", shop.confirm(t, cat, q, ctx({tick=100100})))
end)

case("passes and cooler upgrades follow the app rules in both channels", function()
    local s = assert(shop.decode(shop.encode(base):gsub("\npending %d+\n", "\npending 400\n")
        :gsub("\ntotal %d+\n", "\ntotal 25\n"), cat))
    refuses("pass already held", shop.quote(s, cat, app(), {kind="pass", tier=1}))
    refuses("game clock unknown", shop.quote(s, cat, app({minute=false}), {kind="pass", tier=2}))
    local q = assert(shop.quote(s, cat, ctx(), {kind="pass", tier=2}))
    local n = assert(shop.confirm(s, cat, q, ctx({tick=100200, minute=MINUTE+5})))
    assert(n.level == 2 and n.expiry == MINUTE+5+shop.TERM and n.pending == 200)
    refuses("needs 500 XP", shop.quote(n, cat, app(), {kind="pass", tier=3}))
    local u1 = assert(shop.confirm(n, cat, assert(shop.quote(n, cat, ctx(), {kind="upgrade"})), ctx({tick=100300})))
    assert(u1.capacity == 9 and u1.pending == 100)
    refuses("not enough Club credit", shop.quote(u1, cat, app(), {kind="upgrade"}))
    local rich = assert(shop.decode(shop.encode(u1):gsub("\npending %d+\n", "\npending 200\n"), cat))
    local u2 = assert(shop.confirm(rich, cat, assert(shop.quote(rich, cat, app(), {kind="upgrade"})), app({tick=100400})))
    assert(u2.capacity == 12 and u2.pending == 0)
    refuses("cooler at maximum", shop.quote(u2, cat, app(), {kind="upgrade"}))
    -- After expiry the same tier can be bought again at full price.
    local exp = assert(shop.decode(shop.encode(n):gsub("\npending %d+\n", "\npending 200\n"), cat))
    local later = app({minute=n.expiry})
    local renew = assert(shop.confirm(exp, cat, assert(shop.quote(exp, cat, later, {kind="pass", tier=2})), later))
    assert(renew.expiry == n.expiry+shop.TERM and renew.pending == 0)
end)

case("malformed state and catalogue fail closed", function()
    local good = shop.encode(base)
    local bad = {
        good:gsub("\npending %d+\n", "\npending -5\n"),
        good:gsub("\ncapacity 6\n", "\ncapacity 7\n"),
        good:gsub("\nlevel 1\n", "\nlevel 4\n"),
        good:gsub("111:14", "111:12"),
        good:gsub("^shop1", "shop2"),
        good:gsub("\nowner [^\n]+", "\nowner a b"),
        good:gsub(" 8 1\n", " 0 1\n", 1),
        good:gsub(" 8 1\n", " 8 2\n", 1),
        good.."kept 111:99 "..BLUEGILL.." 8 1\n",   -- cooler line after receipts
        good.."junk\n",
        good:sub(1, -2),
        (good:gsub("\nserial %d+\n", "\nserial 99999999999999999999\n")),
    }
    for i, text in ipairs(bad) do
        local s, why = shop.decode(text, cat)
        assert(s == nil and why == "malformed state", "case "..i)
    end
    -- Unknown species in an otherwise valid snapshot.
    refuses("unknown species in cooler", shop.decode(good:gsub("111:12 "..BLUEGILL, "111:12 DEADBEEF"), cat))
    -- Too many entries for the capacity.
    local over = good
    for i = 30, 35 do over = over:gsub("\nreceipt", "\nkept 111:"..i.." "..BLUEGILL.." 8 1\nreceipt", 1) end
    refuses("malformed state", shop.decode(over, cat))
    -- A sold id reappearing in the cooler.
    refuses("malformed state", shop.decode(good:gsub("111:12 ", "111:11 ", 1), cat))
    -- Malformed tables are refused by every entry point.
    local broken = shop.decode(good, cat); broken.pending = 1.5
    refuses("malformed state", shop.quote(broken, cat, ctx(), {kind="upgrade"}))
    refuses("malformed state", shop.confirm(broken, cat, {id="q:x"}, ctx()))
    refuses("malformed state", shop.can_keep(broken, cat, catchOf(30, BLUEGILL, 8), keepCtx(30, true)))
    broken.pending = base.pending; broken.extra = 1
    refuses("malformed state", shop.quote(broken, cat, ctx(), {kind="upgrade"}))
    refuses("malformed state", shop.from_club("v2 garbage\n", OWNER, cat))
    refuses("malformed state", shop.from_club("v1 111 1 12 300 1 0 - 0\nNone\nidle\nserial 0\ncapacity 6\n"..
        "kept "..BLUEGILL.." 0 1\n", OWNER, cat))
    assert(shop.parse_catalogue(speciesText, guideText.."FFFF|1|10|x|y\n") == nil)
    assert(shop.parse_catalogue(speciesText, guideText:gsub("|1|10|", "|4|10|", 1)) == nil)
    assert(shop.parse_catalogue(speciesText, nil) == nil)
end)

case("receipt history is bounded and old quotes stay unusable", function()
    local s = assert(shop.decode(shop.encode(base):gsub("\npending %d+\n", "\npending 0\n"), cat))
    local first
    for i = 1, shop.KEEP_RECEIPTS+2 do
        local id = "111:"..(100+i)
        s = assert(shop.keep(s, cat, catchOf(100+i, BLUEGILL, 8), keepCtx(100+i, true)))
        local q = assert(shop.quote(s, cat, ctx(), {kind="sell", ids={id}}))
        first = first or {q=q, s=s}
        s = assert(shop.confirm(s, cat, q, ctx({tick=100100})))
    end
    assert(#s.receipts == shop.KEEP_RECEIPTS and s.pending == (shop.KEEP_RECEIPTS+2)*10)
    -- The first receipt was dropped from history; its quote is still refused as stale.
    refuses("quote stale", shop.confirm(s, cat, first.q, ctx({tick=100200})))
end)

case("randomized operations conserve credit and fish", function()
    local rng = 12345
    local function rand(n) rng = (rng*1103515245+12345) % 2147483648; return rng % n + 1 end
    local s = assert(shop.decode(shop.encode(base):gsub("\npending %d+\n", "\npending 0\n")
        :gsub("\ntotal %d+\n", "\ntotal 60\n"), cat))
    local start, credits, debits, landing, sold = s.pending, 0, 0, 500, {}
    local quotes = {}
    local keys = {BLUEGILL, CHUB, BASS, PICKEREL}
    for step = 1, 3000 do
        local tick, op = 200000+step*10, rand(7)
        local c = ctx({tick=tick, proximity={supplier=shop.supplier.id, session="111", tick=tick, metres=1, verified=true}})
        if op == 1 then
            landing = landing+1
            local n = shop.keep(s, cat, catchOf(landing, keys[rand(4)], rand(64)), keepCtx(landing, rand(5) > 1))
            if n then s = n end
        elseif op == 2 and #s.cooler > 0 then
            local ids = {s.cooler[rand(#s.cooler)].id}
            if rand(2) == 1 then ids[2] = s.cooler[rand(#s.cooler)].id end
            local q = shop.quote(s, cat, c, {kind="sell", ids=ids})
            if q then quotes[#quotes+1] = q end
        elseif op == 3 then
            local q = shop.quote(s, cat, rand(2) == 1 and c or app({tick=tick}), rand(2) == 1 and {kind="upgrade"} or {kind="pass", tier=rand(3)})
            if q then quotes[#quotes+1] = q end
        elseif op >= 4 and #quotes > 0 then
            local q = quotes[rand(#quotes)]
            local use = q.channel == "app" and app({tick=tick, minute=MINUTE+step}) or c
            local before = shop.encode(s)
            local n, r = shop.confirm(s, cat, q, use)
            assert(shop.encode(s) == before)
            if n then
                credits, debits = credits+r.credit, debits+r.debit
                for _, id in ipairs(r.items) do assert(not sold[id], "sold twice"); sold[id] = true end
                s = n
                if rand(4) == 1 then s = assert(shop.decode(shop.encode(s), cat)) end
            end
        end
        assert(s.pending == start+credits-debits and s.pending >= 0)
        for _, e in ipairs(s.cooler) do assert(not sold[e.id]) end
    end
    assert(credits > 0 and debits > 0, "the run should exercise both directions")
end)

-- Review regressions (PR #19) ---------------------------------------------------------

local function fresh(session, owner)
    local s = shop.new(owner or OWNER, session or "s")
    s.total, s.level, s.expiry = 20, 1, MINUTE+shop.TERM
    return assert(shop.decode(shop.encode(s), cat))
end
local function sctx(session, owner, extra)
    local c = {owner=owner or OWNER, session=session, tick=100000, minute=MINUTE, channel="shop",
        proximity={supplier=shop.supplier.id, session=session, tick=99900, metres=1, verified=true}}
    for k, v in pairs(extra or {}) do c[k] = v end
    return c
end
local function kc(session, landing, owner)
    return {owner=owner or OWNER, session=session, minute=MINUTE,
        area={session=session, landing=landing, permitted=true}}
end

case("R1 a landing kept and sold cannot be kept again after receipts roll off", function()
    local s = fresh("s")
    for i = 1, 17 do
        s = assert(shop.keep(s, cat, {session="s", landing=i, key=BLUEGILL, oz=8}, kc("s", i)))
        local q = assert(shop.quote(s, cat, sctx("s"), {kind="sell", ids={"s:"..i}}))
        s = assert(shop.confirm(s, cat, q, sctx("s")))
    end
    s = assert(shop.decode(shop.encode(s), cat))
    for _, r in ipairs(s.receipts) do for _, id in ipairs(r.items) do assert(id ~= "s:1") end end
    refuses("landing already kept", shop.keep(s, cat, {session="s", landing=1, key=BLUEGILL, oz=8}, kc("s", 1)))
    refuses("landing already kept", shop.keep(s, cat, {session="s", landing=17, key=BLUEGILL, oz=8}, kc("s", 17)))
    -- An earlier landing that was never kept is also closed once a later one is kept.
    local n = assert(shop.keep(fresh("s"), cat, {session="s", landing=5, key=BLUEGILL, oz=8}, kc("s", 5)))
    refuses("landing already kept", shop.keep(n, cat, {session="s", landing=4, key=BLUEGILL, oz=8}, kc("s", 4)))
    -- New session: landings restart, the old session stays closed.
    local t = assert(shop.rollover(s, "t"))
    assert(t.guard == 0 and t.past[1] == "s")
    t = assert(shop.keep(t, cat, {session="t", landing=1, key=BLUEGILL, oz=8}, kc("t", 1)))
    refuses("session already closed", shop.rollover(t, "s"))
    refuses("unknown session", shop.rollover(t, "t"))
    refuses("unknown session", shop.rollover(t, "bad:session"))
    refuses("malformed state", shop.decode(shop.encode(t):gsub("\npast s\n", "\npast s\npast s\n"), cat))
    refuses("malformed state", shop.decode(shop.encode(t):gsub("\npast s\n", "\npast t\n"), cat))
    refuses("unknown context", shop.keep(t, cat, {session="s", landing=99, key=BLUEGILL, oz=8}, kc("s", 99)))
    -- A guard below a kept landing of this session is malformed.
    refuses("malformed state", shop.decode(shop.encode(t):gsub("\nguard 1\n", "\nguard 0\n"), cat))
end)

case("R2 quotes are bound to the exact request, owner, session and channel", function()
    local s = fresh("s")
    for i = 18, 19 do s = assert(shop.keep(s, cat, {session="s", landing=i, key=BLUEGILL, oz=8}, kc("s", i))) end
    local q1 = assert(shop.quote(s, cat, sctx("s"), {kind="sell", ids={"s:18"}}))
    local q2 = assert(shop.quote(s, cat, sctx("s"), {kind="sell", ids={"s:19"}}))
    assert(q1.id ~= q2.id)
    local n, r = assert(shop.confirm(s, cat, q1, sctx("s")))
    local x, why, leak = shop.confirm(n, cat, q2, sctx("s"))
    assert(x == nil and why == "quote stale" and leak == nil)
    -- q2 still works against the state it was quoted on, and sells the other fish.
    local n2, r2 = assert(shop.confirm(s, cat, q2, sctx("s")))
    assert(r2.items[1] == "s:19" and n2.cooler[1].id == "s:18")
    -- Exact replay discloses the receipt; anything else does not.
    local _, w, back = shop.confirm(n, cat, q1, sctx("s"))
    assert(w == "already applied" and back.id == r.id)
    local function tamper(fn)
        local c = {}
        for k, v in pairs(q1) do c[k] = v end
        c.request = {kind="sell", ids={table.unpack(q1.request.ids)}}
        fn(c)
        local a, b, c3 = shop.confirm(n, cat, c, sctx("s"))
        assert(a == nil and b ~= "already applied" and c3 == nil, b)
        return b
    end
    assert(tamper(function(c) c.request.ids = {"s:19"} end) == "unknown quote")
    assert(tamper(function(c) c.items = nil end) == "unknown quote")
    assert(tamper(function(c) c.request = "sell" end) == "unknown quote")
    assert(tamper(function(c) c.request = {kind="sell", ids={"s:18", nil, "s:19"}} end) == "unknown quote")
    assert(tamper(function(c) c.request = {kind="pass", tier=1} end) == "unknown quote")
    assert(tamper(function(c) c.items = {"x"} end) == "unknown quote")
    assert(tamper(function(c) c.channel = "app" end) == "unknown quote")
    assert(tamper(function(c) c.owner = "other" end) == "unknown quote")
    assert(tamper(function(c) c.id = 7 end) == "unknown quote")
    -- Correct quote, wrong caller.
    local _, w2, l2 = shop.confirm(n, cat, q1, sctx("s", "other"))
    assert(w2 == "unknown context" and l2 == nil)
    local app2 = sctx("s"); app2.channel = "app"
    local _, w3, l3 = shop.confirm(n, cat, q1, app2)
    assert(w3 == "unknown context" and l3 == nil)
    -- A stored receipt for the same quote id but other items never discloses.
    local forged = shop.encode(s).."receipt r:s:1 "..q1.id.." sell 10 0 s:17\n"
    local fs = assert(shop.decode(forged, cat))
    local _, w4, l4 = shop.confirm(fs, cat, q1, sctx("s"))
    assert(w4 == "unknown quote" and l4 == nil)
    refuses("unknown quote", shop.confirm(s, cat, "q", sctx("s")))
    refuses("unknown request", shop.quote(s, cat, sctx("s"), "sell"))
    refuses("unknown request", shop.quote(s, cat, sctx("s"), {kind="sell", ids={"s:18", nil, "s:19"}}))
    refuses("unknown request", shop.quote(s, cat, sctx("s"), {kind="sell", ids="s:18"}))
end)

case("R3 club.txt import validates every line it uses", function()
    local head = "v1 111 1 12 300 1 0 - 0\nNone\nidle\nserial 0\ncup 1 0 0 0 0\n"
    local ok = head.."member 1 9999999 0 0 -\ncapacity 9\nkept "..BLUEGILL.." 8 1\nkept "..CHUB.." 9 0\n"
    local s = assert(shop.from_club(ok, OWNER, cat))
    assert(#s.cooler == 2 and s.capacity == 9 and s.level == 1)
    assert(s.cooler[1].id == "legacy:111:1" and s.cooler[2].id == "legacy:111:2")
    local bad = {
        head.."kept badrow\n",
        head.."kept "..BLUEGILL.." 8\n",
        head.."kept "..BLUEGILL.." 8 2\n",
        head.."kept "..BLUEGILL.." 8 1 extra\n",
        head.."kept  "..BLUEGILL.." 8 1\n",
        head.."keptx\n",
        head.."member 1 9999999 0 0 -\nmember 2 9999999 0 0 -\n",
        head.."member 1 9999999\n",
        head.."capacity 9\ncapacity 12\n",
        head.."capacity 7\n",
        head.."capacity\n",
        head:gsub("\nserial 0\n", "\n"),
        "v1 111 1 12 300 9 0 - 0\nNone\nidle\nserial 0\n",
        head:sub(1, -2),
        head:gsub("\n", "\r\n"),
        head.."kept "..("1"):rep(40).." 8 1\n",
    }
    for i, text in ipairs(bad) do
        local r, why = shop.from_club(text, OWNER, cat)
        assert(r == nil and why == "malformed state", "bad club "..i)
    end
    -- Sparse lists and duplicate sold ids are malformed.
    local t = shop.decode(shop.encode(s), cat)
    t.cooler[4] = t.cooler[1]
    refuses("malformed state", shop.quote(t, cat, sctx("111"), {kind="upgrade"}))
    t = shop.decode(shop.encode(s), cat); t.receipts = {[2]={id="r:111:1", quote="q:1", kind="upgrade", credit=0, debit=1, items={}}}
    refuses("malformed state", shop.quote(t, cat, sctx("111"), {kind="upgrade"}))
    local enc = shop.encode(s)
    refuses("malformed state", shop.decode(enc.."receipt r:111:1 q:a sell 10 0 s:1\nreceipt r:111:2 q:b sell 10 0 s:1\n", cat))
    refuses("malformed state", shop.decode(enc.."receipt r:111:1 q:a sell 10 0 s:1,s:1\n", cat))
    refuses("malformed state", shop.decode(enc.."receipt r:111:1 q:a sell 10 0 s:1,,s:2\n", cat))
    refuses("malformed state", shop.decode(enc.."receipt r:111:1 q:a sell 10 0 -\n", cat))
    refuses("malformed state", shop.decode(enc.."receipt r:111:1 q:a upgrade 0 100 s:1\n", cat))
    refuses("malformed state", shop.decode(enc.."receipt r:111:1 q:a pass 0 75 -\nreceipt r:111:1 q:b pass 0 75 -\n", cat))
end)

case("R4 longest valid tokens round-trip; overlong ones refuse cleanly", function()
    local owner, session = ("o"):rep(shop.NAME_LEN), ("9"):rep(shop.NAME_LEN)
    local s = fresh(session, owner)
    local big = shop.MAX_COUNT
    s = assert(shop.keep(s, cat, {session=session, landing=big, key=BLUEGILL, oz=16*2000}, kc(session, big, owner)))
    local q = assert(shop.quote(s, cat, sctx(session, owner), {kind="sell", ids={session..":"..big}}))
    local n, r = assert(shop.confirm(s, cat, q, sctx(session, owner)))
    assert(#r.id <= shop.ID_LEN and #q.id <= shop.ID_LEN)
    assert(shop.encode(assert(shop.decode(shop.encode(n), cat))) == shop.encode(n))
    refuses("landing already kept", shop.keep(n, cat, {session=session, landing=big, key=BLUEGILL, oz=8}, kc(session, big, owner)))
    refuses("unknown catch", shop.keep(n, cat, {session=session, landing=big+1, key=BLUEGILL, oz=8}, kc(session, big+1, owner)))
    -- Overlong or odd tokens are refused, never asserted on.
    for _, st in ipairs({shop.new(owner.."o", "s"), shop.new(OWNER, session.."9"), shop.new("a b", "s"),
            shop.new(OWNER, "a:b"), shop.new(OWNER, "")}) do
        refuses("malformed state", shop.quote(st, cat, sctx(st.session, st.owner), {kind="upgrade"}))
        assert(not pcall(shop.encode, st))
    end
    local c = shop.new(OWNER, "s"); c.claim = "idle "
    refuses("malformed state", shop.quote(c, cat, sctx("s"), {kind="upgrade"}))
    -- Exhausted serial and an out-of-range clock refuse instead of producing invalid state.
    local e = fresh("s"); e.pending, e.serial = 500, big
    refuses("serial exhausted", shop.quote(e, cat, sctx("s"), {kind="upgrade"}))
    local m = fresh("s"); m.pending, m.total = 500, 50
    refuses("game clock unknown", shop.quote(m, cat, sctx("s", nil, {minute=big}), {kind="pass", tier=2}))
    refuses("unknown request", shop.quote(m, cat, sctx("s"), {kind="sell", ids={("x"):rep(65)}}))
end)

case("reject inconsistent sold landing guard and malformed purchase items", function()
    local s = fresh("s")
    s.pending = 500
    local q = assert(shop.quote(s, cat, sctx("s"), {kind="upgrade"}))
    q.items = 42
    refuses("unknown quote", shop.confirm(s, cat, q, sctx("s")))
    refuses("malformed state", shop.decode(shop.encode(s).."receipt r:1 q:1 sell 10 0 s:1\n", cat))
end)

print(("Shop OK  %d cases"):format(passed))
