-- E01d: watcher replay verdicts through the actual E01c reservation, shop, ledger and counter.
-- Usage (repository root): lua5.4 capabilities/keep/observer/test_connect.lua <tmp> <bridge output>
local base, bridgeOut = assert(arg[1]), assert(arg[2])
local W = dofile("capabilities/keep/integration/world.lua")
local B = dofile("capabilities/keep/integration/evidence.lua")
local C = dofile("capabilities/keep/observer/connect.lua")
local f = assert(io.open(bridgeOut)); local text = f:read("a"); f:close()
local all = B.parse(text)
local function rows(fixture)
    local out = {}
    for _, r in ipairs(all) do if r.fixture == fixture then out[#out+1] = r end end
    assert(#out > 0, fixture)
    return out
end
local passed = 0
local function case(name, fn) fn(); passed = passed+1; io.write("ok  ", name, "\n") end

-- One Club with a Shore pass, and the replay's observations wired into its evidence.
local function club(fixture)
    local w = W.new{base=base}
    W.seed(w, 12, 200)
    local obs = C.observations(rows(fixture))
    w.evidence = C.evidence(w.evidence, obs)
    local a = W.adapter(w)
    local v = W.counter(w, a, {"pass:1", "confirm"})
    assert(v.screen == "result")
    return w, a, obs
end
local opened = 2000000   -- above the nonces connect.lua used for the replayed releases
local function open(a, seq)
    opened = opened+1
    local ack = a:request(a.K.encodeRequest("OPEN", a.session, seq, seq, "11.22", opened, "-"))
    local p = a.K.parseAck(ack)
    return p.status.." "..p.reason
end

case("observed releases are final in the reservation; nothing enters the cooler", function()
    local w, a, obs = club("release")
    a:landed(1, W.BLUEGILL, 12); a:landed(2, W.BLUEGILL, 14)
    W.stowed(w, 2, W.BLUEGILL, 14)   -- even with (synthetic) stow evidence the released fish stays out
    local acks = C.apply(a, obs)
    assert(acks[2] and a.K.parseAck(acks[2]).status == "cancelled")
    assert(a:phone().offer.reason == "released" and open(a, 2) == "denied released")
    assert(#a:state().cooler == 0)
end)

case("a mission Keep is a diagnostic: native vanilla, phone refused, no grant", function()
    local w, a, obs = club("mission-keep")
    assert(obs[1].diagnostic == "mission-keep" and obs[1].mission)
    a:landed(1, W.BLUEGILL, 12)
    W.stowed(w, 1, W.BLUEGILL, 12)   -- a host that wrongly turned the mission Keep into stow evidence
    local before = w.files.read("club.txt")
    assert(open(a, 1) == "vanilla mission" and a:phone().offer.reason == "mission")
    local ok, why = a:phoneKeep(a:keepOffer().ticket or "none")
    assert(not ok and w.files.read("club.txt") == before)
    -- The next, free-roam landing is unaffected by the diagnostic.
    a:landed(2, W.BLUEGILL, 14)
    assert(open(a, 2) == "ready -")
end)

case("unknown verdicts change nothing: the offer still needs verified stow", function()
    for _, fx in ipairs({"flag-without-prompt", "task-clear", "callback-after-flag", "close-before-flag",
        "two-throw-backs", "lost-records", "second-close", "reload-mid-screen", "other-ped-keep"}) do
        local w, a, obs = club(fx)
        a:landed(1, W.BLUEGILL, 12)
        C.apply(a, obs)
        local reason = a:phone().offer.reason
        -- Mission evidence from an intact segment blocks; otherwise the keep waits for stow evidence.
        assert(reason == "stow-unverified" or reason == "mission", fx.." "..tostring(reason))
        assert(#a:state().cooler == 0)
    end
end)

case("stale identity: a screen without a fresh landing binds nothing", function()
    local w, a, obs = club("stale-landing")
    assert(next(obs) == nil)
    a:landed(1, W.BLUEGILL, 12)
    assert(open(a, 1) == "ready -")
end)

case("replay rows are never stow evidence", function()
    for _, r in ipairs(all) do
        local e = B.stow(r, {session="4242", landing=1, key=W.BLUEGILL, oz=12})
        assert(e == nil or e.verified == false)
    end
end)

io.write(passed, " E01d connection cases passed\n")
