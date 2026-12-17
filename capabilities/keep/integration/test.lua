-- E01c regression suite: the merged authority, shop, ledger and counter on a temporary Club
-- folder through keepsale.lua. Native messages are encoded with the merged authority codec;
-- native.cpp covers the real C++ controller. All evidence here is synthetic.
-- Usage (from the repository root): lua5.4 capabilities/keep/integration/test.lua <tmp> [bridge output]
local base, bridgeOut = assert(arg[1], "temporary folder"), arg[2]
local W = dofile("capabilities/keep/integration/world.lua")
local S = "4242"

local passed = 0
local function case(name, fn) fn(); passed = passed+1; io.write("ok  ", name, "\n") end

local function world(total, pending, extra)
    local w = W.new{base=base}
    W.seed(w, total or 12, pending or 200, extra)
    return w, W.adapter(w)
end
local nonce = 0
local function nat(a, kind, seq, screen, arg, player, n)
    if not n then nonce = nonce+1 end
    local line = a.K.encodeRequest(kind, a.session, seq, screen or 1, player or "11.22", n or nonce, arg or "-")
    local ack = a:request(line)
    return ack and a.K.parseAck(ack), line
end
local function status(ack) return ack and (ack.status.." "..ack.reason) or "none" end
local function club(w) return w.files.read("club.txt") end
local function buyPass(w, a, tier)
    local v = W.counter(w, a, {"pass:"..(tier or 1), "confirm"})
    assert(v.screen == "result" and v.info[1]:find("Pass bought"), a:counterText(v))
end
local function keepNative(w, a, seq, key, oz)
    a:landed(seq, key, oz)
    assert(status(nat(a, "OPEN", seq, seq)) == "ready -")
    assert(status(nat(a, "CONFIRM", seq, seq)) == "confirmed -")
    W.stowed(w, seq, key, oz)
    return nat(a, "STOWED", seq, seq)
end
local function ids(s) local t = {} for _, e in ipairs(s.cooler) do t[#t+1] = e.id end return table.concat(t, ",") end

case("walkthrough: locked, pass at counter, native keep, phone and counter agree, sale, reload", function()
    local w, a = world()
    a:landed(1, W.BLUEGILL, 12)
    local before = club(w)
    assert(status(nat(a, "OPEN", 1, 1)) == "locked licence-1")
    assert(a:phone().offer.reason == "licence-1")
    assert(club(w) == before)
    buyPass(w, a)
    assert(status(nat(a, "OPEN", 1, 1)) == "ready -")
    assert(a:phone().offer.reason == "stow-unverified")
    assert(status(nat(a, "CONFIRM", 1, 1)) == "confirmed -")
    assert(a:phone().offer.reason == "busy")
    W.stowed(w, 1, W.BLUEGILL, 12)
    assert(status(nat(a, "STOWED", 1, 1)) == "committed -")
    -- Phone and counter read the same entry and balance from the one ledger.
    local p = a:phone()
    local v = W.counter(w, a, {})
    local row
    for _, r in ipairs(v.rows) do if r.id == "fish:"..S..":1" then row = r end end
    assert(#p.cooler == 1 and p.cooler[1].id == S..":1" and row and row.enabled, a:counterText(v))
    assert(p.balance == 125 and v.info[1] == "Club credit   $125")
    v = W.counter(w, a, {"fish:"..S..":1", "sell", "confirm"})
    assert(v.screen == "result" and v.info[1]:find("Sold 1 fish") and v.info[2] == "Receipt r:"..S..":2", a:counterText(v))
    p = a:phone()
    assert(p.balance == 135 and #p.cooler == 0 and p.receipts[2]:find("sell %+10 %-0"))
    -- Reload in the same session and a restart in a new one read the same ledger.
    local text = club(w)
    local b = W.adapter(w, "g2")
    assert(b:phone().balance == 135 and club(w) == text)
    w.session = "4243"
    local c = W.adapter(w, "g3")
    assert(c:phone().balance == 135 and #c:phone().cooler == 0 and c.view.state.past[1] == S)
end)

case("eligibility reasons are visible on the native prompt and the phone", function()
    local w, a = world(30, 600)
    local function both(seq, key, want)
        a:landed(seq, key, 20)
        local ack = nat(a, "OPEN", seq, seq)
        local phone = a:phone().offer.reason
        assert(status(ack) == "locked "..want and phone == want, status(ack).." / "..tostring(phone))
        assert(a:describe(want) ~= want)
    end
    both(1, W.BLUEGILL, "licence-1")
    buyPass(w, a)
    both(2, W.PICKEREL, "licence-2")
    w.minute = W.MINUTE+7*1440
    both(3, W.BLUEGILL, "pass-expired")
    w.minute = nil
    both(4, W.BLUEGILL, "no-clock")
    w.minute = W.MINUTE+10
    w.area = "unknown"
    both(5, W.BLUEGILL, "area-unknown")
    w.area = false
    both(6, W.BLUEGILL, "area-closed")
    w.area = true
    a:landed(7, W.BLUEGILL, 20)
    assert(a:phone().offer.reason == "stow-unverified")
    assert(a:describe("stow-unverified") == "Stow not verified")
    -- Six keeps fill the cooler; the next landing is locked full on both.
    for seq = 8, 13 do assert(status(keepNative(w, a, seq, W.BLUEGILL, 20)) == "committed -") end
    both(14, W.BLUEGILL, "full")
    assert(a:describe("full") == "Cooler full" and a:describe("pass-expired"):find("expired"))
end)

case("missing stow evidence: the confirmed keep is quarantined and the cooler is unchanged", function()
    local w, a = world()
    buyPass(w, a)
    a:landed(1, W.BLUEGILL, 12)
    nat(a, "OPEN", 1, 1); nat(a, "CONFIRM", 1, 1)
    local before = club(w)
    assert(status(nat(a, "STOWED", 1, 1)) == "quarantined stow-unverified")
    W.stowed(w, 1, W.BLUEGILL, 13)   -- evidence for a different weight is not this fish
    assert(status(nat(a, "STOWED", 1, 1)) == "quarantined stow-unverified")
    assert(club(w) == before and #a.auth.review == 1)
    -- The phone cannot keep it either.
    W.stowed(w, 1, W.BLUEGILL, 12)
    assert(a:phone().offer.reason == "quarantined")
end)

case("B release: final, phone refused, ledger byte-identical", function()
    local w, a = world()
    buyPass(w, a)
    a:landed(1, W.BLUEGILL, 12)
    W.stowed(w, 1, W.BLUEGILL, 12)
    local before = club(w)
    assert(status(nat(a, "OPEN", 1, 1)) == "ready -")
    local t = a:phone().offer.ticket
    assert(status(nat(a, "CANCEL", 1, 1, "release")) == "cancelled -")
    local ok, why = a:phoneKeep(t)
    assert(not ok and why == "released" and club(w) == before)
    assert(status(nat(a, "OPEN", 1, 1)) == "denied released")
end)

case("screen changes: another screen is refused, an exit leaves the phone available", function()
    local w, a = world()
    buyPass(w, a)
    a:landed(1, W.BLUEGILL, 12)
    W.stowed(w, 1, W.BLUEGILL, 12)
    assert(status(nat(a, "OPEN", 1, 1)) == "ready -")
    assert(status(nat(a, "CONFIRM", 1, 2)) == "denied wrong-screen")
    assert(status(nat(a, "OPEN", 1, 1, "-", "33.44")) == "denied wrong-player")
    assert(status(nat(a, "CANCEL", 1, 1, "exit")) == "cancelled -")
    assert(status(nat(a, "OPEN", 1, 2)) == "denied wrong-screen")
    local p = a:phone()
    assert(p.offer.enabled and a:phoneKeep(p.offer.ticket))
    assert(ids(a:state()) == S..":1")
end)

case("mission fish and unknown mission stay vanilla; the phone refuses both", function()
    local w, a = world()
    buyPass(w, a)
    W.stowed(w, 1, W.BLUEGILL, 12)
    a:landed(1, W.BLUEGILL, 12)
    w.mission = true
    local before = club(w)
    assert(status(nat(a, "OPEN", 1, 1)) == "vanilla mission" and a:phone().offer.reason == "mission")
    w.mission = "unknown"
    assert(status(nat(a, "OPEN", 1, 1)) == "vanilla mission-unknown" and a:phone().offer.reason == "mission-unknown")
    -- A ticket shown before the mission started does not keep it.
    w.mission = false
    local t = a:phone().offer.ticket
    w.mission = true
    local ok, why = a:phoneKeep(t)
    assert(not ok and why == "mission" and club(w) == before)
    -- The counter closes during a mission.
    local v = W.counter(w, a, {})
    assert(v.screen == "closed")
end)

case("mission evidence is per landing on the native path", function()
    local w, a = world()
    buyPass(w, a)
    local base = w.evidence.mission
    w.evidence.mission = function(seq) if seq == 1 then return true end return base(seq) end
    a:landed(1, W.BLUEGILL, 12)
    assert(status(nat(a, "OPEN", 1, 1)) == "vanilla mission")
    a:landed(2, W.BLUEGILL, 14)
    assert(status(nat(a, "OPEN", 2, 2)) == "ready -")
end)

case("competing phone actions: one keep per landing whichever side acts", function()
    local w, a = world()
    buyPass(w, a)
    a:landed(1, W.BLUEGILL, 12)
    W.stowed(w, 1, W.BLUEGILL, 12)
    -- Native confirmed: the phone is busy.
    nat(a, "OPEN", 1, 1)
    local t = a:phone().offer.ticket
    nat(a, "CONFIRM", 1, 1)
    assert(t and a:phone().offer.reason == "busy")
    local ok, why = a:phoneKeep(t)
    assert(not ok and why == "busy")
    assert(status(nat(a, "STOWED", 1, 1)) == "committed -")
    ok, why = a:phoneKeep(t)
    assert(not ok and why == "kept")
    -- Phone first: native gets "kept", a second press and an old ticket refuse.
    a:landed(2, W.BLUEGILL, 14)
    W.stowed(w, 2, W.BLUEGILL, 14)
    assert(status(nat(a, "OPEN", 2, 2)) == "ready -")
    local p = a:phone()
    assert(a:phoneKeep(p.offer.ticket))
    assert(status(nat(a, "CONFIRM", 2, 2)) == "denied kept")
    ok, why = a:phoneKeep(p.offer.ticket)
    assert(not ok and why == "kept")
    a:landed(3, W.BLUEGILL, 15)
    ok, why = a:phoneKeep(p.offer.ticket)
    assert(not ok and why == "kept")
    ok, why = a:phoneKeep("forged-ticket")
    assert(not ok and why == "no-ticket")
    -- A ticket from landing 3 is stale once landing 4 arrives.
    W.stowed(w, 3, W.BLUEGILL, 15)
    local t3 = a:phone().offer.ticket
    a:landed(4, W.BLUEGILL, 16)
    ok, why = a:phoneKeep(t3)
    assert(not ok and why == "stale-landing")
    assert(ids(a:state()) == S..":1,"..S..":2")
end)

case("a keep under an open counter offer drops the offer; nothing is sold twice", function()
    local w, a = world()
    buyPass(w, a)
    assert(status(keepNative(w, a, 1, W.BLUEGILL, 12)) == "committed -")
    local v = W.counter(w, a, {"fish:"..S..":1", "sell"})
    assert(v.screen == "confirm")
    a:landed(2, W.BLUEGILL, 14)
    W.stowed(w, 2, W.BLUEGILL, 14)
    assert(a:phoneKeep(a:phone().offer.ticket))
    w.ms = w.ms+400
    v = a:counter(W.host(w), {{key="pick", id="confirm"}})
    assert(v.screen == "list" and v.notice and v.notice:find("changed"), a:counterText(v))
    assert(#a:state().receipts == 1 and #a:state().cooler == 2)
end)

case("missed acknowledgements: retries answer the same, commit once", function()
    local w, a = world()
    buyPass(w, a)
    a:landed(1, W.BLUEGILL, 12)
    W.stowed(w, 1, W.BLUEGILL, 12)
    local first = nat(a, "OPEN", 1, 1)
    local again = nat(a, "OPEN", 1, 1, nil, nil, nonce)
    assert(status(first) == "ready -" and status(again) == "ready -")
    nat(a, "CONFIRM", 1, 1)
    local writes = w.writes
    local ack, line = nat(a, "STOWED", 1, 1)
    assert(status(ack) == "committed -" and w.writes == writes+2)
    for _ = 1, 3 do assert(a.K.parseAck(a:request(line)).status == "committed") end
    assert(w.writes == writes+2 and #a:state().cooler == 1)
    -- The ledger write lands but its answer is lost: readback commits it exactly once.
    a:landed(2, W.BLUEGILL, 14)
    nat(a, "OPEN", 2, 2); nat(a, "CONFIRM", 2, 2)
    W.stowed(w, 2, W.BLUEGILL, 14)
    w.fault = function(name) if name == "club.txt" then w.fault = nil return "lost" end end
    assert(status(nat(a, "STOWED", 2, 2)) == "committed -")
    assert(ids(a:state()) == S..":1,"..S..":2")
end)

case("stale stow: after the confirmation deadline it is review, never inventory", function()
    local w, a = world()
    buyPass(w, a)
    a:landed(1, W.BLUEGILL, 12)
    nat(a, "OPEN", 1, 1); nat(a, "CONFIRM", 1, 1)
    W.stowed(w, 1, W.BLUEGILL, 12)
    w.ms = w.ms+30001
    local before = club(w)
    assert(status(nat(a, "STOWED", 1, 1)) == "quarantined no-outcome")
    assert(club(w) == before and a.auth.review[1].reason == "no-outcome")
    -- A late UNSURE and a STOWED for a landing that was never confirmed are review too.
    a:landed(2, W.BLUEGILL, 14)
    W.stowed(w, 2, W.BLUEGILL, 14)
    assert(status(nat(a, "STOWED", 2, 2)) == "quarantined no-grant" and club(w) == before)
end)

case("owner changes: vanilla before confirmation, quarantine after, counter closed", function()
    local w, a = world()
    buyPass(w, a)
    a:landed(1, W.BLUEGILL, 12)
    W.stowed(w, 1, W.BLUEGILL, 12)
    nat(a, "OPEN", 1, 1)
    w.owner = W.OTHER
    local before = club(w)
    assert(status(nat(a, "CONFIRM", 1, 1)) == "vanilla owner-unknown")
    assert(a:phone().offer.reason == "owner-unknown")
    assert(W.counter(w, a, {}).screen == "closed")
    w.owner = W.OWNER
    nat(a, "OPEN", 1, 1); nat(a, "CONFIRM", 1, 1)
    w.owner = W.OTHER
    assert(status(nat(a, "STOWED", 1, 1)) == "quarantined owner-changed")
    w.owner = nil
    assert(W.adapter(w, "g9"):phone().blocked == "owner unknown")
    w.owner = W.OWNER
    assert(club(w) == before)
    -- Another owner's ledger load is refused outright.
    w.owner = W.OTHER
    assert(W.adapter(w, "g10"):phone().blocked == "wrong owner")
end)

case("session changes: old requests ignored, landings restart, guard is per session", function()
    local w, a = world()
    buyPass(w, a)
    assert(status(keepNative(w, a, 1, W.BLUEGILL, 12)) == "committed -")
    local _, oldLine = nat(a, "OPEN", 1, 1)
    w.session = "5000"
    local b = W.adapter(w, "g2", oldLine)
    assert(b:request(oldLine) == nil)
    assert(b.view.state.session == "5000" and b.view.state.guard == 0)
    assert(status(keepNative(w, b, 1, W.BLUEGILL, 12)) == "committed -")
    assert(ids(b:state()) == S..":1,5000:1")
    -- Back to the closed session: the ledger refuses it.
    w.session = S
    assert(W.adapter(w, "g3"):phone().blocked == "session already closed")
end)

case("Lua reload in the same session: reservations lost, request on disk ignored", function()
    local w, a = world()
    buyPass(w, a)
    a:landed(1, W.BLUEGILL, 12)
    nat(a, "OPEN", 1, 1)
    local _, line = nat(a, "CONFIRM", 1, 1)
    a:restartLua("g2", line)
    assert(a:request(line) == nil)
    W.stowed(w, 1, W.BLUEGILL, 12)
    assert(status(nat(a, "STOWED", 1, 1)) == "quarantined no-grant")
    assert(#a:state().cooler == 0)
end)

case("full inventory: holds count, a sale frees a slot", function()
    local w, a = world(30, 600)
    buyPass(w, a)
    for seq = 1, 5 do keepNative(w, a, seq, W.BLUEGILL, 10+seq) end
    a:landed(6, W.BLUEGILL, 20)
    assert(status(nat(a, "OPEN", 6, 6)) == "ready -")
    -- The sixth slot is held by landing 6; a phone check on it still passes (its own hold).
    a:landed(7, W.BLUEGILL, 21)   -- supersedes the unconfirmed hold
    nat(a, "OPEN", 7, 7)
    nat(a, "CONFIRM", 7, 7)
    W.stowed(w, 7, W.BLUEGILL, 21)
    assert(status(nat(a, "STOWED", 7, 7)) == "committed -")
    a:landed(8, W.BLUEGILL, 22)
    assert(status(nat(a, "OPEN", 8, 8)) == "locked full")
    local v = W.counter(w, a, {"fish:"..S..":1", "sell", "confirm"})
    assert(v.screen == "result", a:counterText(v))
    assert(status(nat(a, "OPEN", 8, 8)) == "ready -")
end)

case("failures across restarts: failed, torn and lost writes", function()
    local w, a = world()
    buyPass(w, a)
    a:landed(1, W.BLUEGILL, 12)
    nat(a, "OPEN", 1, 1); nat(a, "CONFIRM", 1, 1)
    W.stowed(w, 1, W.BLUEGILL, 12)
    -- Failed write: no answer, nothing stored, the same message later commits once.
    w.fault = function(name) if name == "club.txt" then return "fail" end end
    local before = club(w)
    local ack, line = nat(a, "STOWED", 1, 1)
    assert(ack == nil and club(w) == before and a.auth.landings[1].state == "confirmed")
    w.fault = nil
    assert(a.K.parseAck(a:request(line)).status == "committed" and #a:state().cooler == 1)
    -- Torn write: the ledger locks, every path shows review, and a restart stays in review.
    a:landed(2, W.BLUEGILL, 14)
    nat(a, "OPEN", 2, 2); nat(a, "CONFIRM", 2, 2)
    W.stowed(w, 2, W.BLUEGILL, 14)
    w.fault = function(name) if name == "club.txt" then return "torn" end end
    assert(nat(a, "STOWED", 2, 2) == nil)
    w.fault = nil
    a:landed(3, W.BLUEGILL, 15)
    assert(status(nat(a, "OPEN", 3, 3)) == "locked ledger-review")
    assert(a:phone().blocked and W.counter(w, a, {}).screen == "closed")
    w.ms = w.ms+30001
    assert(status(nat(a, "STOWED", 2, 2)) == "quarantined no-outcome")
    w.session = "4300"
    assert(W.adapter(w, "g2"):phone().blocked)
end)

case("counter sale with a lost write answer settles from the ledger, credit once", function()
    local w, a = world()
    buyPass(w, a)
    keepNative(w, a, 1, W.BLUEGILL, 12)
    local v = W.counter(w, a, {"fish:"..S..":1", "sell"})
    w.fault = function(name) if name == "club.txt" then w.fault = nil return "lost" end end
    w.ms = w.ms+400
    v = a:counter(W.host(w), {{key="pick", id="confirm"}})
    for _ = 1, 3 do w.ms = w.ms+100; v = a:counter(W.host(w), {}) end
    assert(v.screen == "result" and v.info[1]:find("Sold 1 fish"), a:counterText(v))
    assert(a:state().pending == 135 and #a:state().cooler == 0)
    local b = W.adapter(w, "g2")
    assert(b:phone().balance == 135)
end)

case("legacy simulated keeps stay unsellable next to a verified keep", function()
    local w, a = world(12, 200, "capacity 6\nkept 7EFE132328B8A025 12 1\n")
    buyPass(w, a)
    keepNative(w, a, 1, W.BLUEGILL, 12)
    local v = W.counter(w, a, {})
    local legacy, fresh
    for _, r in ipairs(v.rows) do
        if r.id == "fish:legacy:"..S..":1" then legacy = r end
        if r.id == "fish:"..S..":1" then fresh = r end
    end
    assert(legacy and not legacy.enabled and fresh and fresh.enabled, a:counterText(v))
    assert(a:phone().cooler[1].label:find("not sellable"))
end)

case("confirmed holds count against capacity", function()
    local w, a = world(30, 600)
    buyPass(w, a)
    for seq = 1, 5 do keepNative(w, a, seq, W.BLUEGILL, 10+seq) end
    a:landed(6, W.BLUEGILL, 20)
    nat(a, "OPEN", 6, 6); nat(a, "CONFIRM", 6, 6)
    a:landed(7, W.BLUEGILL, 21)   -- landing 6 is confirmed and keeps its slot
    assert(status(nat(a, "OPEN", 7, 7)) == "locked full" and a:phone().offer.reason == "full")
    W.stowed(w, 6, W.BLUEGILL, 20)
    assert(status(nat(a, "STOWED", 6, 6)) == "committed -" and #a:state().cooler == 6)
end)

case("the phone press rechecks every gate after the ticket was shown", function()
    local w, a = world()
    buyPass(w, a)
    a:landed(1, W.BLUEGILL, 12)
    W.stowed(w, 1, W.BLUEGILL, 12)
    local before = club(w)
    local t = a:phone().offer.ticket
    w.mission = "unknown"
    local ok, why = a:phoneKeep(t)
    assert(not ok and why == "mission-unknown")
    w.mission = false
    w.stows[1] = nil
    ok, why = a:phoneKeep(t)
    assert(not ok and why == "stow-unverified")
    w.area = "unknown"
    W.stowed(w, 1, W.BLUEGILL, 12)
    ok, why = a:phoneKeep(t)
    assert(not ok and why == "area-unknown" and club(w) == before)
    w.area = true
    assert(a:phoneKeep(t) and #a:state().cooler == 1)
end)

case("counter commits recheck base, owner, mission, eligibility and distance", function()
    local w, a = world()
    buyPass(w, a)
    keepNative(w, a, 1, W.BLUEGILL, 12)
    local shop, s = a.shop, a:state()
    local function effect()
        local ctx = {owner=s.owner, session=s.session, tick=w.ms, minute=w.minute, channel="shop",
            proximity={supplier=shop.supplier.id, session=s.session, tick=w.ms, metres=1, verified=true}}
        local q = assert(shop.quote(s, w.cat, ctx, {kind="sell", ids={S..":1"}}))
        local n, rec = assert(shop.confirm(s, w.cat, q, ctx))
        return {kind="commit", token=1, base=shop.encode(s), quote=q, state=n, receipt=rec}
    end
    local before = club(w)
    local e = effect()
    local bad = {}
    for k, v in pairs(e) do bad[k] = v end
    bad.base = bad.base.."x"
    assert(select(2, a:counterCommit(bad, W.host(w))) == true and club(w) == before)
    w.mission = true
    assert(a:counterCommit(e, W.host(w)) == nil and club(w) == before)
    w.mission = false
    assert(a:counterCommit(e, W.host(w, {eligible=false})) == nil and club(w) == before)
    local far = W.host(w, {position={x=W.COUNTER.x+6, y=W.COUNTER.y, z=W.COUNTER.z, verified=true}})
    assert(a:counterCommit(e, far) == nil and club(w) == before)
    w.owner = W.OTHER
    assert(a:counterCommit(e, W.host(w)) == nil and club(w) == before)
    w.owner = W.OWNER
    local stored = a:counterCommit(e, W.host(w))
    assert(stored and stored.pending == 135 and #stored.cooler == 0)
end)

case("a pending wallet claim locks every keep with its reason", function()
    local w = W.new{base=base}
    W.seed(w, 12, 200, "member 1 "..(W.MINUTE+5000).." 0 0 -\n", "claim 4242 1 200 5000 100")
    local a = W.adapter(w)
    local before = club(w)
    a:landed(1, W.BLUEGILL, 12)
    W.stowed(w, 1, W.BLUEGILL, 12)
    assert(status(nat(a, "OPEN", 1, 1)) == "locked claim-pending")
    assert(a:phone().offer.reason == "claim-pending" and club(w) == before)
end)

-- Conservation under random play ----------------------------------------------------------
case("random play: credit and inventory conservation over 30 seeds", function()
    local keys = {W.BLUEGILL, W.BLUEGILL, W.BASS, "A7CF530F0F0C474F"}
    local totals = {keeps=0, sales=0, refused=0, quarantined=0, restarts=0}
    for seed = 1, 30 do
        math.randomseed(seed)
        local w, a = world(40, 900)
        local start = 900
        local seenReceipts, added, sold = {}, {}, {}
        local credit, debit = 0, 0
        local function observe()
            local v = W.ledger(w)
            if not v or v.locked then return end
            local s = v.state
            for _, r in ipairs(s.receipts) do
                if not seenReceipts[r.id] then
                    seenReceipts[r.id] = true
                    credit, debit = credit+r.credit, debit+r.debit
                    if r.kind == "sell" then for _, id in ipairs(r.items) do assert(not sold[id]); sold[id] = true end end
                end
            end
            assert(s.pending == start+credit-debit, "credit not conserved, seed "..seed)
            local here = {}
            for _, e in ipairs(s.cooler) do
                assert(not here[e.id] and not sold[e.id], "duplicate or resold "..e.id)
                here[e.id] = true
                if not added[e.id] then added[e.id] = true; totals.keeps = totals.keeps+1 end
            end
            for id in pairs(added) do assert(here[id] or sold[id], "fish vanished "..id) end
        end
        buyPass(w, a)
        observe()
        local seq, screen = 0, 0
        for _ = 1, 120 do
            local r = math.random(100)
            w.ms = w.ms+math.random(0, 4000)
            w.fault = nil
            if math.random(12) == 1 then
                local mode = ({"fail", "lost"})[math.random(2)]
                w.fault = function(name) if name == "club.txt" then return mode end end
            end
            w.mission = math.random(20) == 1 and "unknown" or false
            if r <= 25 then
                seq = seq+1
                a:landed(seq, keys[math.random(#keys)], math.random(8, 60))
            elseif r <= 55 and seq > 0 then
                screen = screen+1
                local rec = a.auth.landings[seq]
                nat(a, "OPEN", seq, screen)
                if math.random(3) > 1 then nat(a, "CONFIRM", seq, screen) end
                if rec and math.random(4) > 1 then W.stowed(w, seq, rec.key, rec.oz + (math.random(8) == 1 and 1 or 0)) end
                local pick = math.random(4)
                if pick == 1 then nat(a, "CANCEL", seq, screen, "release")
                elseif pick <= 3 then
                    local ack = nat(a, "STOWED", seq, screen)
                    if ack and ack.status == "quarantined" then totals.quarantined = totals.quarantined+1 end
                end
            elseif r <= 70 and seq > 0 then
                local rec = a.auth.landings[seq]
                if rec and math.random(2) == 1 then W.stowed(w, seq, rec.key, rec.oz) end
                local o = a:phone().offer
                local ok = o.ticket and a:phoneKeep(o.ticket)
                if not ok then totals.refused = totals.refused+1 end
            elseif r <= 88 then
                w.fault = nil
                local s = a:state()
                local pick = {}
                for _, e in ipairs(s and s.cooler or {}) do if e.legal and math.random(2) == 1 then pick[#pick+1] = "fish:"..e.id end end
                if #pick > 0 then
                    pick[#pick+1] = "sell"; pick[#pick+1] = "confirm"
                    local v = W.counter(w, a, pick)
                    if v.screen == "result" and v.info[1]:find("Sold") then totals.sales = totals.sales+1 end
                    w.ms = w.ms+400
                    a:counter(W.host(w), {{key="back", down=true}, {key="back", down=false}})
                end
            elseif r <= 94 then
                a:restartLua("r"..math.random(1000000))
            else
                w.fault = nil
                w.session = tostring(5000+seed*1000+seq+math.random(999))
                a = W.adapter(w, "s"..seq)
                seq, screen = 0, 0
                totals.restarts = totals.restarts+1
            end
            observe()
            -- Nothing the authority quarantined or released is in the cooler.
            for s2, rec in pairs(a.auth.landings) do
                if rec.state == "quarantined" or rec.state == "released" then
                    local st = a:state()
                    for _, e in ipairs(st and st.cooler or {}) do assert(e.id ~= a.session..":"..s2, "review fish stored") end
                end
            end
        end
    end
    io.write(("    keeps %d, counter sales %d, phone refusals %d, quarantined %d, session restarts %d\n"):format(
        totals.keeps, totals.sales, totals.refused, totals.quarantined, totals.restarts))
    assert(totals.keeps > 50 and totals.sales > 20 and totals.quarantined > 5 and totals.restarts > 10)
end)

-- E01b replay ---------------------------------------------------------------------------------
case("E01b fixtures: synthetic positives never become stow evidence", function()
    if not bridgeOut then io.write("    (bridge output not given, skipped)\n") return end
    local f = assert(io.open(bridgeOut)); local text = f:read("a"); f:close()
    local B = dofile("capabilities/keep/integration/evidence.lua")
    local rows = B.parse(text)
    local positives, releases = 0, 0
    for _, r in ipairs(rows) do
        if r.verdict == "stow-signal" then positives = positives+1; assert(r.origin == "synthetic" and r.fixture == "synthetic-stow") end
        if r.verdict == "release" then releases = releases+1 end
    end
    assert(positives == 1 and releases >= 3, "positives "..positives.." releases "..releases)
    -- Feed every fixture row as the stow provider: nothing is accepted, nothing is written.
    local w, a = world()
    buyPass(w, a)
    for _, r in ipairs(rows) do
        local seq = 1000+_
        a:landed(seq, W.BLUEGILL, 12)
        w.stows[seq] = B.stow(r, {session=w.session, landing=seq, key=W.BLUEGILL, oz=12})
        assert(w.stows[seq] == nil or w.stows[seq].verified ~= true)
        nat(a, "OPEN", seq, seq); nat(a, "CONFIRM", seq, seq)
        local ack = nat(a, "STOWED", seq, seq)
        assert(ack.status == "quarantined", r.fixture)
    end
    assert(#a:state().cooler == 0)
    io.write("    "..#rows.." replayed screens, 1 synthetic stow-signal isolated\n")
end)

io.write(passed, " E01c cases passed\n")
