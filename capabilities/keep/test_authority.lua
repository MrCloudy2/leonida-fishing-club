-- Keep authority tests with synthetic messages. Run from the repository root: lua5.4 capabilities/keep/test_authority.lua
local K = dofile("capabilities/keep/authority.lua")
local SESSION, ME, OTHER = "4242", "11.22", "33.44"

local function world(o)
    o = o or {}
    local w = {now = 1000, cooler = {}, capacity = o.capacity or 6, tier = o.tier == nil and 1 or o.tier,
        owner = o.owner == nil and "jason" or o.owner, mission = o.mission == nil and "free" or o.mission,
        nonce = 0}
    if o.owner == false then w.owner = nil end
    if o.mission == false then w.mission = nil end
    if o.tier == false then w.tier = nil end
    w.config = {
        session = o.session or SESSION, generation = o.gen or "g1",
        now = function() return w.now end,
        tierOf = function(key) return key ~= "FFFF" and 1 or nil end,
        licenceTier = function() return w.tier end,
        capacity = function() return w.capacity end,
        stored = function() return #w.cooler end,
        store = function(e) w.cooler[#w.cooler + 1] = e; return #w.cooler <= w.capacity end,
        owner = function() return w.owner end,
        mission = function() return w.mission end,
        player = function() return ME end,
        baseline = o.baseline,
    }
    w.auth = K.new(w.config)
    function w.msg(kind, seq, opts)
        opts = opts or {}
        if not opts.nonce then w.nonce = w.nonce + 1 end
        local line = K.encodeRequest(kind, opts.session or SESSION, seq, opts.screen or 1, opts.player or ME,
            opts.nonce or w.nonce, opts.arg or "-")
        w.lastLine = line
        return line
    end
    function w.send(kind, seq, opts)
        local ack = w.auth:handle(w.msg(kind, seq, opts))
        if not ack then return nil end
        local a = assert(K.parseAck(ack))
        assert(a.session == SESSION and a.seq == seq and a.gen == w.config.generation)
        return a.status, a.reason, ack
    end
    return w
end

local function eq(a, b, what)
    if a ~= b then error((what or "value") .. ": expected " .. tostring(b) .. ", got " .. tostring(a), 2) end
end

-- Native happy path and duplicate outcomes
do
    local w = world()
    w.auth:landed(7, "AAAA", 20)
    eq(w.send("OPEN", 7), "ready")
    eq(w.send("CONFIRM", 7), "confirmed")
    eq(#w.cooler, 0, "nothing stored on confirmation")
    local s, _, ack = w.send("STOWED", 7)
    eq(s, "committed")
    eq(w.auth:handle(w.lastLine), ack, "duplicate line re-acknowledged")
    eq(w.send("STOWED", 7), "committed", "new nonce, same outcome")
    eq(#w.cooler, 1, "one landing, one item")
    local e = w.cooler[1]
    assert(e.key == "AAAA" and e.oz == 20 and e.legal == true and e.by == "native" and e.landing == SESSION .. ":7")
    print("keep authority: native commit once OK")
end

-- Wrong player, stale, partial, duplicate and reordered messages
do
    local w = world()
    w.auth:landed(7, "AAAA", 20)
    eq(select(2, w.send("OPEN", 7, {player = OTHER})), "wrong-player")
    eq(w.send("OPEN", 7), "ready")
    local s, r = w.send("CONFIRM", 7, {player = OTHER})
    assert(s == "denied" and r == "wrong-player")
    eq(w.auth:status(7), "reserved", "foreign confirm changes nothing")
    eq(w.send("OPEN", 7, {session = "9999"}), nil, "other process session ignored")
    local good = w.msg("CONFIRM", 7)
    for _, bad in ipairs({good:sub(1, -2), good:sub(1, -3) .. "zz", good:gsub(" ", "  ", 1), good .. " x", "",
        good:gsub("CONFIRM", "DELETE"), string.rep("a", 300)}) do
        eq(w.auth:handle(bad), nil, "damaged message")
    end
    local ack = w.auth:handle(good)
    eq(K.parseAck(ack).status, "confirmed")
    eq(w.auth:handle(good), ack, "duplicate")
    eq(w.send("OPEN", 7, {nonce = 1}), nil, "reordered older nonce ignored")
    local same = K.encodeRequest("CANCEL", SESSION, 7, 1, ME, w.nonce, "release")
    eq(w.auth:handle(same), nil, "same nonce, different content ignored")
    eq(w.auth:status(7), "confirmed")
    eq(select(2, w.send("STOWED", 7, {screen = 2})), "wrong-screen", "other screen cannot commit")
    eq(#w.cooler, 0)
    print("keep authority: wrong player, stale, partial, duplicate and reordered OK")
end

-- Two identical fish stay two landings
do
    local w = world()
    w.auth:landed(7, "AAAA", 20)
    eq(w.send("OPEN", 7), "ready")
    eq(w.send("CONFIRM", 7), "confirmed")
    w.auth:landed(8, "AAAA", 20)
    eq(select(2, w.send("OPEN", 7, {screen = 2})), "wrong-screen")
    eq(w.send("STOWED", 7), "committed")
    local ticket = assert(w.auth:phoneTicket(SESSION .. "-900-3"))
    assert(w.auth:phoneKeep(ticket))
    eq(#w.cooler, 2)
    assert(w.cooler[1].landing ~= w.cooler[2].landing)
    eq(select(2, w.send("STOWED", 8, {screen = 3})), "no-grant", "phone keep is not a native grant")
    eq(#w.cooler, 2)
    eq(select(2, w.send("OPEN", 7, {screen = 4})), "wrong-screen")
    eq(select(2, w.send("OPEN", 7)), "kept")
    print("keep authority: two identical fish OK")
end

-- Licence: expiry before confirmation blocks, after confirmation legality is fixed
do
    local w = world()
    w.auth:landed(7, "AAAA", 20)
    eq(w.send("OPEN", 7), "ready")
    w.tier = 0
    local s, r = w.send("CONFIRM", 7)
    assert(s == "locked" and r == "licence-1")
    eq(w.auth:status(7), "open", "locked answer frees the slot")
    w.tier = false
    w.tier = nil
    eq(select(2, w.send("OPEN", 7)), "no-clock")
    w.tier = 1
    eq(w.send("CONFIRM", 7), "confirmed")
    w.tier = 0
    eq(w.send("STOWED", 7), "committed")
    eq(w.cooler[1].legal, true, "legality fixed at confirmation")
    print("keep authority: licence expiry OK")
end

-- Full cooler at 6, 9 and 12 slots, counting live reservations
for _, cap in ipairs({6, 9, 12}) do
    local w = world({capacity = cap})
    for i = 1, cap - 1 do w.cooler[i] = {key = "AAAA"} end
    w.auth:landed(7, "AAAA", 20)
    eq(w.send("OPEN", 7), "ready")
    eq(w.send("CONFIRM", 7), "confirmed")
    w.auth:landed(8, "AAAA", 21)
    eq(select(2, w.send("OPEN", 8, {screen = 2})), "full", "slot held by the confirmed keep")
    eq(select(2, w.auth:phoneTicket(SESSION .. "-1-1")), "full")
    eq(w.send("STOWED", 7), "committed")
    eq(#w.cooler, cap)
    eq(select(2, w.send("OPEN", 8, {screen = 2})), "full")
    w.cooler[#w.cooler] = nil
    eq(w.send("OPEN", 8, {screen = 2}), "ready")
    eq(#w.cooler, cap - 1)
end
print("keep authority: full cooler at 6, 9 and 12 OK")

-- Phone and native orderings share one reservation
do
    local w = world()
    w.auth:landed(7, "AAAA", 20)
    assert(w.auth:phoneKeep(assert(w.auth:phoneTicket(SESSION .. "-1-1"))))
    eq(select(2, w.send("OPEN", 7)), "kept", "phone first")
    eq(#w.cooler, 1)

    w = world()
    w.auth:landed(7, "AAAA", 20)
    eq(w.send("OPEN", 7), "ready")
    local t = assert(w.auth:phoneTicket(SESSION .. "-1-1"))
    assert(w.auth:phoneKeep(t), "phone wins over an unconfirmed reservation")
    eq(select(2, w.send("CONFIRM", 7)), "kept")
    local ok, why = w.auth:phoneKeep(t)
    assert(not ok and why == "kept", "second phone keep")
    eq(#w.cooler, 1)

    w = world()
    w.auth:landed(7, "AAAA", 20)
    local t2 = assert(w.auth:phoneTicket(SESSION .. "-1-1"))
    eq(w.send("CONFIRM", 7), "confirmed", "CONFIRM alone reserves and confirms")
    ok, why = w.auth:phoneKeep(t2)
    assert(not ok and why == "busy")
    eq(select(2, w.auth:phoneTicket(SESSION .. "-2-2")), "busy")
    eq(w.send("STOWED", 7), "committed")
    eq(#w.cooler, 1)

    w = world()
    w.auth:landed(7, "AAAA", 20)
    eq(w.send("OPEN", 7), "ready")
    eq(w.send("CANCEL", 7, {arg = "release"}), "cancelled")
    ok, why = w.auth:phoneKeep(SESSION .. "-1-1")
    assert(not ok)
    eq(select(2, w.auth:phoneTicket(SESSION .. "-1-1")), "released", "B on the catch screen is final")

    w = world()
    w.auth:landed(7, "AAAA", 20)
    eq(w.send("OPEN", 7), "ready")
    eq(w.send("CANCEL", 7, {arg = "exit"}), "cancelled")
    assert(w.auth:phoneKeep(assert(w.auth:phoneTicket(SESSION .. "-1-1"))), "phone fallback after a screen exit")
    eq(#w.cooler, 1)
    print("keep authority: phone and native orderings OK")
end

-- Unknown ownership or mission state: vanilla on the native path
do
    for _, case in ipairs({{{owner = false}, "owner-unknown"}, {{mission = false}, "mission-unknown"},
        {{mission = "mission"}, "mission"}}) do
        local w = world(case[1])
        w.auth:landed(7, "AAAA", 20)
        local s, r = w.send("OPEN", 7)
        assert(s == "vanilla" and r == case[2], r)
        s, r = w.send("CONFIRM", 7)
        assert(s == "vanilla" and r == case[2])
        eq(w.auth:status(7), "open")
        local t, why = w.auth:phoneTicket(SESSION .. "-1-1")
        if case[2] == "mission" then
            eq(why, "mission", "known mission catch cannot be kept from the phone")
        else
            assert(t, "phone fallback keeps the current simulated behaviour")
        end
    end
    local w = world()
    w.auth:landed(7, "FFFF", 20)
    eq(select(2, w.send("OPEN", 7)), "no-species")
    print("keep authority: unknown ownership and mission stay vanilla OK")
end

-- Phone ticket bound to the landing, explicit expiry
do
    local w = world()
    w.auth:landed(7, "AAAA", 20)
    local t1 = assert(w.auth:phoneTicket(SESSION .. "-1000-1"))
    w.now = w.now + 60000
    eq(w.auth:phoneTicket(SESSION .. "-61000-9"), t1, "same ticket after republishing")
    w.now = w.now + 30500
    assert(w.auth:phoneKeep(t1), "accepted within the grace period")
    w = world()
    w.auth:landed(7, "AAAA", 20)
    t1 = assert(w.auth:phoneTicket(SESSION .. "-1000-1"))
    w.now = w.now + 91001
    local ok, why = w.auth:phoneKeep(t1)
    assert(not ok and why == "expired", "expiry is explicit")
    eq(select(2, w.send("OPEN", 7)), "expired")
    print("keep authority: landing-bound phone ticket and expiry OK")
end

-- Reload and crash boundaries
do
    local w = world()
    w.auth:landed(7, "AAAA", 20)
    eq(w.send("OPEN", 7), "ready")
    eq(w.send("CONFIRM", 7), "confirmed")
    local stale = w.lastLine
    -- Lua reload: new generation, no reservations, the request on disk is ignored.
    local w2 = world({gen = "g2", baseline = stale})
    w2.nonce = w.nonce
    eq(K.parseAck(w2.auth:hello()).kind, "HELLO")
    eq(w2.auth:handle(stale), nil, "baseline ignored")
    eq(w2.send("STOWED", 7), "quarantined", "no grant in this generation")
    eq(#w2.cooler, 0)
    eq(#w2.auth.review, 1)
    eq(w2.send("UNSURE", 7, {arg = "lua-reload"}), "quarantined")
    eq(#w2.cooler, 0)
    -- Crash: a new process session ignores everything from the old one.
    local w3 = world({session = "5151", baseline = stale})
    eq(w3.auth:handle(K.encodeRequest("STOWED", SESSION, 7, 1, ME, 99, "-")), nil)
    -- A native controller created again in the same process restarts at a higher nonce base.
    local w4 = world()
    w4.auth:landed(7, "AAAA", 20)
    eq(w4.send("OPEN", 7, {nonce = 5000}), "ready")
    w4.auth:landed(8, "AAAA", 20)
    eq(w4.send("OPEN", 8, {nonce = 3, screen = 1}), nil, "restarted counter without a base is ignored")
    eq(w4.send("OPEN", 8, {nonce = 900000, screen = 1}), "ready")
    print("keep authority: reload and crash boundaries OK")
end

-- Timeouts and uncertain outcomes
do
    local w = world()
    w.auth:landed(7, "AAAA", 20)
    eq(w.send("OPEN", 7), "ready")
    w.now = w.now + 92000
    w.auth:tick()
    eq(w.auth:status(7), "open", "unconfirmed hold lapses")
    w = world()
    w.auth:landed(7, "AAAA", 20)
    eq(w.send("CONFIRM", 7), "confirmed")
    w.now = w.now + 31000
    w.auth:tick()
    eq(w.auth:status(7), "quarantined", "confirmed without outcome")
    eq(w.send("STOWED", 7), "quarantined", "late stow does not commit")
    eq(#w.cooler, 0)
    w = world()
    w.auth:landed(7, "AAAA", 20)
    eq(w.send("CONFIRM", 7), "confirmed")
    eq(w.send("UNSURE", 7, {arg = "no-stow"}), "quarantined")
    eq(w.send("STOWED", 7), "quarantined")
    eq(w.send("CANCEL", 7, {arg = "exit"}), "quarantined", "a quarantined outcome stays under review")
    eq(w.auth:status(7), "quarantined")
    eq(#w.cooler, 0)
    print("keep authority: timeouts and quarantine OK")
end

-- Review of c2dcb1e, finding 1: replayed or older landing events never replace state
do
    local w = world()
    assert(w.auth:landed(1, "AAAA", 12))
    assert(w.auth:phoneKeep(assert(w.auth:phoneTicket("t1"))))
    eq(w.auth:landed(1, "AAAA", 12), false, "replayed landing ignored")
    local t, why = w.auth:phoneTicket("t2")
    assert(not t and why == "kept")
    assert(not w.auth:phoneKeep("t2"))
    eq(#w.cooler, 1, "replay cannot produce a second item")
    assert(w.auth:landed(2, "AAAA", 12))
    eq(w.send("OPEN", 2), "ready")
    eq(w.auth:landed(1, "AAAA", 12), false, "older landing ignored")
    eq(w.auth:status(2), "reserved", "older event does not supersede the newer reservation")
    for seq = 3, 45 do assert(w.auth:landed(seq, "AAAA", 12)) end
    eq(w.auth.landings[1], nil, "pruned")
    eq(w.auth:landed(1, "AAAA", 12), false, "replay after pruning ignored")
    eq(w.auth:landed(30, "AAAA", 12), false)
    eq(w.auth.latest, 45)
    assert(w.auth:landed(46, "AAAA", 12), "distinct newer sequence accepted")
    eq(w.auth:landed(0, "AAAA", 12), false)
    eq(w.auth:landed(47.5, "AAAA", 12), false)
    print("keep authority: replayed, older and pruned landings ignored OK")
end

-- Finding 2: tickets must be issued for the landing before they redeem it
do
    local w = world()
    w.auth:landed(1, "AAAA", 12)
    for _, bad in ipairs({false, "", "unissued", "a b", string.rep("x", 81)}) do
        local ok, why = w.auth:phoneKeep(bad or nil)
        assert(not ok and why == "no-ticket", tostring(bad))
    end
    local t, why = w.auth:phoneTicket(nil)
    assert(not t and why == "no-ticket")
    t, why = w.auth:phoneTicket("")
    assert(not t and why == "no-ticket")
    eq(#w.cooler, 0)
    local t1 = assert(w.auth:phoneTicket("t1"))
    w.auth:landed(2, "AAAA", 12)
    local ok
    ok, why = w.auth:phoneKeep(t1)
    assert(not ok and why == "stale-landing", "a ticket redeems only its own landing")
    t, why = w.auth:phoneTicket("t1")
    assert(not t and why == "ticket-reused")
    local t2 = assert(w.auth:phoneTicket("t2"))
    assert(w.auth:phoneKeep(t2))
    eq(#w.cooler, 1)
    print("keep authority: missing, empty and unissued tickets refused OK")
end

-- Finding 3: no silent rebinding, owner change between reservation and acknowledgement
do
    local w = world()
    w.auth:landed(7, "AAAA", 20)
    eq(w.send("OPEN", 7, {screen = 1}), "ready")
    eq(select(2, w.send("CONFIRM", 7, {screen = 2})), "wrong-screen")
    eq(w.auth:status(7), "reserved")
    eq(select(2, w.send("CANCEL", 7, {screen = 2, arg = "release"})), "wrong-screen")
    eq(select(2, w.send("CANCEL", 7, {screen = 1, arg = "exit"})), "-")
    eq(select(2, w.send("CONFIRM", 7, {screen = 2})), "wrong-screen", "an exit does not free the landing for another screen")
    eq(w.send("CONFIRM", 7, {screen = 1}), "confirmed")

    w = world()
    w.auth:landed(7, "AAAA", 20)
    eq(w.send("OPEN", 7), "ready")
    w.owner = "lucia"
    local s, r = w.send("CONFIRM", 7)
    assert(s == "vanilla" and r == "owner-changed")
    eq(w.auth:status(7), "open")

    w = world()
    w.auth:landed(7, "AAAA", 20)
    eq(w.send("CONFIRM", 7), "confirmed")
    w.owner = "lucia"
    s, r = w.send("STOWED", 7)
    assert(s == "quarantined" and r == "owner-changed")
    eq(#w.cooler, 0)

    -- Reload stays safe: the new generation knows only new landings.
    local w2 = world({gen = "g2", baseline = w.lastLine})
    w2.nonce = w.nonce
    w2.auth:landed(8, "AAAA", 20)
    eq(w2.send("OPEN", 8, {screen = 5}), "ready")
    eq(select(2, w2.send("CONFIRM", 7, {screen = 1})), "no-offer")
    print("keep authority: screen binding and owner change OK")
end

-- Finding 4: deadlines hold at message handling, without a tick
do
    local w = world()
    w.auth:landed(7, "AAAA", 20)
    eq(w.send("CONFIRM", 7), "confirmed")
    local confirm = w.lastLine
    w.now = w.now + 31000
    eq(w.send("STOWED", 7), "quarantined", "late stow before any tick")
    eq(#w.cooler, 0)

    w = world()
    w.auth:landed(7, "AAAA", 20)
    eq(w.send("CONFIRM", 7), "confirmed")
    confirm = w.lastLine
    w.now = w.now + 31000
    local a = K.parseAck(w.auth:handle(confirm))
    assert(a.status == "quarantined" and a.reason == "no-outcome", "cached confirmation not replayed past the deadline")

    w = world()
    w.auth:landed(7, "AAAA", 20)
    eq(w.send("OPEN", 7), "ready")
    w.now = w.now + 92000
    eq(select(2, w.send("CONFIRM", 7)), "expired")
    local t, why = w.auth:phoneTicket("t1")
    assert(not t and why == "expired")
    print("keep authority: deadlines enforced at message handling OK")
end

-- Finding 5: release after an exit cancel, stale releases
do
    local w = world()
    w.auth:landed(7, "AAAA", 20)
    eq(w.send("OPEN", 7), "ready")
    eq(w.send("CANCEL", 7, {arg = "exit"}), "cancelled")
    eq(w.send("CANCEL", 7, {arg = "release"}), "cancelled", "release after the exit was delivered")
    eq(w.auth:status(7), "released")
    local t, why = w.auth:phoneTicket("t1")
    assert(not t and why == "released")
    eq(#w.cooler, 0)

    w = world()
    w.auth:landed(1, "AAAA", 20)
    eq(w.send("OPEN", 1, {screen = 1}), "ready")
    local old = w.msg("CANCEL", 1, {screen = 1, arg = "release"})
    w.auth:landed(2, "AAAA", 20)
    eq(w.send("OPEN", 2, {screen = 2}), "ready")
    eq(w.auth:handle(old), nil, "stale nonce")
    eq(w.send("CANCEL", 1, {screen = 1, arg = "release"}), "cancelled")
    eq(w.auth:status(2), "reserved", "an older release does not touch the newer landing")
    eq(w.send("CONFIRM", 2, {screen = 2}), "confirmed")
    eq(w.send("STOWED", 2, {screen = 2}), "committed")
    eq(#w.cooler, 1)
    print("keep authority: release after exit and stale releases OK")
end
