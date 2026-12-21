-- E02a · Legal supplier and fish sales. Standalone Lua 5.4 model, no I/O.
-- Every public function is pure: it never changes the state it is given. A successful
-- transition returns a whole new, valid, round-trippable state plus a receipt. Any failure
-- returns nil and a reason, so the caller keeps its old state and nothing is half applied.
local M = {}

-- Club rules, copied from Club/main.lua. test.lua checks that they still match.
M.licences = {{name="Shore", xp=100, price=75}, {name="Coastal", xp=250, price=200},
    {name="Offshore", xp=500, price=450}}
M.upgrades = {[6]={slots=9, cost=100}, [9]={slots=12, cost=200}}
M.TERM = 7*1440           -- seven game days, in game minutes
M.XP_PER_FISH = 10

-- One legal supplier. No coordinates: the integration measures the distance to its own
-- counter and passes it in as verified proximity.
M.supplier = {id="supplier-1", name="Club tackle counter", radius=4.0}
M.QUOTE_MS = 60000        -- a quote expires after a minute of real time
M.PROXIMITY_MS = 1000     -- proximity must have been measured within the last second
M.MAX_CREDIT = 1000000    -- fail closed far above any reachable balance
M.MAX_COUNT = 999999999999 -- bound for serials, landings, ticks, minutes and totals
M.KEEP_RECEIPTS = 16
M.KEEP_SESSIONS = 512     -- earlier sessions remembered so their landings stay closed
M.NAME_LEN = 24           -- owner and session tokens
M.ID_LEN = 64

local function int(v, lo, hi)
    return math.type(v) == "integer" and v >= lo and v <= (hi or M.MAX_COUNT)
end
local function token(v, len)
    return type(v) == "string" and #v >= 1 and #v <= (len or M.ID_LEN) and v:match("^[%w:_%.%-]+$") ~= nil
end
local function name(v) return token(v, M.NAME_LEN) and not v:find(":", 1, true) end
local function hexkey(v) return type(v) == "string" and #v >= 1 and #v <= 32 and v:match("^%x+$") ~= nil end
-- An array with keys exactly 1..n and nothing else.
local function list(t, max)
    if type(t) ~= "table" then return false end
    local n = 0
    for k in pairs(t) do
        if math.type(k) ~= "integer" or k < 1 then return false end
        n = n+1
    end
    return n == #t and n <= max
end

-- E04 · optional prices on the catalogue. Absent, the Club defaults above apply unchanged.
-- cat.prices = {licences={shore, coastal, offshore}, upgrades={[6]=to9, [9]=to12}, sale=percent}
-- sale is a whole percentage of the guide price, rounded down per fish.
function M.check_prices(p)
    if p == nil then return true end
    if type(p) ~= "table" or type(p.licences) ~= "table" or type(p.upgrades) ~= "table"
        or #p.licences ~= #M.licences or not int(p.sale, 1, 10000) then
        return nil, "price table unknown"
    end
    for i = 1, #M.licences do
        if not int(p.licences[i], 1, M.MAX_CREDIT) then return nil, "price table unknown" end
    end
    for from in pairs(M.upgrades) do
        if not int(p.upgrades[from], 1, M.MAX_CREDIT) then return nil, "price table unknown" end
    end
    return true
end
local function prices(cat) return type(cat) == "table" and cat.prices or nil end
function M.licence_price(cat, tier)
    local p = prices(cat)
    return p and p.licences[tier] or M.licences[tier].price
end
function M.upgrade_cost(cat, from)
    local p = prices(cat)
    return p and p.upgrades[from] or M.upgrades[from].cost
end
function M.sale_price(cat, key)
    local g, p = cat.guide[key], prices(cat)
    return p and g.price*p.sale//100 or g.price
end

-- Catalogue ---------------------------------------------------------------------------
function M.parse_catalogue(speciesText, guideText)
    if type(speciesText) ~= "string" or type(guideText) ~= "string" then
        return nil, "catalogue missing"
    end
    local cat = {fish={}, guide={}}
    for line in speciesText:gmatch("[^\r\n]+") do
        local key, title = line:match("^(%x+) (.+)$")
        if not hexkey(key) or cat.fish[key] then return nil, "bad species line" end
        cat.fish[key] = title
    end
    for line in guideText:gmatch("[^\r\n]+") do
        local key, t, p, spot, lure = line:match("^(%x+)|(%d+)|(%d+)|([^|]+)|(.+)$")
        t, p = math.tointeger(tonumber(t)), math.tointeger(tonumber(p))
        if not key or not cat.fish[key] or cat.guide[key] or not int(t, 1, #M.licences)
            or not int(p, 1, 100000) then
            return nil, "bad guide line"
        end
        -- spot and lure are suggestions only. Nothing here treats them as a location.
        cat.guide[key] = {tier=t, price=p, spot=spot, lure=lure}
    end
    return cat
end

-- State -------------------------------------------------------------------------------
-- cooler entries: {id=, key=, oz=, legal=}. id is unique for the life of the ledger.
-- guard: the highest landing already kept in this session. Landings at or below it can never
-- be kept again, however many receipts have been dropped. past: earlier sessions, closed.
local function copy(s)
    local n = {}
    for k, v in pairs(s) do n[k] = v end
    n.cooler, n.receipts, n.past = {}, {}, {}
    for i, e in ipairs(s.cooler) do n.cooler[i] = {id=e.id, key=e.key, oz=e.oz, legal=e.legal} end
    for i, r in ipairs(s.receipts) do
        local items = {}
        for j, id in ipairs(r.items) do items[j] = id end
        n.receipts[i] = {id=r.id, quote=r.quote, kind=r.kind, credit=r.credit, debit=r.debit, items=items,
            payout=r.payout, charge=r.charge}
    end
    for i, p in ipairs(s.past) do n.past[i] = p end
    return n
end

local FIELDS = {v=1, owner=1, session=1, total=1, pending=1, claim=1, level=1, expiry=1,
    capacity=1, serial=1, guard=1, past=1, cooler=1, receipts=1, pay=1}
local KINDS = {sell=true, pass=true, upgrade=true, withdraw=true}

local function claimText(c)
    return type(c) == "string" and #c <= 128 and c:match("^%w[%w %.:%-]*$") ~= nil and c:sub(-1) ~= " "
end

function M.validate(s, cat)
    if type(s) ~= "table" or s.v ~= 1 then return nil, "malformed state" end
    for k in pairs(s) do if not FIELDS[k] then return nil, "malformed state" end end
    if not name(s.owner) or not name(s.session) or not int(s.total, 0)
        or not int(s.pending, 0, M.MAX_CREDIT) or not claimText(s.claim)
        or not int(s.level, 0, #M.licences) or not int(s.expiry, 0) or not int(s.serial, 0)
        or not int(s.guard, 0) or not (s.capacity == 6 or s.capacity == 9 or s.capacity == 12)
        or not list(s.cooler, s.capacity) or not list(s.receipts, M.KEEP_RECEIPTS)
        or not list(s.past, M.KEEP_SESSIONS)
        or not (s.pay == nil or type(s.pay) == "string" and #s.pay == 16 and s.pay:match("^%x+$")) then
        return nil, "malformed state"
    end
    if s.level > 0 and s.expiry == 0 then return nil, "malformed state" end
    local sessions = {[s.session]=true}
    for _, p in ipairs(s.past) do
        if not name(p) or sessions[p] then return nil, "malformed state" end
        sessions[p] = true
    end
    local seen = {}
    for _, e in ipairs(s.cooler) do
        if type(e) ~= "table" or not token(e.id) or seen[e.id] or not hexkey(e.key)
            or not int(e.oz, 1, 16*2000) or type(e.legal) ~= "boolean" then
            return nil, "malformed state"
        end
        -- An entry of this session must lie at or below the guard.
        local sess, landing = e.id:match("^([^:]+):(%d+)$")
        if sess == s.session and (tonumber(landing) or math.huge) > s.guard then
            return nil, "malformed state"
        end
        if cat and not cat.fish[e.key] then return nil, "unknown species in cooler" end
        seen[e.id] = true
    end
    local quotes, rids, sold = {}, {}, {}
    for _, r in ipairs(s.receipts) do
        if type(r) ~= "table" or not token(r.id) or not token(r.quote) or quotes[r.quote] or rids[r.id]
            or not KINDS[r.kind] or not int(r.credit, 0, M.MAX_CREDIT) or not int(r.debit, 0, M.MAX_CREDIT)
            or not list(r.items, 12) or (r.kind == "sell") ~= (#r.items > 0)
            or not (r.payout == nil or int(r.payout, 0, M.MAX_CREDIT))
            or not (r.charge == nil or int(r.charge, 0, M.MAX_CREDIT)) then
            return nil, "malformed state"
        end
        -- E04 story money: a withdrawal moves Club credit out as an equal payout. A cash sale
        -- or purchase leaves Club credit alone.
        local payout, charge = r.payout or 0, r.charge or 0
        if r.kind == "withdraw" then
            if r.credit ~= 0 or r.debit < 1 or payout ~= r.debit or charge ~= 0 then return nil, "malformed state" end
        elseif payout > 0 and (r.kind ~= "sell" or r.credit ~= 0 or charge ~= 0)
            or charge > 0 and (r.kind == "sell" or r.debit ~= 0) then
            return nil, "malformed state"
        end
        for _, id in ipairs(r.items) do
            -- A sold fish is sold once and never returns to the cooler.
            if not token(id) or seen[id] or sold[id] then return nil, "malformed state" end
            local session, landing = id:match("^([^:]+):(%d+)$")
            if session == s.session and tonumber(landing) > s.guard then return nil, "malformed state" end
            sold[id] = true
        end
        quotes[r.quote], rids[r.id] = true, true
    end
    return true
end

function M.new(owner, session)
    return {v=1, owner=owner, session=session, total=0, pending=0, claim="idle", level=0,
        expiry=0, capacity=6, serial=0, guard=0, past={}, cooler={}, receipts={}}
end

-- Starts a new game session. Landing numbers restart, so the old session is closed for good.
function M.rollover(s, session)
    local ok, why = M.validate(s)
    if not ok then return nil, why end
    if not name(session) or session == s.session then return nil, "unknown session" end
    for _, p in ipairs(s.past) do if p == session then return nil, "session already closed" end end
    if #s.past >= M.KEEP_SESSIONS then return nil, "session history full" end
    local n = copy(s)
    n.past[#n.past+1] = s.session
    n.session, n.guard = session, 0
    return n
end

-- Everything a quote depends on. Any change between quote and confirm makes it stale.
function M.fingerprint(s)
    local parts = {s.owner, s.session, s.total, s.pending, s.claim, s.level, s.expiry,
        s.capacity, s.serial, s.guard}
    for _, e in ipairs(s.cooler) do
        parts[#parts+1] = e.id.."/"..e.key.."/"..e.oz.."/"..(e.legal and 1 or 0)
    end
    return table.concat(parts, "|")
end

local function legalTier(s, minute)
    if not int(minute, 0) then return nil end
    return s.expiry > minute and s.level or 0
end

-- Pass at retention ---------------------------------------------------------------------
-- catch: {session=, landing=, key=, oz=}
-- ctx:   {owner=, session=, minute=, area={session=, landing=, permitted=true|false}}
-- area is the future location condition. Only an explicit permitted=true for this exact
-- landing passes; a guide spot is never used as proof of where the player fished.
function M.can_keep(s, cat, catch, ctx)
    local ok, why = M.validate(s, cat)
    if not ok then return nil, why end
    if type(ctx) ~= "table" or type(catch) ~= "table" then return nil, "unknown context" end
    if ctx.owner ~= s.owner or ctx.session ~= s.session or catch.session ~= s.session then
        return nil, "unknown context"
    end
    if not int(catch.landing, 1) or not int(catch.oz, 1, 16*2000) then return nil, "unknown catch" end
    local g = cat.fish[catch.key] and cat.guide[catch.key]
    if not g then return nil, "unknown species" end
    local tier = legalTier(s, ctx.minute)
    if not tier then return nil, "game clock unknown" end
    if s.level == 0 then return nil, "no pass" end
    if tier == 0 then return nil, "pass expired" end
    if tier < g.tier then return nil, "needs "..M.licences[g.tier].name.." pass" end
    local a = ctx.area
    if type(a) ~= "table" or a.session ~= s.session or a.landing ~= catch.landing
        or type(a.permitted) ~= "boolean" then
        return nil, "eligibility unknown"
    end
    if not a.permitted then return nil, "not permitted here" end
    if catch.landing <= s.guard then return nil, "landing already kept" end
    if #s.cooler >= s.capacity then return nil, "cooler full" end
    return true, s.session..":"..catch.landing
end

-- Returns the state after a verified stow. The integration calls it only after the game
-- confirms the fish was actually stowed (E01).
function M.keep(s, cat, catch, ctx)
    local ok, id = M.can_keep(s, cat, catch, ctx)
    if not ok then return nil, id end
    local n = copy(s)
    n.cooler[#n.cooler+1] = {id=id, key=catch.key, oz=catch.oz, legal=true}
    n.guard = catch.landing
    if not M.validate(n, cat) then return nil, "refused" end
    return n, id
end

-- What the player still needs for a pass tier. Used for "cost and remaining requirements".
function M.pass_status(s, tier, minute, cat)
    local t = M.licences[tier]
    if not t or not M.validate(s) or not M.check_prices(prices(cat)) then return nil, "unknown" end
    local xp = s.total*M.XP_PER_FISH
    local held = legalTier(s, minute)
    local price = M.licence_price(cat, tier)
    return {name=t.name, price=price, xp=t.xp, xpShort=math.max(0, t.xp-xp),
        creditShort=math.max(0, price-s.pending), held=held ~= nil and held >= tier}
end

-- Quotes ------------------------------------------------------------------------------
-- ctx: {owner=, session=, tick=, minute=, channel="shop"|"app",
--       proximity={supplier=, session=, tick=, metres=, verified=true}}
local function context(s, ctx)
    if type(ctx) ~= "table" or ctx.owner ~= s.owner or ctx.session ~= s.session
        or not int(ctx.tick, 0) then
        return nil, "unknown context"
    end
    if ctx.channel == "app" then return true end
    if ctx.channel ~= "shop" then return nil, "unknown context" end
    local p = ctx.proximity
    if type(p) ~= "table" or p.verified ~= true or p.supplier ~= M.supplier.id
        or p.session ~= s.session or not int(p.tick, 0) or type(p.metres) ~= "number" then
        return nil, "proximity unknown"
    end
    if p.tick > ctx.tick or ctx.tick-p.tick > M.PROXIMITY_MS then return nil, "proximity stale" end
    if not (p.metres >= 0 and p.metres <= M.supplier.radius) then return nil, "too far from supplier" end
    return true
end

-- A request in the only shapes the model accepts; anything else is unknown.
-- pay: absent or "club" spends and earns Club credit as before. "cash" (E04) pays a sale out
-- to the player and charges a purchase to story money, both settled outside the shop.
local function request(r)
    if type(r) ~= "table" then return nil end
    if not (r.pay == nil or r.pay == "club" or r.pay == "cash") then return nil end
    local pay = r.pay == "cash" and "cash" or nil
    if r.kind == "sell" then
        if not list(r.ids, 12) or #r.ids == 0 then return nil end
        for _, id in ipairs(r.ids) do if not token(id) then return nil end end
        return {kind="sell", ids={table.unpack(r.ids)}, pay=pay}
    elseif r.kind == "pass" then
        if not int(r.tier, 1, #M.licences) then return nil end
        return {kind="pass", tier=r.tier, pay=pay}
    elseif r.kind == "upgrade" then
        return {kind="upgrade", pay=pay}
    elseif r.kind == "withdraw" then
        if not int(r.amount, 1, M.MAX_CREDIT) or r.pay ~= "cash" then return nil end
        return {kind="withdraw", amount=r.amount, pay="cash"}
    end
end

local function priced(s, cat, req)
    if not M.check_prices(prices(cat)) then return nil, "price table unknown" end
    local cash = req.pay == "cash"
    if req.kind == "withdraw" then
        return {kind="withdraw", amount=req.amount, credit=0, debit=req.amount, payout=req.amount, charge=0}
    elseif req.kind == "sell" then
        local byId, items, credit, seen, buyer = {}, {}, 0, {}, {}
        for _, e in ipairs(s.cooler) do byId[e.id] = e end
        for _, id in ipairs(req.ids) do
            local e = byId[id]
            if seen[id] then return nil, "duplicate selection" end
            seen[id] = true
            if not e then return nil, "fish not in cooler" end
            if cat.trip and s.owner=="loop1" then
                if not cat.trip.accept(e, buyer, s.cooler) then return nil, "Wrong buyer" end
            elseif e.legal ~= true then return nil, "not a legal entry" end
            local g = cat.fish[e.key] and cat.guide[e.key]
            if not g then return nil, "unknown species" end
            local price = cat.trip and cat.trip.price(e.key,e.oz,e.legal) or M.sale_price(cat, e.key)
            if price < 1 then return nil, "no sale price" end
            items[#items+1] = {id=e.id, key=e.key, oz=e.oz, price=price}
            credit = credit+price
        end
        if cash then return {kind="sell", items=items, credit=0, debit=0, payout=credit, charge=0} end
        if s.pending+credit > M.MAX_CREDIT then return nil, "credit limit" end
        return {kind="sell", items=items, credit=credit, debit=0, payout=0, charge=0}
    elseif req.kind == "pass" then
        local price = M.licence_price(cat, req.tier)
        return {kind="pass", tier=req.tier, credit=0, debit=cash and 0 or price, payout=0, charge=cash and price or 0}
    end
    local u = M.upgrades[s.capacity]
    if not u then return nil, "cooler at maximum" end
    local cost = M.upgrade_cost(cat, s.capacity)
    return {kind="upgrade", from=s.capacity, slots=u.slots, credit=0, debit=cash and 0 or cost, payout=0,
        charge=cash and cost or 0}
end

-- Checks that apply both when quoting and when confirming.
local function allowed(s, offer, ctx)
    if s.claim ~= "idle" then return nil, "wallet claim pending" end
    if offer.kind == "sell" then
        if ctx.channel ~= "shop" then return nil, "sell at the supplier" end
    elseif offer.kind == "withdraw" then
        if ctx.channel ~= "shop" then return nil, "withdraw at the supplier" end
        -- Only quest credit may leave: the payments journal knows the split and passes it.
        if not int(ctx.allowance, 0, M.MAX_CREDIT) or ctx.allowance < offer.debit then
            return nil, "more than your quest credit"
        end
    elseif offer.kind == "pass" then
        if not int(ctx.minute, 0, M.MAX_COUNT-M.TERM) then return nil, "game clock unknown" end
        local t = M.licences[offer.tier]
        if s.total*M.XP_PER_FISH < t.xp then return nil, "needs "..t.xp.." XP" end
        if legalTier(s, ctx.minute) >= offer.tier then return nil, "pass already held" end
    end
    if ((offer.payout or 0) > 0 or (offer.charge or 0) > 0) and ctx.channel ~= "shop" then
        return nil, "pay at the supplier"
    end
    if s.pending < offer.debit then return nil, "not enough Club credit" end
    if s.serial >= M.MAX_COUNT then return nil, "serial exhausted" end
    return true
end

-- Two independent 32-bit FNV-1a digests over the canonical quote: 16 hex digits.
local function digest(text)
    local a, b = 0x811C9DC5, 0x01000193 ~ 0x5BD1E995
    for i = 1, #text do
        local c = text:byte(i)
        a = ((a ~ c)*0x01000193) & 0xFFFFFFFF
        b = ((b ~ c)*0x01000193 ~ (b >> 13)) & 0xFFFFFFFF
    end
    return ("%08x%08x"):format(a, b)
end

-- The quote id covers every field that decides what the quote does and who may use it.
local function canonical(q)
    local ids = q.request.kind == "sell" and table.concat(q.request.ids, ",") or "-"
    local t = {q.owner, q.session, q.channel, q.tick, q.request.kind, q.request.tier or "-", ids, q.basis}
    -- Club-funded quotes keep their original ids. Cash quotes and withdrawals add their terms.
    if q.request.pay == "cash" then
        t[#t+1] = "cash "..(q.request.amount or "-").." "..(q.site or "-").." "..(q.generation or "-")
    end
    return table.concat(t, "\n")
end

-- Shape check of a quote handed back by the caller. Returns the parsed request.
local function wellformed(q)
    if type(q) ~= "table" or not token(q.id) or not name(q.owner) or not name(q.session)
        or not (q.channel == "shop" or q.channel == "app") or not int(q.tick, 0)
        or type(q.basis) ~= "string" then
        return nil
    end
    local req = request(q.request)
    if not req or req.kind ~= q.kind or req.tier ~= q.request.tier or req.pay ~= q.request.pay
        or req.amount ~= q.request.amount then
        return nil
    end
    if q.kind == "sell" then
        if not list(q.items, 12) then return nil end
    elseif q.items ~= nil then return nil end
    for _, it in ipairs(q.items or {}) do if type(it) ~= "table" then return nil end end
    if not (q.site == nil or token(q.site)) or not (q.generation == nil or int(q.generation, 0)) then return nil end
    local fixed = {owner=q.owner, session=q.session, channel=q.channel, tick=q.tick,
        basis=q.basis, request=req, site=q.site, generation=q.generation}
    if q.id ~= "q:"..digest(canonical(fixed)) then return nil end
    return req
end

local function same(a, b)
    if a.kind ~= b.kind or a.credit ~= b.credit or a.debit ~= b.debit or a.tier ~= b.tier
        or a.from ~= b.from or a.slots ~= b.slots or (a.payout or 0) ~= (b.payout or 0)
        or (a.charge or 0) ~= (b.charge or 0) or a.amount ~= b.amount then
        return false
    end
    if a.kind ~= "sell" then return true end
    if #a.items ~= #b.items then return false end
    for i, x in ipairs(a.items) do
        local y = b.items[i]
        if x.id ~= y.id or x.key ~= y.key or x.oz ~= y.oz or x.price ~= y.price then return false end
    end
    return true
end

-- request: {kind="sell", ids={...}} | {kind="pass", tier=n} | {kind="upgrade"}, each with optional
-- pay="cash", or {kind="withdraw", amount=n, pay="cash"}
function M.quote(s, cat, ctx, req)
    local ok, why = M.validate(s, cat)
    if not ok then return nil, why end
    ok, why = context(s, ctx)
    if not ok then return nil, why end
    local r = request(req)
    if not r then
        if type(req) == "table" and req.kind == "sell" and type(req.ids) == "table" and #req.ids == 0 then
            return nil, "nothing selected"
        end
        return nil, (type(req) == "table" and req.kind == "pass") and "unknown pass" or "unknown request"
    end
    local offer
    offer, why = priced(s, cat, r)
    if not offer then return nil, why end
    ok, why = allowed(s, offer, ctx)
    if not ok then return nil, why end
    offer.owner, offer.session, offer.channel = s.owner, s.session, ctx.channel
    offer.tick, offer.basis, offer.request = ctx.tick, M.fingerprint(s), r
    -- E04: a story-money quote names the N03 site and generation it was offered at.
    if r.pay == "cash" then
        local p = ctx.proximity
        if not token(p.site) or not int(p.generation, 0) then return nil, "site unknown" end
        offer.site, offer.generation = p.site, p.generation
    end
    offer.id = "q:"..digest(canonical(offer))
    return offer
end

-- Applies a quote. Returns newState, receipt. On replay of the identical quote by the same
-- owner, session and channel returns nil, "already applied", original receipt.
-- A cash purchase (offer.charge > 0) is granted only with ctx.payment = {quote=q.id, amount=,
-- status="paid", id=} from the payment adapter. Once paid, the grant no longer expires and no
-- longer needs proximity: identity, the price and the shop rules are still checked.
function M.confirm(s, cat, q, ctx)
    local ok, why = M.validate(s, cat)
    if not ok then return nil, why end
    local req = wellformed(q)
    if not req then return nil, "unknown quote" end
    -- Identity first: a receipt is only disclosed to the same owner, session and channel.
    -- A paid cash purchase may be granted in a later session of the same ledger (restart).
    local paid = req.pay == "cash" and (req.kind == "pass" or req.kind == "upgrade")
    local closed = false
    for _, p in ipairs(s.past) do closed = closed or p == q.session end
    if type(ctx) ~= "table" or ctx.owner ~= s.owner or ctx.session ~= s.session
        or q.owner ~= s.owner or not (q.session == s.session or paid and closed) or q.channel ~= ctx.channel then
        return nil, "unknown context"
    end
    for _, r in ipairs(s.receipts) do
        if r.quote == q.id then
            local match = r.kind == req.kind and (req.kind ~= "sell" or #r.items == #req.ids)
            for i, id in ipairs(req.ids or {}) do match = match and r.items[i] == id end
            if not match then return nil, "unknown quote" end
            return nil, "already applied", r
        end
    end
    local pay = ctx.payment
    if paid then
        if type(pay) ~= "table" or pay.quote ~= q.id or pay.status ~= "paid" or pay.amount ~= q.charge
            or not token(pay.id) or not int(ctx.tick, 0) then
            return nil, "payment unconfirmed"
        end
    else
        ok, why = context(s, ctx)
        if not ok then return nil, why end
        if ctx.tick < q.tick then return nil, "quote stale" end
        if ctx.tick-q.tick > M.QUOTE_MS then return nil, "quote expired" end
        if q.basis ~= M.fingerprint(s) then return nil, "quote stale" end
        if req.pay == "cash" and (ctx.proximity.site ~= q.site or ctx.proximity.generation ~= q.generation) then
            return nil, "wrong site"
        end
    end
    -- Recompute from the current state and catalogue; any difference refuses.
    local offer
    offer, why = priced(s, cat, req)
    if not offer then return nil, why end
    if not same(offer, q) then return nil, "quote stale" end
    ok, why = allowed(s, offer, ctx)
    if not ok then return nil, why end

    local n = copy(s)
    n.serial = s.serial+1
    local receipt = {id="r:"..s.session..":"..n.serial, quote=q.id, kind=q.kind,
        credit=offer.credit, debit=offer.debit, items={}}
    if offer.payout > 0 or offer.charge > 0 then receipt.payout, receipt.charge = offer.payout, offer.charge end
    if q.kind == "sell" then
        local sold = {}
        for _, it in ipairs(offer.items) do
            sold[it.id] = true
            receipt.items[#receipt.items+1] = it.id
        end
        local kept = {}
        for _, e in ipairs(n.cooler) do if not sold[e.id] then kept[#kept+1] = e end end
        n.cooler = kept
    elseif q.kind == "pass" then
        n.level, n.expiry = offer.tier, ctx.minute+M.TERM
    elseif q.kind == "upgrade" then
        n.capacity = offer.slots
    end
    n.pending = s.pending+offer.credit-offer.debit
    table.insert(n.receipts, receipt)
    while #n.receipts > M.KEEP_RECEIPTS do table.remove(n.receipts, 1) end
    if not M.validate(n, cat) then return nil, "refused" end
    return n, receipt
end

-- Snapshot text, for tests and for a later integration to store beside club.txt.
-- This module performs no file I/O.
function M.encode(s)
    assert(M.validate(s))
    local out = {"shop1", "owner "..s.owner, "session "..s.session, "total "..s.total,
        "pending "..s.pending, "claim "..s.claim, "level "..s.level, "expiry "..s.expiry,
        "capacity "..s.capacity, "serial "..s.serial, "guard "..s.guard}
    -- E04: the story-money enrolment epoch, durable in the ledger. Absent on every legacy state.
    if s.pay then out[#out+1] = "pay "..s.pay end
    for _, p in ipairs(s.past) do out[#out+1] = "past "..p end
    for _, e in ipairs(s.cooler) do
        out[#out+1] = ("kept %s %s %d %d"):format(e.id, e.key, e.oz, e.legal and 1 or 0)
    end
    for _, r in ipairs(s.receipts) do
        out[#out+1] = ("receipt %s %s %s %d %d %s"):format(r.id, r.quote, r.kind, r.credit, r.debit,
            #r.items > 0 and table.concat(r.items, ",") or "-")
        -- E04: story-money terms only on receipts that have them, so older receipts stay byte-identical.
        if r.payout or r.charge then out[#out] = out[#out]..(" cash %d %d"):format(r.payout or 0, r.charge or 0) end
    end
    return table.concat(out, "\n").."\n"
end

local function number(v)
    if type(v) ~= "string" or not v:match("^%d+$") or #v > 12 then return nil end
    return math.tointeger(tonumber(v))
end

function M.decode(text, cat)
    if type(text) ~= "string" or text:sub(-1) ~= "\n" or text:find("\r", 1, true) then
        return nil, "malformed state"
    end
    local lines = {}
    for line in text:gmatch("([^\n]*)\n") do lines[#lines+1] = line end
    if lines[1] ~= "shop1" then return nil, "malformed state" end
    local s = {v=1, past={}, cooler={}, receipts={}}
    local order = {"owner", "session", "total", "pending", "claim", "level", "expiry", "capacity",
        "serial", "guard"}
    for i, field in ipairs(order) do
        local value = lines[i+1] and lines[i+1]:match("^"..field.." (.+)$")
        if not value then return nil, "malformed state" end
        if field == "owner" or field == "session" or field == "claim" then s[field] = value
        else
            s[field] = number(value)
            if not s[field] then return nil, "malformed state" end
        end
    end
    local first = #order+2
    local pay = (lines[first] or ""):match("^pay (%x+)$")
    if pay then s.pay, first = pay, first+1 end
    local stage = 1   -- past, then kept, then receipt lines, in that order
    for i = first, #lines do
        local line = lines[i]
        local p = line:match("^past (%S+)$")
        local id, key, oz, legal = line:match("^kept (%S+) (%x+) (%d+) ([01])$")
        local rid, quote, kind, credit, debit, items = line:match("^receipt (%S+) (%S+) (%a+) (%d+) (%d+) (%S+)$")
        local payout, charge
        if not rid then
            rid, quote, kind, credit, debit, items, payout, charge =
                line:match("^receipt (%S+) (%S+) (%a+) (%d+) (%d+) (%S+) cash (%d+) (%d+)$")
            if rid and not (number(payout) and number(charge)) then return nil, "malformed state" end
        end
        if p and stage == 1 then
            s.past[#s.past+1] = p
        elseif id and stage <= 2 then
            stage = 2
            s.cooler[#s.cooler+1] = {id=id, key=key, oz=number(oz), legal=legal == "1"}
        elseif rid then
            stage = 3
            local ids = {}
            if items ~= "-" then
                if items:find(",,", 1, true) or items:match("^,") or items:match(",$") then return nil, "malformed state" end
                for item in items:gmatch("[^,]+") do ids[#ids+1] = item end
            end
            s.receipts[#s.receipts+1] = {id=rid, quote=quote, kind=kind, credit=number(credit),
                debit=number(debit), items=ids, payout=payout and number(payout), charge=charge and number(charge)}
        else
            return nil, "malformed state"
        end
    end
    local ok, why = M.validate(s, cat)
    if not ok then return nil, why end
    return s
end

-- Reads the fields the shop needs from a v1 club.txt written by Club/main.lua and validates
-- every line it relies on. Older cooler lines carry no identity, so they get positional ids
-- once, here. The integration must store those ids from then on (see README).
function M.from_club(text, owner, cat)
    if type(text) ~= "string" or text:sub(-1) ~= "\n" or text:find("\r", 1, true) then
        return nil, "malformed state"
    end
    local lines = {}
    for line in text:gmatch("([^\n]*)\n") do lines[#lines+1] = line end
    local r, n, p = (lines[1] or ""):match("^v1 (%d+) %d+ (%d+) (%d+) [1-3] %d+ %S+ %d+$")
    if not r or not lines[3] or not (lines[4] or ""):match("^serial %d+$") or #r > M.NAME_LEN then
        return nil, "malformed state"
    end
    local s = M.new(owner, r)
    s.total, s.pending, s.claim = number(n), number(p), lines[3]
    local member, capacity = false, false
    for i = 5, #lines do
        local line = lines[i]
        if line:match("^member") then
            local t, e = line:match("^member (%d+) (%d+) %d+ %d+ %S+$")
            if member or not t then return nil, "malformed state" end
            member, s.level, s.expiry = true, number(t), number(e)
        elseif line:match("^capacity") then
            local c = line:match("^capacity (%d+)$")
            if capacity or not c then return nil, "malformed state" end
            capacity, s.capacity = true, number(c)
        elseif line:match("^kept") then
            local key, oz, permit = line:match("^kept (%x+) (%d+) ([01])$")
            if not key then return nil, "malformed state" end
            s.cooler[#s.cooler+1] = {id="legacy:"..r..":"..(#s.cooler+1), key=key, oz=number(oz),
                legal=permit == "1"}
        end
    end
    local ok, why = M.validate(s, cat)
    if not ok then return nil, why end
    return s
end

return M
