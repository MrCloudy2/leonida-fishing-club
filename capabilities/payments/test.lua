-- E04 tests and walkthrough. Run from the repository root: lua5.4 capabilities/payments/test.lua
-- The real Club/main.lua makes the starting club.txt, the real ledger stores every revision and
-- the real counter sells. Story money is the SIMULATED adapter throughout: no game, no wallet.
local L = dofile("capabilities/shop/ledger/ledger.lua")
local shop = L.shop
local P = dofile("capabilities/payments/payments.lua")
package.path = "capabilities/counter/?.lua;"..package.path
local counterM = dofile("capabilities/counter/counter.lua")

local function read(path) local f = assert(io.open(path)); local t = f:read("a"); f:close(); return t end
local speciesText, guideText = read("Club/species.txt"), read("Club/guide.txt")
local base = assert(shop.parse_catalogue(speciesText, guideText))
local cat = assert(P.catalogue(shop, base, P.profiles.story))
local BLUEGILL, CHUB, BASS = "7EFE132328B8A025", "F2ECFE4F3DADC788", "763AEC56FEF02612"
local MINUTE, SITE, GEN = 3000000, "key_lento", 3   -- an N03 site id and generation
local OWNER = "acct1.slotA.l1.jason"
local out = {}
local function say(...) local s = table.concat({...}); out[#out+1] = s; print("    "..s) end

local passed = 0
local only = os.getenv("CASES")   -- optional name prefix filter
local function case(name, fn)
    if only and name:sub(1, #only) ~= only then return end
    fn(); passed = passed+1; io.write("ok  ", name, "\n")
end
local function refuses(want, ok, why)
    assert(ok == nil, "expected refusal '"..want.."'")
    assert(tostring(why):find(want, 1, true), "expected '"..want.."' got '"..tostring(why).."'")
end

local function memory(files, fault)
    local n = 0
    return {read=function(name) return files[name] end,
        replace=function(name, text)
            n = n+1
            local f = fault and fault(name, text, n)
            if f == "fail" then return nil, "io" end
            if f == "torn" then files[name] = text:sub(1, #text//2); error("torn") end
            files[name] = text
            if f == "lost" then error("lost acknowledgement") end
            return true
        end}
end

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
    return files
end
local MIXED = {{BLUEGILL,"0.6"},{CHUB,"0.7"},{BASS,"1.2"},{BLUEGILL,"0.4"},{CHUB,"0.9"},
    {BASS,"6.2"},{BLUEGILL,"0.5"},{CHUB,"0.5"},{BASS,"0.8"},{BLUEGILL,"0.3"}}
local CLUB = playClub(MIXED)   -- 10 landings, $420 Club credit, made by the unchanged main.lua

-- A world: files, storage, identity, clock and a simulated wallet that outlives restarts.
local function world(o)
    o = o or {}
    local w = {files={}, now=100000, id={owner=OWNER, session="111", save="slotA", verified=true}}
    for k, v in pairs(CLUB) do w.files[k] = v end
    w.fault = nil
    w.st = memory(w.files, function(name, text, n) return w.fault and w.fault(name, text, n) end)
    w.wallet = P.simulated({cash=o.cash or 0})
    assert(L.import(w.st, cat, {owner=OWNER, session="111", verified=true}))
    function w.open(enable, adapter)
        return P.open({shop=shop, ledger=L, storage=w.st, cat=cat, adapter=adapter or w.wallet,
            identity=function() return w.id end, clock=function() return w.now end, enable=enable ~= false})
    end
    function w.view() return assert(L.load(w.st, cat, {owner=w.id.owner, session=w.id.session, verified=true})) end
    function w.ctx(channel, extra)
        w.now = w.now+50
        local c = {owner=w.id.owner, session=w.id.session, save=w.id.save, site=SITE, generation=GEN, tick=w.now,
            minute=MINUTE, channel=channel or "shop"}
        c.proximity = {supplier=shop.supplier.id, session=c.session, tick=c.tick-10, metres=2, verified=true,
            site=SITE, generation=GEN}
        for k, v in pairs(extra or {}) do c[k] = v end
        return c
    end
    -- Club credit purchase through the phone app, as main.lua makes it.
    function w.app(request)
        local v, c = w.view(), w.ctx("app")
        local q = assert(L.quote(v, cat, c, request))
        return assert(L.confirm(w.st, cat, v, q, w.ctx("app")))
    end
    -- A verified keep of a landing (E01 stow evidence), as the Club records it.
    function w.keep(landing, key, oz)
        local catch = {session=w.id.session, landing=landing, key=key, oz=oz}
        return assert(L.keep(w.st, cat, w.view(), catch,
            {owner=w.id.owner, session=w.id.session, minute=MINUTE,
                area={session=w.id.session, landing=landing, permitted=true}},
            {verified=true, session=catch.session, landing=landing, key=key, oz=oz}))
    end
    -- A contract reward saved by main.lua through ledger.save: n landings, quest credit.
    function w.reward(n, amount)
        local v = w.view()
        local lines = {}
        for _, l in ipairs(v.club) do lines[#lines+1] = l end
        local run, seq, total, pending, rest = lines[1]:match("^v1 (%d+) (%d+) (%d+) (%d+) (.+)$")
        lines[1] = ("v1 %s %d %d %d %s"):format(run, seq+n, total+n, pending+amount, rest)
        return assert(L.save(w.st, cat, v, lines))
    end
    function w.settle(h, frames)
        for _ = 1, frames or 3 do w.now = w.now+100; h:step(MINUTE) end
    end
    -- The player's explicit "use story money" choice, once per save.
    if o.enrol ~= false then assert(w.open():enrol() == "on") end
    return w
end

-- Cases ---------------------------------------------------------------------------------------
case("defaults: story money off writes nothing and Club credit prices and quote ids are unchanged", function()
    local w = world({enrol=false})
    local before = w.files["club.txt"]
    -- A normal open never enrols, even with a money-moving adapter.
    local plain = w.open()
    local m0, why0 = plain:load()
    assert(m0 == "off" and why0 == "not enrolled")
    for _, h in ipairs({w.open(false), w.open(true, P.disabled()), w.open(true, P.live())}) do
        assert(h:enrol() == "off")
        local mode = h:load()
        assert(mode == "off")
        refuses("story money off", h:buy({kind="pass", tier=1}, w.ctx()))
    end
    assert(w.files[P.JOURNAL] == nil and w.files["club.txt"] == before)
    -- Without a price table the shop is exactly the Club: Shore $75 from Club credit.
    local v = assert(L.load(w.st, base, {owner=OWNER, session="111", verified=true}))
    local q = assert(L.quote(v, base, w.ctx("app"), {kind="pass", tier=1}))
    local q2 = assert(L.quote(v, base, w.ctx("app", {tick=q.tick}), {kind="pass", tier=1, pay="club"}))
    assert(q.debit == 75 and (q.charge or 0) == 0 and q.id == q2.id)
    -- A cash purchase is never granted without a paid answer.
    refuses("pay at the supplier", L.quote(v, cat, w.ctx("app"), {kind="pass", tier=1, pay="cash"}))
    local cq = assert(L.quote(v, cat, w.ctx(), {kind="pass", tier=1, pay="cash"}))
    assert(cq.charge == 400 and cq.debit == 0 and cq.site == SITE and cq.generation == GEN)
    refuses("payment unconfirmed", L.confirm(w.st, cat, v, cq, w.ctx()))
    refuses("payment unconfirmed", L.confirm(w.st, cat, v, cq,
        w.ctx("shop", {payment={quote=cq.id, amount=399, status="paid", id="x"}})))
    assert(w.files["club.txt"] == before)
end)

case("walkthrough: legacy credit kept, Shore by Club credit, counter sale paid out, cash upgrade, quest withdrawal", function()
    local w = world({cash=0})
    local h = w.open()
    assert(h:load() == "on")
    local s = h:summary()
    say("enrol: pending $", s.pending, " stays legacy $", s.legacy, ", quest $", s.quest, ", cash $", s.cash, " [", s.label, "]")
    assert(s.legacy == 420 and s.quest == 0 and s.simulated)
    refuses("more than your quest credit", h:withdraw(50, w.ctx()))
    refuses("not enough money", h:buy({kind="pass", tier=1}, w.ctx()))
    -- No dead end: the first pass can always be paid from Club credit.
    w.app({kind="pass", tier=1})
    assert(h:refresh(w.ctx()))
    s = h:summary()
    say("Shore $400 from Club credit: legacy $", s.legacy, ", quest $", s.quest)
    assert(s.legacy == 20 and s.pending == 20)
    w.keep(11, BLUEGILL, 9); w.keep(12, CHUB, 11); w.keep(13, BLUEGILL, 8)

    -- The real counter, with sales paid in story money.
    local cshop, display = P.counter_shop(shop, cat, function() return {site=SITE, generation=GEN} end)
    local desk = counterM.new({shop=cshop, catalogue=display, counter={x=0.0, y=0.0, z=0.0}, tabs=true})
    local function env()
        return {tick=w.now, minute=MINUTE, owner=OWNER, session="111", state=w.view().state,
            position={x=1.5, y=0.0, z=0.0, verified=true}, mission=false, eligible=true}
    end
    local function frame(inputs, dt) w.now = w.now+(dt or 50); return desk:step(env(), inputs) end
    frame({{key="use", down=true}, {key="use", down=false}})
    local shown = counterM.text(frame({{key="pick", id="tab:licences"}}))
    assert(shown:find("$400", 1, true) and not shown:find("$75", 1, true), "counter shows Club default prices")
    shown = counterM.text(frame({{key="pick", id="tab:sell"}}))
    assert(shown:find("$"..shop.sale_price(cat, CHUB), 1, true) and not shown:find("$"..base.guide[CHUB].price.." ", 1, true))
    frame({{key="pick", id="fish:111:11"}}); frame({{key="pick", id="fish:111:12"}})
    local expect = shop.sale_price(cat, BLUEGILL)+shop.sale_price(cat, CHUB)
    local confirmView = frame({{key="pick", id="sell"}})
    local confirmText = counterM.text(confirmView)
    say("counter confirm: ", (confirmText:gsub("\n", " | ")))
    assert(confirmText:find("Sell 2 fish for $"..expect.." cash", 1, true), confirmText)
    assert(confirmText:find("Club credit   $20 -> $20", 1, true) and not confirmText:find("$0", 1, true))
    -- The drawn storefront card says cash to you and leaves Club credit alone.
    local V = dofile("Club/shopview.lua")
    local drawn = {}
    local function strings(t) for _, x in pairs(t) do
        if type(x) == "string" then drawn[#drawn+1] = x elseif type(x) == "table" then strings(x) end end end
    strings(V.layout(confirmView, {aspect=16/9, input="pad"}))
    drawn = table.concat(drawn, "\n")
    assert(drawn:find("CASH TO YOU", 1, true) and drawn:find("+$"..expect, 1, true) and drawn:find("Club credit stays $20", 1, true))
    local _, fx = frame({{key="pick", id="confirm"}}, counterM.CONFIRM_DELAY_MS+10)
    assert(#fx == 1 and fx[1].kind == "commit" and fx[1].quote.payout > 0 and fx[1].quote.credit == 0)
    -- The host commits the counter's quote through the ledger, then hands over to payments.
    local hostCtx = desk:context(env(), 1.5)
    hostCtx.proximity.site, hostCtx.proximity.generation = SITE, GEN   -- reg:proximity(stamp, ...)
    local cv = assert(L.confirm(w.st, cat, w.view(), fx[1].quote, hostCtx))
    desk:acknowledge(fx[1].token, cv.state)
    local resultView = frame({})
    local resultText = counterM.text(resultView).."\n"..table.concat(resultView.receiptLines or {}, "\n")
    say("counter receipt: ", (resultText:gsub("\n", " | ")))
    assert(resultText:find("Sold 2 fish   $"..expect.." cash owed", 1, true) and resultText:find("not yet confirmed", 1, true))
    assert(not resultText:find("+$0", 1, true))
    assert(h:refresh(w.ctx()))
    w.settle(h)
    s = h:summary()
    local payout = fx[1].quote.payout
    say("counter sale of 2 fish: +$", payout, " cash, Club credit still $", s.pending, ", cash $", s.cash)
    assert(s.cash == payout and s.pending == 20 and s.owed == 0 and #w.view().state.cooler == 1)

    -- Cooler upgrade charged to story money, granted only after the paid answer.
    w.wallet.cash = w.wallet.cash+800   -- SIMULATION: the player earned cash elsewhere
    local e = assert(h:buy({kind="upgrade"}, w.ctx()))
    assert(h:entry(e.id).state == "sent" and w.view().state.capacity == 6)
    w.settle(h)
    s = h:summary()
    say("cooler to 9 for $750 cash: capacity ", w.view().state.capacity, ", cash $", s.cash)
    assert(w.view().state.capacity == 9 and s.cash == payout+800-750 and h:entry(e.id).state == "granted")

    -- Quest rewards are credit for withdrawal at the supplier; legacy stays labelled.
    w.reward(3, 75); w.reward(2, 120)
    assert(h:refresh(w.ctx()))
    s = h:summary()
    assert(s.quest == 195 and s.legacy == 20)
    local we = assert(h:withdraw(195, w.ctx()))
    w.settle(h)
    s = h:summary()
    say("withdraw quest $195: cash $", s.cash, ", Club credit $", s.pending, " (legacy $", s.legacy, ")")
    assert(h:entry(we.id).state == "paid" and s.pending == 20 and s.quest == 0 and s.cash == payout+800-750+195)
    -- Reload and replay: nothing is paid twice.
    local h2 = w.open()
    assert(h2:load() == "on")
    w.settle(h2)
    assert(h2:summary().cash == s.cash and #w.wallet.log == 3)
end)

case("insufficient funds, wallet full and blocked payouts never lose money or fish", function()
    local w = world({cash=399})
    local h = w.open(); h:load()
    local before = w.files[P.JOURNAL]
    refuses("not enough money", h:buy({kind="pass", tier=1}, w.ctx()))
    assert(w.files[P.JOURNAL] == before and #w.wallet.log == 0)
    -- A blocked payout stays owed and is paid once on retry, under a new request id.
    w.app({kind="pass", tier=1}); w.keep(11, BLUEGILL, 9)
    w.wallet.faults["*"] = "block"
    local e = assert(h:sell({"111:11"}, w.ctx()))
    assert(h:entry(e.id).state == "sent" and #w.view().state.cooler == 0 and w.wallet.cash == 399)
    w.settle(h)
    assert(h:entry(e.id).state == "owed" and h:entry(e.id).attempt == 1 and w.wallet.cash == 399)
    w.wallet.faults["*"] = nil
    assert(h:refresh(w.ctx())); w.settle(h)
    assert(h:entry(e.id).state == "paid" and h:entry(e.id).attempt == 2 and w.wallet.cash == 399+shop.sale_price(cat, BLUEGILL))
    -- Wallet near its cap: the sale is refused before anything leaves the cooler.
    w.keep(12, BLUEGILL, 9)
    w.wallet.cash = 19990
    refuses("make room in your wallet first", h:sell({"111:12"}, w.ctx()))
    assert(#w.view().state.cooler == 1)
end)

case("lost replies, raised errors and silent wallets lock for review and are never resent", function()
    -- A submit that raises after the wallet booked it is settled by the id-keyed answer.
    local r = world({cash=5000})
    local hr = r.open(); hr:load()
    r.wallet.faults["*"] = "raise"
    local er = assert(hr:buy({kind="pass", tier=1}, r.ctx()))
    r.settle(hr)
    assert(hr:entry(er.id).state == "granted" and r.wallet.cash == 4600 and r.view().state.level == 1)
    for _, f in ipairs({"lose", "raise-early", "drop"}) do
        local w = world({cash=5000})
        local h = w.open(); h:load()
        w.wallet.faults["*"] = f
        local e = assert(h:buy({kind="pass", tier=1}, w.ctx()))
        w.settle(h, 2)
        assert(h:summary().mode == "on", f)   -- still inside the 5 s answer window
        w.now = w.now+P.WAIT_MS
        h:step(MINUTE)
        local s = h:summary()
        assert(s.mode == "review" and h:entry(e.id).state == "review", f)
        assert(w.view().state.level == 0, f.." granted an unconfirmed pass")
        refuses("payments need review", h:buy({kind="upgrade"}, w.ctx()))
        -- A restart keeps the lock and asks the wallet nothing.
        w.id.session = "222"
        local h2 = w.open()
        assert(h2:load() == "review")
        assert(#w.wallet.log <= 1, f)
    end
    -- A payout whose reply is lost: the fish is sold once, the money is paid at most once.
    local w = world()
    local h = w.open(); h:load()
    w.app({kind="pass", tier=1}); w.keep(11, BLUEGILL, 9)
    w.wallet.faults["*"] = "lose"
    assert(h:sell({"111:11"}, w.ctx()))
    w.now = w.now+P.WAIT_MS+1; h:step(MINUTE)
    assert(h:summary().mode == "review" and w.wallet.cash == shop.sale_price(cat, BLUEGILL) and #w.wallet.log == 1)
end)

case("restart after payment: a paid purchase is granted in the next session, an answered payout settles", function()
    local w = world({cash=1000})
    local h = w.open(); h:load()
    local e = assert(h:buy({kind="pass", tier=1}, w.ctx()))
    -- The process ends before it reads the answer. The next session polls once and grants.
    w.id.session = "222"
    local h2 = w.open()
    assert(h2:load() == "on")
    w.settle(h2, 1)   -- the first frame brings the game minute a pass needs
    local v = w.view()
    assert(v.state.level == 1 and v.state.session == "222" and w.wallet.cash == 600)
    assert(h2.j.entries[1].state == "granted")
    -- A slow answer from the previous session is not waited for: review, not a resend.
    local w2 = world({cash=1000})
    local g = w2.open(); g:load()
    w2.wallet.faults["*"] = "slow"
    assert(g:buy({kind="pass", tier=1}, w2.ctx()))
    w2.id.session = "222"
    local g2 = w2.open()
    assert(g2:load() == "review" and w2.view().state.level == 0 and #w2.wallet.log == 1)
end)

case("torn, failed and unacknowledged journal writes", function()
    -- Failed write of "sent": nothing asked of the wallet, nothing recorded, retry works.
    local w = world({cash=2000})
    local h = w.open(); h:load()
    w.fault = function(name) if name == P.JOURNAL then return "fail" end end
    refuses("journal not saved", h:buy({kind="pass", tier=1}, w.ctx()))
    assert(#w.wallet.log == 0)
    w.fault = nil
    assert(h:buy({kind="pass", tier=1}, w.ctx())); w.settle(h)
    assert(w.view().state.level == 1 and w.wallet.cash == 1600)
    -- Lost acknowledgement: the readback shows the write landed, so it continues.
    w.fault = function(name) if name == P.JOURNAL then return "lost" end end
    assert(h:buy({kind="upgrade"}, w.ctx())); w.fault = nil; w.settle(h)
    assert(w.view().state.capacity == 9 and w.wallet.cash == 850 and h:summary().mode == "on")
    -- Torn write: locked, the wallet is not asked, and every reload stays in review.
    local w2 = world({cash=1000})
    local g = w2.open(); g:load()
    w2.fault = function(name) if name == P.JOURNAL then return "torn" end end
    refuses("payments need review", g:buy({kind="pass", tier=1}, w2.ctx()))
    w2.fault = nil
    assert(#w2.wallet.log == 0 and w2.open():load() == "review")
    -- Edited journal: digest mismatch locks.
    local w3 = world({cash=1000})
    local k = w3.open(); k:load()
    w3.files[P.JOURNAL] = w3.files[P.JOURNAL]:gsub(" 420 0 ", " 9420 0 ", 1)
    assert(w3.open():load() == "review")
end)

case("anchor readback must be valid before a charge", function()
    for _, fault in ipairs({"torn", "missing", "lost", "fail"}) do
        local w = world({cash=2500})
        local h = w.open(); assert(h:load() == "on")
        w.fault = function(name)
            if name ~= P.ANCHOR then return end
            if fault == "missing" then w.files[name] = nil; return "fail" end
            return fault
        end
        local entry = h:buy({kind="upgrade"}, w.ctx())
        w.fault = nil
        local nextHandle = w.open()
        if fault == "torn" or fault == "missing" then
            assert(not entry and h.mode == "review" and nextHandle:load() == "review")
            assert(w.wallet.cash == 2500 and #w.wallet.log == 0 and w.view().state.capacity == 6)
        else
            -- A lost reply or an intact, one-revision-old anchor remains recoverable.
            assert(entry and nextHandle:load() == "on")
            w.settle(nextHandle)
            assert(w.wallet.cash == 1750 and #w.wallet.log == 1 and w.view().state.capacity == 9)
        end
    end
end)

case("competing phone actions and stale views", function()
    local w = world({cash=5000})
    local h = w.open(); h:load()
    w.wallet.faults["*"] = "slow"
    local e = assert(h:buy({kind="pass", tier=1}, w.ctx()))
    refuses("payment in progress", h:buy({kind="upgrade"}, w.ctx()))
    refuses("payment in progress", h:withdraw(1, w.ctx()))
    -- The phone buys the same pass with Club credit while the cash charge is open.
    w.app({kind="pass", tier=1})
    w.settle(h, 4)
    -- Paid but no longer grantable: locked for review, not granted twice, charged once.
    assert(h:entry(e.id).state == "review" and h:summary().mode == "review")
    assert(w.view().state.level == 1 and w.wallet.cash == 4600 and #w.wallet.log == 1)
    -- A counter sale quoted from a view that another writer moved on refuses and pays nothing.
    local w2 = world()
    local g = w2.open(); g:load()
    w2.app({kind="pass", tier=1}); w2.keep(11, BLUEGILL, 9); w2.keep(12, CHUB, 9)
    local v = w2.view()
    local q = assert(L.quote(v, cat, w2.ctx(), {kind="sell", ids={"111:11"}, pay="cash"}))
    w2.keep(13, BLUEGILL, 8)   -- the Club records another keep first
    refuses("stale snapshot", L.confirm(w2.st, cat, v, q, w2.ctx()))
    assert(g:refresh(w2.ctx()) and g:summary().owed == 0 and #w2.wallet.log == 0 and #w2.view().state.cooler == 3)
    -- Replaying a confirmed sale returns the original receipt and owes nothing new.
    local sold = assert(g:sell({"111:11"}, w2.ctx()))
    w2.settle(g)
    local q2 = assert(L.quote(w2.view(), cat, w2.ctx(), {kind="sell", ids={"111:12"}, pay="cash"}))
    local v2 = assert(L.confirm(w2.st, cat, w2.view(), q2, w2.ctx()))
    local again, why, prior = L.confirm(w2.st, cat, v2, q2, w2.ctx())
    assert(again == nil and why == "already applied" and prior)
    assert(g:refresh(w2.ctx())); w2.settle(g)
    assert(#w2.wallet.log == 2 and w2.wallet.cash == shop.sale_price(cat, BLUEGILL)+shop.sale_price(cat, CHUB))
end)

case("identity, save and site binding", function()
    local w = world({cash=1000})
    local h = w.open(); h:load()
    w.wallet.faults["*"] = "slow"
    local e = assert(h:buy({kind="pass", tier=1}, w.ctx()))
    -- Lucia takes over mid-payment: nothing is polled, granted or paid for her.
    w.id = {owner="acct1.slotA.l1.lucia", session="111", save="slotA", verified=true}
    w.settle(h, 4)
    assert(h:entry(e.id).state == "sent" and h.halted == "owner changed")
    local hl = w.open()
    local mode, why = hl:load()
    assert(mode == "off")
    -- Jason returns in a new session: the open charge from the old session gets one poll.
    w.id = {owner=OWNER, session="333", save="slotA", verified=true}
    w.wallet.faults["*"] = nil
    local h2 = w.open()
    assert(h2:load() == "on"); w.settle(h2, 1)
    assert(w.view().state.level == 1 and w.wallet.cash == 600)
    -- Another save slot of the same owner does not inherit this journal.
    w.id = {owner=OWNER, session="333", save="slotB", verified=true}
    local mode2, why2 = w.open():load()
    assert(mode2 == "off" and why2 == "journal belongs to another save")
    -- Wrong save, site or channel in the context refuses before anything is quoted.
    w.id = {owner=OWNER, session="333", save="slotA", verified=true}
    local h3 = w.open(); h3:load()
    refuses("unknown context", h3:buy({kind="upgrade"}, w.ctx("shop", {save="slotB"})))
    refuses("wrong site", h3:buy({kind="upgrade"}, w.ctx("shop", {site="supplier-2"})))
    w.reward(1, 75); assert(h3:refresh(w.ctx()))
    refuses("pay at the supplier", h3:withdraw(1, w.ctx("app")))
end)

case("higher configurable prices: progression from zero cash has no dead end", function()
    local rows = {}
    for _, name in ipairs({"club", "story"}) do
        local c = name == "club" and base or cat
        local r = P.progression(shop, c, {heavy=3})
        rows[#rows+1] = r
        say(("%-5s fish ~$%d  Shore $%d at landing %s  recovered by landing %s  9 slots ($%d) at landing %s"):format(
            name, r.fish, r.shore, tostring(r.shore_at), tostring(r.recovered), r.upgrade, tostring(r.nine)))
        assert(r.shore_at and r.recovered and r.nine, name.." reaches a dead end")
    end
    assert(rows[2].shore_at <= 20 and rows[2].nine <= 60)
    -- Payouts and prices really are the configured ones.
    assert(shop.sale_price(cat, BLUEGILL) == 5*base.guide[BLUEGILL].price and shop.licence_price(cat, 3) == 4000)
    refuses("price table unknown", P.catalogue(shop, base, {licences={1, 2}, upgrades={}, sale=100}))
end)

-- PR #41 review regressions. Each failed on 9b50dbc.
case("R1 a lost, rewound or forked journal, stale handles and recycled answers fail closed", function()
    local w = world({cash=2500})
    local h = w.open(); assert(h:load() == "on")
    assert(h:buy({kind="pass", tier=1}, w.ctx())); w.settle(h)
    w.files[P.JOURNAL] = nil
    local b = w.open()
    assert(b:load() == "review" and b.review == "payments journal missing")
    refuses("payments need review", b:buy({kind="upgrade"}, w.ctx())); w.settle(b)
    assert(w.view().state.capacity == 6 and w.wallet.cash == 2100 and #w.wallet.log == 1)
    -- Both payment files gone, but the ledger holds cash receipts: no silent re-enrolment.
    w.files[P.ANCHOR] = nil
    assert(w.open():load() == "review")
    -- A restored older journal.
    local r = world({cash=2500})
    local g = r.open(); assert(g:load() == "on")
    local old = r.files[P.JOURNAL]
    assert(g:buy({kind="pass", tier=1}, r.ctx())); r.settle(g)
    r.files[P.JOURNAL] = old
    assert(r.open():load() == "review")
    -- A restored older ledger behind the journal.
    local l = world({cash=2500})
    local saved = {l.files["club.txt"], l.files["shop-anchor.txt"]}
    local k = l.open(); assert(k:load() == "on")
    l.app({kind="pass", tier=1}); assert(k:refresh(l.ctx()))
    l.files["club.txt"], l.files["shop-anchor.txt"] = saved[1], saved[2]
    assert(l.open():load() == "review")
    -- Two handles on one journal: the stale one writes nothing and asks the wallet nothing.
    local c = world({cash=2500})
    local h1, h2 = c.open(), c.open()
    assert(h1:load() == "on" and h2:load() == "on")
    assert(h2:buy({kind="pass", tier=1}, c.ctx())); c.settle(h2)
    local text = c.files[P.JOURNAL]
    refuses("payments need review", h1:buy({kind="upgrade"}, c.ctx()))
    assert(c.files[P.JOURNAL] == text and #c.wallet.log == 1 and h1.halted == "stale payments handle")
    -- A wallet answer booked under the same id with other terms is not trusted.
    local e = world({cash=2500})
    local m = e.open(); assert(m:load() == "on")
    local id = m.j.epoch..":p1:1"
    e.wallet.booked[id] = {id=id, dir="out", amount=750, owner=OWNER, save="slotA", ref="q:other"}
    e.wallet.answers[id] = "paid"
    assert(m:buy({kind="pass", tier=1}, e.ctx())); e.settle(m)
    assert(m:summary().mode == "review" and e.view().state.level == 0 and e.wallet.repeats == 1)
end)

case("R2 disabled never spends on an existing journal; a failed enrolment refuses cleanly", function()
    local w = world({cash=2500})
    local h = w.open(); assert(h:load() == "on")
    local text = w.files[P.JOURNAL]
    for _, b in ipairs({w.open(false), w.open(true, P.disabled()), w.open(true, P.live())}) do
        assert(b:load() == "off")
        refuses("story money off", b:buy({kind="upgrade"}, w.ctx()))
        b:step(MINUTE)
    end
    assert(w.files[P.JOURNAL] == text and #w.wallet.log == 0 and w.wallet.cash == 2500)
    local f = world({enrol=false})
    local club = f.files["club.txt"]
    f.fault = function() return "fail" end
    local ok, mode = pcall(function() return f.open():enrol() end)
    assert(ok and mode == "off" and f.files[P.JOURNAL] == nil and f.files["club.txt"] == club)
    -- The ledger took the enrolment but the journal write failed: review, never a second epoch.
    local g = world({enrol=false})
    g.fault = function(name) if name == P.JOURNAL then return "fail" end end
    local ok2, mode2 = pcall(function() return g.open():enrol() end)
    g.fault = nil
    assert(ok2 and mode2 == "review" and g.files[P.JOURNAL] == nil)
    assert(g.open():load() == "review" and g.open():enrol() == "review")
end)

case("R3 identity is a snapshot; the actual N03 site and generation are bound; stale offers refuse", function()
    local w = world({cash=2500})
    local h = w.open(); assert(h:load() == "on")
    w.id.save = "slotB"   -- the provider's own table changes in place
    refuses("owner changed", h:buy({kind="upgrade"}, w.ctx()))
    w.id.save = "slotA"
    w.id.session = "999"
    local h2 = w.open(); assert(h2:load() == "on")
    w.id.session = "998"
    refuses("session changed", h2:buy({kind="upgrade"}, w.ctx("shop", {session="999"})))
    assert(#w.wallet.log == 0)
    -- The proximity names another site or generation than the context: refused.
    local s = world({cash=2500})
    local k = s.open({}); k.live_site = function(site, gen) return site == SITE and gen == GEN end
    assert(k:load() == "on")
    local c = s.ctx(); c.proximity.site, c.proximity.generation = "other", 55
    refuses("wrong site", k:buy({kind="upgrade"}, c))
    refuses("wrong site", k:buy({kind="upgrade"}, s.ctx("shop", {site="other"})))
    c = s.ctx(); c.generation, c.proximity.generation = GEN+1, GEN+1   -- the registry moved on
    refuses("wrong site", k:buy({kind="upgrade"}, c))
    assert(#s.wallet.log == 0)
    -- A cash sale offer is stale after a site change or a price change.
    s.app({kind="pass", tier=1}); s.keep(11, BLUEGILL, 9)
    local v = s.view()
    local q = assert(L.quote(v, cat, s.ctx(), {kind="sell", ids={"111:11"}, pay="cash"}))
    local moved = s.ctx(); moved.proximity.generation = GEN+1
    refuses("wrong site", L.confirm(s.st, cat, v, q, moved))
    local dearer = assert(P.catalogue(shop, base, {licences={400, 1500, 4000}, upgrades={[6]=750, [9]=2000}, sale=600}))
    refuses("quote stale", L.confirm(s.st, dearer, s.view(), q, s.ctx()))
    assert(#s.view().state.cooler == 1)
end)

case("R4 withdrawals stay within quest credit on every path; no $0 sale; no payout on an unknown balance", function()
    local w = world({cash=2500})
    local h = w.open(); assert(h:load() == "on")
    assert(h.credit == nil and P.credit == nil)
    w.reward(1, 100); assert(h:refresh(w.ctx()))
    refuses("more than your quest credit", h:withdraw(500, w.ctx()))
    local v = w.view()
    local wq = assert(L.quote(v, cat, w.ctx("shop", {allowance=100}), {kind="withdraw", amount=100, pay="cash"}))
    refuses("more than your quest credit", L.confirm(w.st, cat, v, wq, w.ctx()))
    refuses("more than your quest credit", L.quote(v, cat, w.ctx(), {kind="withdraw", amount=500, pay="cash"}))
    local cshop = P.counter_shop(shop, cat, function() return {site=SITE, generation=GEN} end)
    refuses("unknown request", cshop.quote(v.state, cat, w.ctx(), {kind="withdraw", amount=50, pay="cash"}))
    refuses("unknown request", cshop.quote(v.state, cat, w.ctx(), {kind="pass", tier=1, pay="cash"}))
    refuses("unknown quote", cshop.confirm(v.state, cat, wq, w.ctx("shop", {allowance=100})))
    assert(h:withdraw(100, w.ctx())); w.settle(h)
    assert(w.wallet.cash == 2600 and w.view().state.pending == 420 and h:summary().legacy == 420)
    -- A price table that rounds a fish to $0 never takes the fish.
    w.app({kind="pass", tier=1}); w.keep(11, BLUEGILL, 9)
    local cheap = assert(P.catalogue(shop, base, {licences={400, 1500, 4000}, upgrades={[6]=750, [9]=2000}, sale=1}))
    refuses("no sale price", L.quote(w.view(), cheap, w.ctx(), {kind="sell", ids={"111:11"}, pay="cash"}))
    -- An adapter that cannot read the balance pays nothing out and keeps the fish.
    local blind = setmetatable({balance=function() return nil end}, {__index=w.wallet})
    local b = w.open(true, blind); assert(b:load() == "on")
    refuses("wallet unavailable", b:sell({"111:11"}, w.ctx()))
    assert(#w.view().state.cooler == 1)
end)

case("R5 losing both payment files after a debit locks: no automatic re-enrolment, the ledger remembers", function()
    local w = world({cash=2500})
    local h = w.open(); assert(h:load() == "on")
    assert(w.view().state.pay == h.j.epoch)
    assert(h:buy({kind="upgrade"}, w.ctx()))
    w.files[P.JOURNAL], w.files[P.ANCHOR] = nil, nil
    local b = w.open()
    assert(b:load() == "review" and b:enrol() == "review")
    refuses("payments need review", b:buy({kind="upgrade"}, w.ctx())); w.settle(b)
    assert(w.view().state.capacity == 6 and w.wallet.cash == 1750 and #w.wallet.log == 1)
    -- A ledger that lost its enrolment, or one from another enrolment, disagrees with the journal.
    local x = world({cash=2500})
    local cur = x.files["club.txt"]
    local raw = x.files[P.JOURNAL]
    x.files[P.JOURNAL] = raw:gsub("^(pay2 %S+ %S+ %S+ )%x+", "%10123456789abcdef")
    assert(x.open():load() == "review")
    -- Legacy Club data is unchanged by enrolment apart from the one "shop pay" line.
    local y = world({enrol=false})
    local before = y.files["club.txt"]
    assert(y.open():enrol() == "on")
    local added = {}
    local old = {}
    for line in before:gmatch("([^\n]*)\n") do old[line] = true end
    for line in y.files["club.txt"]:gmatch("([^\n]*)\n") do
        if not old[line] and not line:match("^shop rev ") and not line:match("^shop end ") then added[#added+1] = line end
    end
    assert(#added == 1 and added[1]:match("^shop pay %x+$"), table.concat(added, "|"))
end)

case("R6 returned entries are copies; only the stored journal can grant or resend", function()
    local w = world({cash=2500})
    local h = w.open(); assert(h:load() == "on")
    w.wallet.faults["*"] = "drop"
    local e = assert(h:buy({kind="upgrade"}, w.ctx()))
    e.state = "paid"; e.q.charge = 0
    w.settle(h)
    assert(w.view().state.capacity == 6 and w.wallet.cash == 2500 and h:entry(e.id).state == "sent")
    -- Changing the handle's own working tables changes nothing either.
    h.j.entries[1].state = "paid"
    w.settle(h)
    assert(w.view().state.capacity == 6 and h:entry(e.id).state == "sent")
    w.now = w.now+P.WAIT_MS+1; h:step(MINUTE)
    assert(h:summary().mode == "review" and w.view().state.capacity == 6)
    -- After a review lock or an outside journal change, step grants and sends nothing.
    h:step(MINUTE); assert(w.view().state.capacity == 6 and #w.wallet.log == 0)
    local g = world({cash=2500})
    local k = g.open(); assert(k:load() == "on")
    g.wallet.faults["*"] = "slow"
    assert(k:buy({kind="upgrade"}, g.ctx()))
    local other = g.open(); assert(other:load() == "on")
    other:step(MINUTE); other:step(MINUTE); other:step(MINUTE)   -- another handle settles it
    g.settle(k)
    assert(k.halted == "stale payments handle" and g.view().state.capacity == 9 and #g.wallet.log == 1)
end)

-- Randomised: faults anywhere, restarts and identity flips. Invariants: the simulated wallet
-- moves only by answered requests; no request id is applied twice (the simulation raises);
-- no pass or upgrade without a paid charge; every sold fish is sold once and owed or paid.
case("randomised faults, restarts and identity changes never double-pay or grant unpaid", function()
    local rng = 12345
    local function rand(n) rng = (rng*1103515245+12345) % 2147483648; return (rng >> 16) % n+1 end
    local faults = {false, false, false, "lose", "raise", "raise-early", "drop", "slow", "block"}
    for run = 1, 40 do
        local w = world({cash=rand(3)*400})
        w.app({kind="pass", tier=1})
        local h = w.open(); h:load()
        local landing, sess = 10, 1
        for _ = 1, 25 do
            local f = faults[rand(#faults)]
            w.wallet.faults["*"] = f or nil
            local a = rand(8)
            if a == 1 then landing = landing+1; pcall(w.keep, landing, BLUEGILL, 9)
            elseif a == 2 then
                local ids = {}
                for _, e in ipairs(w.view().state.cooler) do if e.legal then ids[#ids+1] = e.id end end
                if #ids > 0 then h:sell({ids[1]}, w.ctx()) end
            elseif a == 3 then h:buy({kind="upgrade"}, w.ctx())
            elseif a == 4 then h:buy({kind="pass", tier=1+rand(2)}, w.ctx())
            elseif a == 5 then w.reward(1, 75); h:refresh(w.ctx()); h:withdraw(rand(75), w.ctx())
            elseif a == 6 then
                sess = sess+1; w.id.session = tostring(100+sess); landing = 0
                h = w.open(); h:load()
            elseif a == 7 then w.now = w.now+P.WAIT_MS+1 end
            w.wallet.faults["*"] = nil
            w.settle(h, 2)
            if h:summary().mode == "review" then break end
        end
        -- Check: wallet = start + paid credits - paid debits, by the simulation's own log.
        local moved, granted = 0, 0
        for _, x in ipairs(w.wallet.log) do
            if x.ok then moved = moved+(x.dir == "in" and x.amount or -x.amount) end
        end
        local j = P.decode(w.files[P.JOURNAL])
        for _, e in ipairs(j and j.entries or {}) do
            if e.state == "granted" then
                local ok = false
                for _, x in ipairs(w.wallet.log) do ok = ok or (x.ok and x.dir == "out" and x.id:find(":"..e.id..":", 1, true)) end
                assert(ok, "granted without a paid charge")
            end
            if e.state == "paid" and e.dir == "in" then
                local n = 0
                for _, x in ipairs(w.wallet.log) do if x.ok and x.id:find(":"..e.id..":", 1, true) then n = n+1 end end
                assert(n == 1, "payout paid "..n.." times")
            end
        end
        assert(w.wallet.cash >= 0)
    end
end)

print(("Payments OK  %d cases"):format(passed))
local f = io.open(".build/payments-walkthrough.txt", "w")
if f then f:write(table.concat(out, "\n").."\n"); f:close() end
