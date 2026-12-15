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
    assert(t.c.screen == "pending", "a refusal alone settles nothing")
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

case("review 1: a commit stored without any answer settles from the ledger", function()
    -- Stored, never acknowledged: the next frame's ledger proves it, however late.
    local t = session(); t:open(); t:offer({"111:12"})
    local e = assert(t:confirm())
    t.host:apply(e)
    t:frame(nil, nil, 90000)
    assert(t.view.screen == "result" and has(t.view, "Sold 1 fish   +$10") and has(t.view, "Receipt "..e.receipt.id))
    assert(not t.c:acknowledge(e.token, t.host.state), "a late answer after settling is ignored")
    t:frame(A)
    assert(t:row("fish:111:12") == nil and t:row("sell").reason == "Select fish to sell")
    -- Neither stored nor answered: "Saving..." is bounded and becomes "not confirmed".
    t = session(); t:open(); t:offer({"111:12"})
    e = assert(t:confirm())
    t:frame(nil, nil, counter.PENDING_MS-1000)
    assert(t.view.screen == "pending")
    t:frame(nil, nil, 1000)
    assert(t.view.screen == "result" and t.c.result.ok == nil and has(t.view, counter.UNKNOWN))
    assert(has(t.view, "Receipt "..e.receipt.id.." not found yet") and not has(t.view, "Sold"))
    -- No blind retry: every frame stays quiet, and no new commit can be made until it settles.
    t:frame(A)
    assert(t.view.screen == "list" and has(t.view, counter.WAITING))
    for _, id in ipairs({"pass:2", "upgrade", "sell"}) do assert(t:row(id).reason == counter.WAITING, id) end
    t:focus("fish:111:13"); t:frame(A); t:focus("sell"); t:frame(A)
    assert(t.view.screen == "list" and t.view.notice == counter.WAITING)
    for _ = 1, 40 do t:frame(A, nil, 5000); assert(#t.effects == 0) end
    -- The host stores it after all: the counter says so and the fish leaves the list.
    t.host:apply(e)
    t:frame()
    assert(t.view.notice == "Earlier save confirmed: Sold 1 fish   +$10", counter.text(t.view))
    assert(t:row("fish:111:12") == nil and not has(t.view, counter.WAITING) and t:row("upgrade").enabled)
    assert(t.host.commits == 1)
    -- Not confirmed, then a definite refusal with the ledger still at its base: failure.
    t = session(); t:open(); t:offer({"111:12"})
    e = assert(t:confirm())
    t:frame(nil, nil, counter.PENDING_MS)
    assert(t.c.result.ok == nil)
    assert(t.c:acknowledge(e.token, nil))
    assert(not t.c:acknowledge(e.token, t.host:apply(e) and t.host.state), "one answer per commit")
    t.host.state = H.state()
    t:frame()
    assert(t.view.screen == "result" and has(t.view, counter.FAILED) and t.c.pending == nil)
    -- Not confirmed, then the phone takes the receipt number: failure, and it can never land.
    t = session(); t:open(); t:offer({"111:12"})
    e = assert(t:confirm())
    t:frame(nil, nil, counter.PENDING_MS)
    t:frame(A)
    t.host:app({kind="upgrade"}, t.tick)
    t:frame()
    assert(t.view.notice == "Earlier save failed. "..counter.FAILED and t:row("upgrade").enabled ~= nil)
    assert(t.host:apply(e) == nil and t.host.commits == 0)
    -- An unverified owner never settles it either way.
    t = session(); t:open(); t:offer({"111:12"})
    e = assert(t:confirm())
    t.host:apply(e)
    t:frame({}, {owner=NIL}, counter.PENDING_MS)
    assert(t.view.screen == "closed" and t.view.notice == counter.UNKNOWN and t.c.pending ~= nil)
    t:frame({}, {owner="slot-other"})
    assert(t.c.pending ~= nil and not has(t.view, "Sold"))
    t:frame()
    assert(t.view.notice == "Earlier save confirmed: Sold 1 fish   +$10", counter.text(t.view))
end)

case("review 2: a later revision still proves the sale; definite failure differs from unknown", function()
    local rich = H.state(); rich.pending = 400
    local t = session(rich); t:open(); t:offer({"111:12"})
    local e = assert(t:confirm())
    t.host:apply(e)
    t.host:app({kind="upgrade"}, t.tick+10)
    assert(t.c:acknowledge(e.token, nil))
    t:frame()
    assert(t.view.screen == "result" and has(t.view, "Sold 1 fish   +$10"), counter.text(t.view))
    assert(not has(t.view, counter.FAILED) and t.host.state.pending == 400+10-100)
    -- After a session rollover the receipt is still found under the closed session.
    t = session(); t:open(); t:offer({"111:12"})
    e = assert(t:confirm())
    t.host:apply(e)
    t.host.state = assert(shop.rollover(t.host.state, "222"))
    t:frame({}, {session="222"})
    assert(t.c.result and t.c.result.ok == true, "rollover keeps the proof")
    -- The receipt has scrolled out of a later ledger: unknown, never "Not saved".
    t = session(); t:open(); t:offer({"111:12"})
    e = assert(t:confirm())
    local later = shop.decode(shop.encode(e.state), cat)
    later.receipts, later.serial = {}, later.serial+5
    assert(shop.validate(later, cat))
    t.host.state = later
    assert(t.c:acknowledge(e.token, nil))
    t:frame(nil, nil, counter.PENDING_MS)
    assert(t.c.result.ok == nil and has(t.view, counter.UNKNOWN) and not has(t.view, counter.FAILED))
    -- Refused, ledger still at the base: a definite failure, and the fish can be sold again.
    t = session(); t:open(); t:offer({"111:12"})
    e = assert(t:confirm())
    t:commit(e, true)
    assert(t.c.result.ok == false and has(t.view, counter.FAILED))
    t:frame(A)
    assert(t:row("fish:111:12").selected and t:row("sell").enabled)
end)

case("review 3: success needs the complete receipt and history, never just its id", function()
    -- The ledger in the answer carries a forged receipt with the same id. It validates and its
    -- fingerprint matches, because the fingerprint leaves out receipts and closed sessions.
    local t = session(); t:open(); t:offer({"111:12"})
    local e = assert(t:confirm())
    local forged = shop.decode(shop.encode(e.state), cat)
    forged.receipts[1].items[1], forged.receipts[1].credit = "111:10", 999
    assert(shop.validate(forged, cat) and shop.fingerprint(forged) == shop.fingerprint(e.state))
    assert(t.c:acknowledge(e.token, forged))
    assert(t.c.screen == "pending" and t.c.result == nil, "a forged answer is not success")
    t:frame()
    assert(has(t.view, counter.FAILED) and t.host.commits == 0, "the host's ledger never held it")
    -- The host's own ledger carries the forged receipt: review, not success, not failure.
    t = session(); t:open(); t:offer({"111:12"})
    e = assert(t:confirm())
    t.host.state = forged
    t:frame()
    assert(t.c.result.ok == nil and has(t.view, counter.REVIEW) and not has(t.view, "Sold"))
    assert(t.c.pending ~= nil, "still watched, nothing resent")
    -- Same receipt, rewritten history before it: also review.
    t = session(); t:open(); t:offer({"111:12"})
    e = assert(t:confirm())
    local rewritten = shop.decode(shop.encode(e.state), cat)
    rewritten.past = {"099"}
    assert(shop.validate(rewritten, cat) and shop.fingerprint(rewritten) == shop.fingerprint(e.state))
    assert(t.c:acknowledge(e.token, rewritten))
    t.host.state = rewritten
    t:frame()
    assert(has(t.view, counter.REVIEW))
    -- The host changing the effect tables after the commit cannot change what is shown or proven.
    t = session(); t:open(); t:offer({"111:12", "111:13"})
    e = assert(t:confirm())
    -- shop.confirm puts the same receipt table in the new state, so this edits both.
    e.receipt.credit, e.receipt.items[2] = 999, "111:9"
    assert(e.state.receipts[1] == e.receipt and shop.validate(e.state, cat))
    assert(t.c:acknowledge(e.token, t.host:apply(e)))
    t:frame()
    assert(has(t.view, counter.REVIEW) and not has(t.view, "999"))
    -- The host's compare-and-swap sees receipts and closed sessions too.
    t = session(); t:open(); t:offer({"111:12"})
    e = assert(t:confirm())
    local moved = shop.decode(shop.encode(t.host.state), cat)
    moved.past = {"099"}
    t.host.state = moved
    assert(t.host:apply(e) == nil, "a base with different history is not the base")
end)

case("review 3b: the ledger's history must continue the commit's base", function()
    -- A base with one earlier receipt and one closed session.
    local base = H.state(); base.pending = 400; base.past = {"099"}
    local t = session(base); t:open(); t:offer({"111:13"})
    t:commit(assert(t:confirm()))
    t:frame(A)
    local function attempt(edit, frame)
        local t2 = session(t.host.state); t2:open(); t2:offer({"111:12"})
        local e = assert(t2:confirm())
        local l = shop.decode(shop.encode(e.state), cat)
        edit(l)
        assert(shop.validate(l, cat), "the edited ledger is valid")
        t2.host.state = l
        t2:frame(nil, frame)
        return t2
    end
    local ok = attempt(function() end)
    assert(ok.c.result.ok == true, "the untouched ledger proves the sale")
    local cases = {
        {"missing previous receipt", function(l) table.remove(l.receipts, 1) end},
        {"serial not advanced", function(l) l.serial = l.serial-1 end},
        {"an earlier receipt rewritten", function(l) l.receipts[1].credit = l.receipts[1].credit+1 end},
        {"an extra receipt before it", function(l)
            table.insert(l.receipts, 1, {id="r:099:1", quote="q:099:1", kind="upgrade", credit=0, debit=100, items={}})
        end},
        {"a closed session replaced", function(l) l.past = {"098"} end},
        {"the serial rewound", function(l) l.serial = 0 end},
        {"a rollover that did not close this session", function(l) l.past = {"099", "333"}; l.session = "222"; l.guard = 0
            l.cooler = {l.cooler[1]} end, {session="222"}},
    }
    for _, c in ipairs(cases) do
        local t2 = attempt(c[2], c[3])
        assert(t2.c.result and t2.c.result.ok == nil and has(t2.view, counter.REVIEW), c[1].."\n"..counter.text(t2.view))
    end
end)

case("counter quote commits once through the shared ledger and survives reload", function()
    local L = dofile("capabilities/shop/ledger/ledger.lua")
    local files = {[L.CLUB]="v1 111 10 10 180 2 0 - 0\nNone yet\nidle\nserial 0\n"}
    local db = {read=function(k) return files[k] end,
        replace=function(k, v) files[k] = v; return true end}
    local identity = {owner=H.OWNER, session=H.SESSION, verified=true}
    local v = assert(L.import(db, cat, identity))
    local t = session(v.state)
    t:open(); t:focus("upgrade"); t:frame(A)
    local e = assert(t:confirm())
    assert(e.base == shop.encode(v.state))
    local ctx = t.c:context(t.env, 1.5)
    local saved, receipt = L.confirm(db, cat, v, e.quote, ctx)
    assert(saved and receipt.id == e.receipt.id)
    local loaded = assert(L.load(db, cat, identity))
    assert(loaded.state.capacity == 9 and loaded.state.pending == 80)
    assert(shop.encode(loaded.state) == shop.encode(e.state))
    t.host.state = loaded.state
    t:frame()
    assert(t.c.result.ok == true)
    local replayed, why = L.confirm(db, cat, loaded, e.quote, ctx)
    assert(not replayed and why == "already applied")
    assert(L.load(db, cat, identity).text == loaded.text)
end)

case("review 4: malformed clock, position and host fields never throw or commit", function()
    local t = session(); t:open()
    t:frame(nil, {minute="bad"})
    assert(t.view.screen == "list" and has(t.view, "Pass   Shore   time unknown"))
    local bad = {
        minute={"bad", 1.5, -1, math.huge, 0/0, {}, true, math.maxinteger},
        tick={"bad", 1.5, -1, 0/0, {}, math.maxinteger},
        position={"here", {x="1", y=0, z=0, verified=true}, {x=0/0, y=0, z=0, verified=true},
            {x=H.COUNTER.x, y=H.COUNTER.y, z=H.COUNTER.z, verified="yes"}},
        owner={7, {}, ""}, session={7, {}}, state={"ledger", {}, 7},
        mission={"yes", 0, {}}, eligible={"yes", 1}, why={{}, 7, ("x"):rep(200)},
    }
    local rich = H.state(); rich.pending = 400
    for _, screen in ipairs({"closed", "list", "confirm", "pending", "result"}) do
        for field, values in pairs(bad) do
            for _, v in ipairs(values) do
                t = session(rich)
                if screen ~= "closed" then t:open() else t:frame() end
                if screen == "confirm" then t:focus("pass:2"); t:frame(A) end
                if screen == "pending" or screen == "result" then
                    t:offer({"111:12"}); local e = assert(t:confirm())
                    if screen == "result" then t:commit(e) end
                end
                assert(t.view.screen == screen, screen)
                local ok, err = pcall(t.frame, t, A, {[field]=v})
                assert(ok, screen.." "..field.." "..tostring(v)..": "..tostring(err))
                -- Only a malformed reason, which is dropped, leaves a valid confirm standing.
                assert(#t.effects == 0 or field == "why" and screen == "confirm", screen.." "..field)
                assert(type(counter.text(t.view)) == "string")
                if field == "minute" then assert(not has(t.view, "Pass   Shore   2d")) end
                if field == "tick" then assert(t.view.screen == "closed" or screen == "pending") end
            end
        end
    end
    -- A whole frame or input list of the wrong type.
    t = session(); t:open()
    for _, env in ipairs({false, "frame", 7}) do
        local view, effects = t.c:step(env, 7)
        assert(view.screen == "closed" and #effects == 0)
    end
    t:open()
    t.view, t.effects = t.c:step(H.env(t.host, t.tick+500), 7)
    assert(t.view.screen == "list" and #t.effects == 0)
    -- A reason that is not short text is replaced, never rendered.
    for _, why in ipairs({{}, 7, ("x"):rep(200)}) do
        t:frame({}, {eligible=false, why=why})
        assert(t.view.prompt == "Not available right now", counter.text(t.view))
    end
    -- A pass offer is dropped when the minute turns malformed, and nothing is bought.
    t = session(rich); t:open(); t:focus("pass:2"); t:frame(A)
    t:frame(A, {minute="bad"}, counter.CONFIRM_DELAY_MS)
    assert(t.view.screen == "list" and #t.effects == 0 and t.host.commits == 0)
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
    local outcomes = {ok=0, failed=0, unsure=0}
    for seed = 1, 40 do
        math.randomseed(seed)
        local rich = H.state(); rich.pending = 500
        local t = session(rich)
        local start, credits, debits, app, sold = 500, 0, 0, 0, {}
        local open, late, stored, failed, seen = {}, {}, {}, {}, {}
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
            elseif r < 0.08 then extra.owner = NIL
            elseif r < 0.09 then extra.minute = "bad"
            elseif r < 0.095 then extra.tick = "bad" end
            if math.random() < 0.03 then
                local was = t.host.state.pending
                pcall(t.host.app, t.host, {kind="upgrade"}, t.tick)
                app = app+was-t.host.state.pending
            end
            local before = shop.encode(t.host.state)
            t:frame(inputs, extra, math.random(1, 700))
            assert(shop.encode(t.host.state) == before, "step never writes the ledger")
            for _, e in ipairs(t.effects) do open[#open+1] = e end
            -- Only the controller's one unsettled commit can still land. Every other proposal
            -- the host holds has been ruled out by its compare-and-swap.
            local now = shop.encode(t.host.state)
            for _, q in ipairs({open, late}) do
                for _, e in ipairs(q) do
                    assert(t.c.pending and t.c.pending.token == e.token or e.base ~= now,
                        "a settled commit could still land")
                end
            end
            -- The host answers some commits now, some later without an answer, some with a
            -- forged ledger, some never.
            local function apply(e, fail)
                local ledger = t.host:apply(e, fail)
                if ledger then
                    local r2 = e.receipt
                    stored[e.token] = true
                    kinds[r2.kind] = kinds[r2.kind]+1
                    credits, debits = credits+r2.credit, debits+r2.debit
                    for _, id in ipairs(r2.items) do
                        assert(not sold[id], "fish sold twice"); sold[id] = true
                    end
                end
                return ledger
            end
            if #open > 0 and math.random() < 0.7 then
                local e = table.remove(open, 1)
                local how = math.random()
                if how < 0.6 then t.c:acknowledge(e.token, apply(e, math.random() < 0.2))
                elseif how < 0.75 then apply(e)                       -- stored, never answered
                elseif how < 0.85 then late[#late+1] = e              -- answered much later
                elseif how < 0.92 then                                -- answer forged, ledger true
                    local ledger = apply(e)
                    local forged = ledger and shop.decode(shop.encode(ledger), cat)
                    if forged then forged.receipts[#forged.receipts].credit = 999 end
                    t.c:acknowledge(e.token, forged)
                end                                                   -- else lost for good
            elseif #late > 0 and math.random() < 0.05 then
                local e = table.remove(late, 1)
                t.c:acknowledge(e.token, apply(e, math.random() < 0.3))
            end
            for _, f in ipairs(t.host.state.cooler) do assert(not sold[f.id]) end
            -- What the player is told always matches what the host stored.
            local res = t.c.result
            if t.c.screen == "result" and res and not seen[res] then
                seen[res] = true
                if res.ok == true then outcomes.ok = outcomes.ok+1; assert(stored[res.token], "shown sold, not stored")
                elseif res.ok == false then outcomes.failed = outcomes.failed+1; failed[res.token] = true
                else outcomes.unsure = outcomes.unsure+1 end
            end
            local n = t.view.notice or ""
            if n:find("^Earlier save confirmed") then assert(next(stored)) end
            assert(not n:find("999", 1, true) and not counter.text(t.view):find("+$999", 1, true))
        end
        assert(t.host.state.pending == start+credits-debits-app, "one ledger, every change has a receipt")
        -- A definite failure stays true: that receipt was never stored, before or after.
        for token in pairs(failed) do assert(not stored[token], "shown not saved, but stored") end
    end
    io.write("    random play committed ", kinds.sell, " sales, ", kinds.pass, " passes, ", kinds.upgrade,
        " upgrades; results ", outcomes.ok, " saved, ", outcomes.failed, " not saved, ", outcomes.unsure, " not confirmed\n")
    assert(outcomes.ok > 0 and outcomes.failed > 0 and outcomes.unsure > 0, "random play reached every outcome")
    assert(kinds.sell > 0 and kinds.pass > 0 and kinds.upgrade > 0, "random play reached every kind")
end)

io.write(passed, " counter cases passed\n")
