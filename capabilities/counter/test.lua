-- E02c tests. Run from the repository root: lua5.4 capabilities/counter/test.lua
-- Drives the real controller with synthetic inputs against the merged E02a shop.lua.
package.path = "capabilities/counter/?.lua;"..package.path
local H = require("harness")
local shop, counter, cat = H.shop, H.counter, H.cat
local A, B, DOWN, USE, NIL = H.A, H.B, H.DOWN, H.USE, H.NIL
local PRESS, RELEASE = {{key="accept", down=true}}, {{key="accept", down=false}}

local passed = 0
local function case(name, fn) fn(); passed = passed+1; io.write("ok  ", name, "\n") end

local function new() return counter.new{shop=shop, catalogue=cat, counter=H.COUNTER} end
-- A player at the counter with a clock that only moves forward.
local function session(state)
    local t = {host=H.host(state or H.state()), c=new(), tick=100000}
    function t:frame(inputs, extra, dt)
        self.tick = self.tick+(dt or 500)
        self.env = H.env(self.host, self.tick, extra)
        self.view, self.effects = self.c:step(self.env, inputs or {})
        return self.view, self.effects
    end
    function t:open() self:frame(USE); assert(self.view.screen == "list", counter.text(self.view)) end
    function t:focus(id)
        for _ = 1, 20 do
            if self.view.focus == id then return end
            self:frame(DOWN)
        end
        error("no row "..id.."\n"..counter.text(self.view))
    end
    function t:row(id)
        for _, r in ipairs(self.view.rows) do if r.id == id then return r end end
    end
    -- Select fish ids, then open the sale offer.
    function t:offer(ids)
        for _, id in ipairs(ids) do self:focus("fish:"..id); self:frame(A) end
        self:focus("sell"); self:frame(A)
        assert(self.view.screen == "confirm", counter.text(self.view))
    end
    -- A fresh press on the confirm screen. Returns the commit effect, if any.
    function t:confirm(extra)
        self:frame(A, extra)
        return self.effects[1]
    end
    -- Store a commit the way the host would and acknowledge it.
    function t:commit(e, fail)
        local stored = self.host:apply(e, fail)
        assert(self.c:acknowledge(e.token, stored))
        self:frame()
        return stored
    end
    return t
end
local function has(view, text) return counter.text(view):find(text, 1, true) ~= nil end
local function ids(s)
    local out = {}
    for _, f in ipairs(s.cooler) do out[#out+1] = f.id end
    return table.concat(out, ",")
end

case("closed counter: prompt only at the counter, no marker needed", function()
    local t = session()
    t:frame({}, {metres=30})
    assert(t.view.screen == "closed" and t.view.prompt == nil)
    t:frame(USE, {metres=30})
    assert(t.view.screen == "closed", "use far away does nothing")
    t:frame({}, {metres=3.9})
    assert(t.view.prompt == "Use the Club counter")
    t:frame({}, {mission=true})
    assert(t.view.prompt == "Not during a mission")
    t:frame({}, {mission=true, metres=30})
    assert(t.view.prompt == nil, "blocked reasons are not shown across the map")
    t:frame({}, {position=NIL})
    assert(t.view.prompt == nil)
    t:frame(USE)
    assert(t.view.screen == "list")
end)

case("list shows credit, pass, shortfalls, capacity, upgrade and each legal fish", function()
    local t = session(); t:open()
    local text = counter.text(t.view)
    for _, want in ipairs({"Club credit   $180", "Pass   Shore   2d 2h left", "Cooler   4 of 6   XP 260",
        "Buy Shore pass   $75   7 days   (Held)", "Buy Coastal pass   $200   7 days   ($20 short)",
        "Buy Offshore pass   $450   7 days   (240 XP short)", "Cooler to 9 slots   $100",
        "[Illicit] Redfin Pickerel   1 lb 4 oz   older 1   (Not bought here)",
        "[ ] Bluegill   12 oz   catch 12   $10", "[ ] Bluegill   12 oz   catch 13   $10",
        "[ ] Largemouth Bass   2 lb 8 oz   catch 14   $14", "Sell 0 fish   $0   (Select fish to sell)",
        "Leave counter", "A   Select      B   Close"}) do
        assert(text:find(want, 1, true), want.."\n"..text)
    end
    assert(t:row("upgrade").enabled and not t:row("pass:2").enabled)
    assert(t:row("fish:111:12") and t:row("fish:111:13"), "identical fish keep separate stable rows")
    -- Disabled rows explain themselves and never open an offer. Illicit fish cannot be selected.
    t:focus("pass:3"); t:frame(A)
    assert(t.view.screen == "list" and t.view.notice == "240 XP short")
    t:focus("fish:legacy:111:1"); t:frame(A)
    assert(t.view.notice == "Not bought here" and not t:row("fish:legacy:111:1").selected)
    t:focus("sell"); t:frame(A)
    assert(t.view.screen == "list" and t.view.notice == "Select fish to sell")
end)

case("sell one of two identical fish: success only after the host acknowledges", function()
    local t = session(); t:open()
    local before = shop.encode(t.host.state)
    for _, id in ipairs({"111:13", "111:14"}) do t:focus("fish:"..id); t:frame(A) end
    t:focus("sell")
    t:frame(PRESS)
    assert(t.view.screen == "confirm")
    assert(has(t.view, "Sell 2 fish for $24") and has(t.view, "Club credit   $180 -> $204"))
    assert(has(t.view, "Bluegill   12 oz   $10") and has(t.view, "Largemouth Bass   2 lb 8 oz   $14"))
    -- The A that opened the offer is still held: its repeats never confirm, however long.
    for _ = 1, 4 do t:frame(PRESS) end
    assert(#t.effects == 0)
    t:frame(RELEASE)
    assert(shop.encode(t.host.state) == before, "an offer changes nothing")
    local e = t:confirm()
    assert(e and e.kind == "commit" and e.receipt.kind == "sell")
    assert(t.view.screen == "pending" and has(t.view, "Saving...") and not has(t.view, "Sold"))
    assert(shop.encode(t.host.state) == before, "the controller never writes the ledger")
    for _ = 1, 3 do t:frame(A); assert(#t.effects == 0, "no second submission while saving") end
    t:frame({}, {metres=30})
    assert(t.view.screen == "pending", "walking off does not hide an outstanding commit")
    t:commit(e)
    assert(t.view.screen == "result" and has(t.view, "Sold 2 fish   +$24") and has(t.view, "Receipt "..e.receipt.id))
    assert(t.host.commits == 1 and t.host.state.pending == 204)
    assert(ids(t.host.state) == "legacy:111:1,111:12", "the other identical fish stays")
    t:frame(A)
    assert(t.view.screen == "list" and has(t.view, "Club credit   $204") and has(t.view, "Sell 0 fish"))
    assert(has(t.view, "Bluegill   12 oz   catch 12") and not has(t.view, "catch 13"))
end)

case("cancel and Back never consume a fish or credit", function()
    local t = session(); t:open()
    local before = shop.encode(t.host.state)
    t:offer({"111:12"})
    t:frame(B)
    assert(t.view.screen == "list" and t.view.notice == "Cancelled. Nothing changed")
    assert(t:row("fish:111:12").selected, "the selection survives a cancel")
    t:focus("sell"); t:frame(A)
    t:frame({{key="pick", id="cancel"}})
    assert(t.view.screen == "list")
    t:focus("leave"); t:frame(A)
    assert(t.view.screen == "closed" and t.view.notice == "Counter closed")
    t:open()
    assert(not t:row("fish:111:12").selected, "leaving clears the selection")
    t:frame(B)
    assert(t.view.screen == "closed")
    assert(shop.encode(t.host.state) == before and t.host.commits == 0)
end)

case("walking away before confirmation drops the offer, confirmation rechecks proximity", function()
    local t = session(); t:open()
    local before = shop.encode(t.host.state)
    t:offer({"111:12"})
    assert(t:confirm({metres=4.01}) == nil)
    assert(t.view.screen == "closed" and t.view.notice == "You walked away. Nothing was sold or bought")
    t:frame(A)
    assert(t.view.screen == "closed", "back in range the counter must be opened again")
    t:open(); t:offer({"111:12"})
    local p = {x=H.COUNTER.x, y=H.COUNTER.y, z=H.COUNTER.z, verified=false}
    assert(t:confirm({position=p}) == nil and t.view.screen == "closed")
    -- Even with a mis-bound wider radius the shop refuses a confirm from 6 m.
    t:open(); t.c.radius = 10
    t:offer({"111:12"})
    assert(t:confirm({metres=6}) == nil)
    assert(t.view.screen == "list" and t.view.notice == "Step up to the counter", counter.text(t.view))
    assert(shop.encode(t.host.state) == before and t.host.commits == 0)
end)

case("clock faults: backwards or missing tick, unknown and rewound game clock", function()
    local t = session(); t:open()
    t:frame({}, nil, -1000)
    assert(t.view.screen == "closed" and t.view.notice == "Clock fault")
    t:frame(USE, nil, 500)
    assert(t.view.screen == "closed", "still behind the last good tick")
    t:frame({}, nil, 2000)
    t:open()
    t:frame({}, {tick=NIL})
    assert(t.view.screen == "closed")
    t:open()
    t:frame({}, {minute=NIL})
    assert(has(t.view, "Pass   Shore   time unknown"))
    assert(has(t.view, "Buy Coastal pass   $200   7 days   (Game clock unavailable. Try again shortly)"))
    assert(t:row("upgrade").enabled, "sales and upgrades do not need the game clock")
    local rich = H.state(); rich.pending = 400
    t = session(rich); t:open()
    t:focus("pass:2"); t:frame(A)
    assert(t.view.screen == "confirm")
    t:frame({}, {minute=H.MINUTE-60})
    assert(t.view.screen == "list" and t.view.notice == "Game clock changed. Check the offer again")
    t:focus("pass:2"); t:frame(A)
    t:frame(A, {minute=NIL})
    assert(t.view.screen == "list" and #t.effects == 0)
    assert(t.host.commits == 0)
end)

case("unknown or changed ownership closes the counter", function()
    local t = session()
    t:frame(USE, {owner=NIL})
    assert(t.view.screen == "closed" and t.view.prompt == "Shop unavailable: save owner unknown")
    t:frame(USE, {owner="slot-other"}); assert(t.view.screen == "closed")
    t:frame(USE, {session="222"}); assert(t.view.screen == "closed")
    t:open(); t:focus("upgrade"); t:frame(A)
    assert(t.view.screen == "confirm")
    t:frame(A, {owner="slot-other"})
    assert(t.view.screen == "closed" and #t.effects == 0 and t.host.commits == 0)
    local broken = H.state(); broken.pending = -1
    t = session(broken)
    t:frame(USE)
    assert(t.view.screen == "closed", "a malformed ledger never opens")
end)

case("mission transitions and eligibility close an open offer", function()
    local t = session(); t:open(); t:focus("upgrade"); t:frame(A)
    t:frame(A, {mission=true})
    assert(t.view.screen == "closed" and t.view.notice == "Not during a mission. Nothing was sold or bought")
    t:frame(USE, {mission=true}); assert(t.view.screen == "closed")
    t:frame(USE, {mission=NIL}); assert(t.view.prompt == "Mission state unknown" and t.view.screen == "closed")
    t:frame(USE, {eligible=false, why="Get out of the vehicle"})
    assert(t.view.prompt == "Get out of the vehicle" and t.view.screen == "closed")
    t:frame(USE, {eligible=NIL}); assert(t.view.screen == "closed")
    t:frame({}, {mission=false})
    assert(t.view.screen == "closed", "the counter does not reopen by itself")
    assert(t.host.commits == 0)
end)

case("a competing app purchase stales the offer and the late commit", function()
    local rich = H.state(); rich.pending = 400
    local t = session(rich); t:open()
    t:offer({"111:12"})
    t.host:app({kind="upgrade"}, t.tick)     -- the phone buys the upgrade on the same ledger
    t:frame()
    assert(t.view.screen == "list" and t.view.notice == "Your Club credit or cooler changed. Check the new offer")
    assert(has(t.view, "Club credit   $300") and has(t.view, "Cooler   4 of 9"))
    -- The race the controller cannot see: the app commits after the sale was proposed.
    t:focus("sell"); t:frame(A)
    local e = assert(t:confirm())
    t.host:app({kind="pass", tier=2}, t.tick)
    t:commit(e)
    assert(t.view.screen == "result" and has(t.view, "Not saved. Nothing changed"))
    assert(t.host.commits == 0 and t.host.state.pending == 100 and ids(t.host.state):find("111:12", 1, true))
    t:frame(A)
    assert(t.view.screen == "list" and t:row("fish:111:12").selected, "the player can sell again\n"..counter.text(t.view))
end)

case("a pending wallet claim blocks every purchase and sale", function()
    local s = H.state(); s.claim = "claim 111 1 180 1000 99000"
    local t = session(s); t:open()
    assert(has(t.view, "Wallet claim pending"))
    for _, id in ipairs({"pass:2", "upgrade"}) do
        assert(not t:row(id).enabled and t:row(id).reason == "Finish the wallet claim in ViceMenu first", id)
    end
    t:focus("fish:111:12"); t:frame(A)
    assert(t:row("fish:111:12").selected, "selection still works")
    assert(not t:row("sell").enabled and t:row("sell").reason == "Finish the wallet claim in ViceMenu first")
    t:focus("sell"); t:frame(A)
    assert(t.view.screen == "list" and #t.effects == 0)
    -- A claim that starts while an offer is open makes it stale.
    t = session(); t:open(); t:offer({"111:12"})
    local claimed = H.state(); claimed.claim = "claim 111 1 180 1000 99000"
    t.host.state = claimed
    assert(t:confirm() == nil and t.view.screen == "list")
    assert(t.host.commits == 0)
end)

case("duplicate submissions: stray, late and repeated acknowledgements, lost acknowledgement", function()
    local t = session(); t:open(); t:offer({"111:12"})
    local e = assert(t:confirm())
    assert(not t.c:acknowledge(e.token+1, t.host.state), "a foreign token is ignored")
    assert(t.view.screen == "pending")
    local stored = t.host:apply(e)
    assert(t.c:acknowledge(e.token, stored))
    assert(not t.c:acknowledge(e.token, stored), "a second acknowledgement is ignored")
    assert(t.host:apply(e) == nil, "the host refuses the same commit twice")
    assert(t.host.commits == 1)
    -- The host saves but reports a failure. The next frame shows the stored ledger's truth.
    t:frame(A)
    t:offer({"111:14"})
    local e2 = assert(t:confirm())
    assert(t.host:apply(e2))
    assert(t.c:acknowledge(e2.token, nil))
    assert(t.c.result.text == "Not saved. Nothing changed")
    t:frame()
    assert(has(t.view, "Sold 1 fish   +$14") and has(t.view, "Receipt "..e2.receipt.id))
    t:frame(A)
    assert(t:row("fish:111:14") == nil and has(t.view, "Sell 0 fish"), "the fish cannot be sold twice")
    assert(t.host.commits == 2 and t.host.state.pending == 180+10+14)
    -- A real failure stays a failure.
    t:offer({"111:13"})
    local e3 = assert(t:confirm())
    t:commit(e3, true)
    t:frame()
    assert(has(t.view, "Not saved. Nothing changed") and t.host.commits == 2)
end)

case("an acknowledgement must carry exactly the proposed ledger", function()
    local t = session(); t:open(); t:offer({"111:12"})
    local e = assert(t:confirm())
    local other = H.state(); other.pending = 999
    assert(t.c:acknowledge(e.token, other))
    t:frame()
    assert(has(t.view, "Not saved. Nothing changed"), "a different ledger is not success")
    t = session(); t:open(); t:offer({"111:12"})
    e = assert(t:confirm())
    local noReceipt = shop.decode(shop.encode(e.state), cat)
    noReceipt.receipts = {}
    assert(t.c:acknowledge(e.token, noReceipt))
    t:frame()
    assert(has(t.view, "Not saved. Nothing changed"), "the receipt must be in the stored ledger")
end)

case("pass and upgrade at the counter go through the same shop rules", function()
    local rich = H.state(); rich.pending = 400
    local t = session(rich); t:open()
    t:focus("pass:2"); t:frame(A)
    assert(has(t.view, "Buy Coastal pass for $200   7 game days") and has(t.view, "$400 -> $200"))
    local e = assert(t:confirm())
    assert(e.receipt.kind == "pass")
    t:commit(e)
    assert(has(t.view, "Pass bought   -$200"))
    t:frame(A)
    assert(has(t.view, "Pass   Coastal   7d 0h left") and t:row("pass:2").reason == "Held")
    assert(t.view.focus == "pass:2", "focus stays on the row by id after the rebuild")
    t:focus("upgrade"); t:frame(A)
    e = assert(t:confirm())
    t:commit(e)
    assert(has(t.view, "Cooler upgraded   -$100"))
    t:frame(A)
    assert(has(t.view, "Cooler   4 of 9") and has(t.view, "Cooler to 12 slots   $200   ($100 short)"))
    assert(t.host.commits == 2 and t.host.state.pending == 100)
end)

case("menu binding: picks select rows, confirm waits for its delay", function()
    local t = session(); t:open()
    t:frame({{key="pick", id="fish:111:12"}})
    assert(t:row("fish:111:12").selected)
    t:frame({{key="pick", id="nope"}})
    assert(t.view.screen == "list")
    t:frame({{key="pick", id="sell"}}, nil, 1)
    assert(t.view.screen == "confirm")
    -- A double activation in the same or next frame cannot confirm.
    t:frame({{key="pick", id="confirm"}, {key="pick", id="confirm"}}, nil, counter.CONFIRM_DELAY_MS-1)
    assert(t.view.screen == "confirm" and #t.effects == 0)
    t:frame({{key="pick", id="confirm"}}, nil, 1)
    assert(t.view.screen == "pending" and #t.effects == 1)
end)

case("the controller never changes the state it is given", function()
    local t = session(); t:open()
    local s = t.host.state
    local text = shop.encode(s)
    t:offer({"111:12", "111:13"})
    t:confirm()
    assert(shop.encode(s) == text and t.host.state == s)
end)

case("seeded random play keeps one ledger and sells each fish once", function()
    local keys = {"up", "down", "down", "down", "accept", "accept", "accept", "back", "use", "use"}
    local kinds = {sell=0, pass=0, upgrade=0}
    for seed = 1, 40 do
        math.randomseed(seed)
        local rich = H.state(); rich.pending = 500
        local t = session(rich)
        local start, credits, debits, app, sold = 500, 0, 0, 0, {}
        local open = {}
        for _ = 1, 300 do
            local inputs = {}
            local k = keys[math.random(#keys)]
            local rows = t.view and t.view.rows or {}
            if #rows > 0 and math.random() < 0.3 then
                inputs = {{key="pick", id=rows[math.random(#rows)].id}}
            elseif math.random() < 0.8 then inputs = {{key=k, down=true}, {key=k, down=false}}
            else inputs = {{key=k, down=true}} end
            local extra = {}
            local r = math.random()
            if r < 0.04 then extra.metres = 4.5
            elseif r < 0.06 then extra.mission = true
            elseif r < 0.07 then extra.minute = NIL
            elseif r < 0.08 then extra.owner = NIL end
            if math.random() < 0.03 then
                local was = t.host.state.pending
                pcall(t.host.app, t.host, {kind="upgrade"}, t.tick)
                app = app+was-t.host.state.pending
            end
            local before = shop.encode(t.host.state)
            t:frame(inputs, extra, math.random(1, 700))
            assert(shop.encode(t.host.state) == before, "step never writes the ledger")
            for _, e in ipairs(t.effects) do open[#open+1] = e end
            -- The host answers some commits now, some later, some never.
            if #open > 0 and math.random() < 0.7 then
                local e = table.remove(open, 1)
                local stored = t.host:apply(e, math.random() < 0.2)
                if stored then
                    local r2 = e.receipt
                    kinds[r2.kind] = kinds[r2.kind]+1
                    credits, debits = credits+r2.credit, debits+r2.debit
                    for _, id in ipairs(r2.items) do
                        assert(not sold[id], "fish sold twice"); sold[id] = true
                    end
                end
                t.c:acknowledge(e.token, stored)
            end
            for _, f in ipairs(t.host.state.cooler) do assert(not sold[f.id]) end
        end
        assert(t.host.state.pending == start+credits-debits-app, "one ledger, every change has a receipt")
    end
    io.write("    random play committed ", kinds.sell, " sales, ", kinds.pass, " passes, ", kinds.upgrade, " upgrades\n")
    assert(kinds.sell > 0 and kinds.pass > 0 and kinds.upgrade > 0, "random play reached every kind")
end)

io.write(passed, " counter cases passed\n")
