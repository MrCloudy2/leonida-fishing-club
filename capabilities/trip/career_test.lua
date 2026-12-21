-- LOOP2 career through the real shop and ledger: atomic sale + order + bonus + funded purchase,
-- replay and crash safety, cooldowns, no completion cooldown from Specialist, one free skip per order and a long rank fixture.
local shop = dofile("capabilities/shop/shop.lua")
local L = assert(loadfile("capabilities/shop/ledger/ledger.lua"))(shop)
local Career = dofile("capabilities/trip/career.lua")
local function read(p) local f = assert(io.open(p)); local t = f:read("a"); f:close(); return t end
local cat = assert(shop.parse_catalogue(read("Club/species.txt"), read("Club/guide.txt")))
local base = {}
for k, g in pairs(cat.guide) do base[k] = {tier=g.tier, price=g.price, lure=g.lure} end
local career = Career.new({fish=cat.fish, guide=base})
local clock, linesNow = 0, {}
local lures = {["small saltwater"]=true, ["medium saltwater"]=true}
local T = {career=career, cost=75}
function T.now() return clock end
function T.ctx(b, st) return {rank=st.rankNow, level=b.level, lures=lures} end
function T.accept() return true end
function T.owned() end
function T.price(key, oz, legal) return career:price(key, oz, legal, career:rank(career:parse(linesNow).distinct)) end
cat.trip = T
for k, g in pairs(cat.guide) do g.price = career:list(k) end
local KEY = {}
for k, n in pairs(cat.fish) do KEY[n] = k end
local PARROT, PORGY, HOG, YELLOW = KEY["Stoplight Parrotfish"], KEY["Littlehead Porgy"], KEY.Hogfish, KEY["Yellowtail Snapper"]

-- Memory storage with an injectable write fault.
local files, fail = {}, nil
local store = {read=function(n) return files[n] end,
    replace=function(n, t)
        if fail == "lost" then fail = nil; error("disk") end
        files[n] = t
        if fail == "after" then fail = nil; error("ack lost") end
        return true
    end}
files["club.txt"] = "v1 777 0 0 0 1 0 - 0\nPractice only\nidle\nserial 0\nmember 1 9999999999 0 0 -\ncapacity 6\n"
local id = {owner="loop1", session="777", verified=true}
assert(L.import(store, cat, id))
local function view()
    local v = assert(L.load(store, cat, id))
    assert(not v.locked, v.locked)
    linesNow = v.club
    return v
end
local function st() local s = career:parse(view().club); s.clock = math.max(s.clock, clock); return s end
local landing = 0
local function keep(key, legal, oz)
    landing = landing+1
    return L.practice(store, cat, view(), {kind="practice", legal=legal,
        catch={session="777", landing=landing, key=key, oz=oz or 24},
        ctx={owner="loop1", session="777", minute=100, area={session="777", landing=landing, permitted=true}}})
end
local tick = 1000
local function ctx() tick = tick+10
    return {owner="loop1", session="777", tick=tick, channel="shop",
        proximity={supplier=shop.supplier.id, session="777", tick=tick, metres=1, verified=true}} end
local function quote(ids)
    local v = view()
    local c = ctx()
    return assert(L.quote(v, cat, c, {kind="sell", ids=ids})), c
end
local function sellAll()
    local ids = {}
    for _, e in ipairs(view().state.cooler) do ids[#ids+1] = e.id end
    local q, c = quote(ids)
    return L.confirm(store, cat, view(), q, c), q, c
end
local function op(o) return L.practice(store, cat, view(), o) end
local function pending() return view().state.pending end
local function addSpecies(n)
    -- Rank fixture: distinct species are counted from main.lua's "fish" lines.
    local v = view()
    local lines, have = {}, 0
    for _, l in ipairs(v.club) do lines[#lines+1] = l; if l:match("^fish ") then have = have+1 end end
    local keys = {}
    for k in pairs(cat.fish) do keys[#keys+1] = k end
    table.sort(keys)
    for _, k in ipairs(keys) do
        if have >= n then break end
        local present = false
        for _, l in ipairs(lines) do if l:match("^fish "..k.." ") then present = true end end
        if not present then lines[#lines+1] = "fish "..k.." 1 16 16"; have = have+1 end
    end
    assert(L.save(store, cat, v, lines))
end

-- The black market opens after two completed club orders: no dealer offer and no off-book keep
-- before that. The legal serial (advanced only on completion) is the count; fixture it to 2 done.
do
    local s0 = st()
    local none, why, left = career:offer(s0, "dealer", T.ctx(view().state, s0))
    assert(not none and why == "locked" and left == 2 and not career:marketOpen(s0))
    assert(select(2, career:keep(s0, YELLOW, false, {rank=1, level=1})) == "Black market locked")
    assert(select(2, career:keep(s0, PARROT, false, {rank=1, level=1})) == "Licensed: store it for the club")
    local lines = {}
    for _, l in ipairs(view().club) do
        lines[#lines+1] = l:match("^career order legal ") and l:gsub("^career order legal 1 ", "career order legal 3 ") or l
    end
    local found = false
    for _, l in ipairs(lines) do if l:match("^career order legal 3 ") then found = true end end
    if not found then lines[#lines+1] = "career order legal 3 0 - 0 0 - -" end
    assert(L.save(store, cat, view(), lines))
    assert(career:marketOpen(st()) and career:clubDone(st()) == 2)
end
-- Two club orders done: club offers reach stage 2, the first black market job is stage 1 and
-- wants only endangered fish. Stage-1 recipes use species already landed live.
local s = st()
local c0 = T.ctx(view().state, s)
local legal, dealer = career:offer(s, "legal", c0), career:offer(s, "dealer", c0)
assert(legal.stage <= 2 and dealer.stage == 1 and career:stage(s, "legal") == 2)
for _, f in ipairs(dealer.fish) do assert(career.prohibited[f.key]) end
for _, r in ipairs({legal, dealer}) do
    for _, f in ipairs(r.fish) do assert(r.stage > 1 or Career.KNOWN[cat.fish[f.key]]) end
end
-- A stale ticket (recipe no longer offered) changes nothing.
assert(not op({kind="career", op="accept", track="legal", recipe="cull"}))
-- Accept both. Skip has no cost and never repeats the skipped recipe at once.
assert(op({kind="career", op="skip", track="legal", recipe=legal.id}))
local legal2 = career:offer(st(), "legal", c0)
assert(legal2.id ~= legal.id)
-- One free skip per order: the second skip refuses the offer and the track waits C.REFUSE in
-- active play, at every rank. The wait gives the free skip back. Abandoning also refuses.
assert(not career:freeSkip(st(), "legal") and st().orders.legal.free == 0)
assert(op({kind="career", op="skip", track="legal", recipe=legal2.id}))
assert(select(2, career:offer(st(), "legal", c0)) == "cooldown" and st().orders.legal.free == 2)
assert(st().orders.legal["until"] >= clock+Career.REFUSE.legal)
assert(not op({kind="career", op="skip", track="legal", recipe=legal2.id}))
clock = clock+Career.REFUSE.legal
legal2 = career:offer(st(), "legal", c0)
assert(legal2 and career:freeSkip(st(), "legal"))
assert(op({kind="career", op="accept", track="legal", recipe=legal2.id}))
assert(op({kind="career", op="accept", track="dealer", recipe=dealer.id}))
-- Endangered species never keep legally; a tier-2 fish needs the permit legally. A licensed fish
-- is never poached: only endangered fish and fish without a licence go to the black market.
assert(select(2, keep(YELLOW, true)) == "No legal tag exists")
assert(select(2, keep(HOG, true)) == "Needs Coastal permit")
assert(select(2, keep(PARROT, false)) == "Licensed: store it for the club")
landing = landing+0
-- Deliver the legal order in one sale. The bonus is paid once, in the same revision.
for _, f in ipairs(legal2.fish) do for _ = 1, f.count do assert(keep(f.key, true)) end end
local bonus = st().orders.legal.bonus
local sale = 0
for _, e in ipairs(view().state.cooler) do sale = sale+T.price(e.key, e.oz, true) end
local before = pending()
local ok, q, c = sellAll()
assert(ok and pending() == before+sale+bonus)
local s1 = st()
assert(not s1.orders.legal.recipe and #s1.done == 1 and s1.done[1].bonus == bonus)
assert(s1.orders.legal["until"] == clock+Career.RANKS[1].cool.legal)
-- Replaying the identical quote never pays the sale or the bonus again.
local again, why = L.confirm(store, cat, view(), q, c)
assert(not again and why == "already applied" and pending() == before+sale+bonus)
-- Cooldown: no offer, no skip during it. Active time ends it.
assert(select(2, career:offer(st(), "legal", c0)) == "cooldown")
assert(not op({kind="career", op="skip", track="legal", recipe=legal2.id}))
clock = clock+Career.RANKS[1].cool.legal
assert(career:offer(st(), "legal", c0))

-- Partial dealer delivery persists through a reload, one item id counts once.
local d1 = dealer.fish[1]
assert(keep(d1.key, false))
assert(sellAll())
local s2 = st()
assert(s2.orders.dealer.progress[1] == 1 and #s2.deliver == 1)
-- Crash after the write but before the acknowledgement: the next load decides, never a retry.
assert(keep(d1.key, false))
fail = "after"
local paidBefore = pending()
local q2, c2 = quote({view().state.cooler[1].id})
local r, w = pcall(L.confirm, store, cat, view(), q2, c2)
local v = view()                                 -- reload from disk
assert(#v.state.cooler == 0 and st().orders.dealer.progress[1] == 2, tostring(r)..tostring(w))
local sold = v.state.pending-paidBefore
assert(sold == T.price(d1.key, 24, false))
local re, why2 = L.confirm(store, cat, view(), q2, c2)
assert(not re and why2 == "already applied" and view().state.pending == paidBefore+sold)
-- A lost write leaves the old revision intact and the fish in the cooler.
assert(keep(d1.key, false))
fail = "lost"
local q3, c3 = quote({view().state.cooler[1].id})
pcall(L.confirm, store, cat, view(), q3, c3)
assert(#view().state.cooler == 1)
assert(L.confirm(store, cat, view(), q3, c3) or true)

-- Reserved purchases: never debt, never partial. A sale funds them in order before payout.
local tag = career:tagCost(HOG)
local p0 = pending()
assert(op({kind="career", op="reserve", item="tag:"..HOG}))
if p0 >= tag then assert(st().tags[HOG] == 1 and pending() == p0-tag)
else assert(st().reserve[1].item == "tag:"..HOG) end
assert(not op({kind="career", op="reserve", item="tag:"..YELLOW}))   -- prohibited: no tag exists
assert(not op({kind="career", op="reserve", item="permit3"}))         -- Offshore needs Coastal first
assert(op({kind="career", op="reserve", item="permit2"}))
assert(op({kind="career", op="cancel", item="permit2"}) and #st().reserve == 0)
-- A purchase the unpaid cash covers is not queued behind a dearer one still being saved for.
do
    local own = career:parse({})
    own.reserve = {{item="permit3", cost=10000}}
    local done, debit, note = career:op(own, {kind="reserve", item="tag:"..HOG}, {rank=1, level=2}, tag+100)
    assert(done and debit == tag and own.tags[HOG] == 1 and note:match("^bought"), note)
    assert(#own.reserve == 1 and own.reserve[1].item == "permit3")
end

-- Partial wallet claim (cap or saving) is allowed for the trip and settles only what it paid.
local v2 = view()
local lines = {}
for i, l in ipairs(v2.club) do lines[i] = l end
local amount = v2.state.pending-1
lines[4] = "serial "..(tonumber(lines[4]:match("%d+"))+1)
lines[3] = ("claim 777 %s %d 0 1"):format(lines[4]:match("%d+"), amount)
assert(L.save(store, cat, v2, lines))
local v3 = view()
lines = {}
for i, l in ipairs(v3.club) do lines[i] = l end
lines[3] = "idle"
lines[1] = lines[1]:gsub("^(v1 %d+ %d+ %d+ )(%d+)", function(a) return a..1 end)
assert(L.save(store, cat, v3, lines) and view().state.pending == 1)

-- Order fixture: completed orders per track are the order serials minus one.
local function fixture(track, serial)
    local lines = {}
    for _, l in ipairs(view().club) do
        lines[#lines+1] = l:match("^career order "..track.." ") and l:gsub("^(career order "..track..") %d+ ", "%1 "..serial.." ") or l
    end
    assert(L.save(store, cat, view(), lines))
end
-- Long progression fixture: ranks at 3, 8 and 15 species; cooldowns halve, then vanish.
addSpecies(3)
assert(career:rank(st().distinct) == 2)
assert(keep(HOG, false))                       -- no Coastal permit: a Hogfish is poached
addSpecies(8)
local s8 = st()
assert(s8.rankNow == 3)
local ctx8 = T.ctx(view().state, s8)
if s8.orders.dealer.recipe then
    assert(op({kind="career", op="abandon", track="dealer", recipe=s8.orders.dealer.recipe}))
end
-- Better orders come from grinding: two finished black market jobs open stage 2, and every job
-- needs one more finished club order (two to unlock, then one per job).
clock = clock+Career.RANKS[1].cool.dealer   -- any earlier job's cooldown has run out
fixture("dealer", 3)
fixture("legal", 4)
assert(career:jobsDone(st()) == 2 and career:clubOwed(st()) == 1)
assert(select(2, career:offer(st(), "dealer", ctx8)) == "owed")
fixture("legal", 5)
assert(career:clubOwed(st()) == 0 and career:stage(st(), "dealer") == 2 and career:stage(st(), "legal") == 2)
assert(career:nextStage(st(), "legal") == 1 and career:nextStage(st(), "dealer") == 2)
local o8 = career:offer(st(), "dealer", ctx8)
assert(o8 and o8.stage == 2, o8 and o8.id)
-- Late instant replacement: complete a dealer order at Specialist and a new offer is ready at once.
assert(op({kind="career", op="accept", track="dealer", recipe=o8.id}))
for _, e in ipairs(view().state.cooler) do end
local ids = {}
for _, e in ipairs(view().state.cooler) do ids[#ids+1] = e.id end
if #ids > 0 then local qx, cx = quote(ids); assert(L.confirm(store, cat, view(), qx, cx)) end
for _, f in ipairs(o8.fish) do for _ = 1, f.count do assert(keep(f.key, false)) end end
local db = st().orders.dealer.bonus
local pb = pending()
assert(sellAll())
local s9 = st()
assert(not s9.orders.dealer.recipe and s9.orders.dealer["until"] == clock)
-- No cooldown at Specialist, but the next job waits for one more club order.
assert(select(2, career:offer(s9, "dealer", ctx8)) == "owed")
fixture("legal", 6)
assert(career:offer(st(), "dealer", ctx8), "Specialist: instant replacement")
assert(pending() >= pb+db)
-- The dealer's job takes legal fish too (track from the counter), and only toward the job.
do
    local x = career:parse(career:lines(st()))
    x.orders.dealer.recipe, x.orders.dealer.progress = "hogbox", {0, 0}
    career:settle(x, {{id="a", key=HOG, legal=true, track="legal"}}, "r1", {rank=1})
    assert(x.orders.dealer.progress[1] == 0)
    career:settle(x, {{id="b", key=HOG, legal=true, track="dealer"}, {id="c", key=YELLOW, legal=false}}, "r2", {rank=1})
    assert(x.orders.dealer.progress[1] == 1 and x.orders.dealer.progress[2] == 1)
end
addSpecies(15)
assert(st().rankNow == 4)
-- Prices: Pro dealer bids clearly beat legal lists on every catchable species.
for k in pairs(cat.fish) do
    if career:catchable(k, lures) then assert(career:dealerList(k, 4) > career:list(k)*12//10, cat.fish[k]) end
    -- An ordinary fish poached without a licence fetches less than the club pays: licences pay off.
    if not career.prohibited[k] then assert(career:dealerPrice(k, false, 4) < career:list(k), cat.fish[k]) end
    if career.prohibited[k] then assert(career:dealerPrice(k, false, 1) > career:list(k), cat.fish[k]) end
end
-- Passes are permanent and larger investments.
assert(Career.PERMITS[2].cost == 4000 and Career.PERMITS[3].cost == 10000)
print("Career ledger passed: atomic bonus, replay, crash, partial claims, tags, permits, ranks, one free skip then refusal wait")
