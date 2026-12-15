-- E02a · Legal supplier and fish sales. Standalone Lua 5.4 model, no I/O.
-- Every public function is pure: it never changes the state it is given. A successful
-- transition returns a whole new state plus a receipt. Any failure returns nil and a reason,
-- so the caller keeps its old state and nothing is half applied.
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
M.KEEP_RECEIPTS = 16

local function int(v, lo, hi)
    return math.type(v) == "integer" and v >= lo and (not hi or v <= hi)
end
local function token(v)
    return type(v) == "string" and v:match("^[%w:_%.%-]+$") ~= nil and #v <= 64
end

-- Catalogue ---------------------------------------------------------------------------
function M.parse_catalogue(speciesText, guideText)
    if type(speciesText) ~= "string" or type(guideText) ~= "string" then
        return nil, "catalogue missing"
    end
    local cat = {fish={}, guide={}}
    for line in speciesText:gmatch("[^\r\n]+") do
        local key, name = line:match("^(%x+) (.+)$")
        if not key or cat.fish[key] then return nil, "bad species line" end
        cat.fish[key] = name
    end
    for line in guideText:gmatch("[^\r\n]+") do
        local key, t, p, spot, lure = line:match("^(%x+)|(%d+)|(%d+)|([^|]+)|(.+)$")
        t, p = tonumber(t), tonumber(p)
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
-- Snapshot of the Club fields the shop reads or writes, plus its own receipts.
-- cooler entries: {id=, key=, oz=, legal=}. id is unique for the life of the ledger.
local function copy(s)
    local n = {}
    for k, v in pairs(s) do n[k] = v end
    n.cooler, n.receipts = {}, {}
    for i, e in ipairs(s.cooler) do n.cooler[i] = {id=e.id, key=e.key, oz=e.oz, legal=e.legal} end
    for i, r in ipairs(s.receipts) do
        local items = {}
        for j, id in ipairs(r.items) do items[j] = id end
        n.receipts[i] = {id=r.id, quote=r.quote, kind=r.kind, credit=r.credit, debit=r.debit, items=items}
    end
    return n
end

local FIELDS = {v=1, owner=1, session=1, total=1, pending=1, claim=1, level=1, expiry=1,
    capacity=1, serial=1, cooler=1, receipts=1}

function M.validate(s, cat)
    if type(s) ~= "table" or s.v ~= 1 then return nil, "malformed state" end
    for k in pairs(s) do if not FIELDS[k] then return nil, "malformed state" end end
    if not token(s.owner) or not token(s.session) or not int(s.total, 0)
        or not int(s.pending, 0, M.MAX_CREDIT) or type(s.claim) ~= "string" or s.claim:find("\n")
        or not int(s.level, 0, #M.licences) or not int(s.expiry, 0) or not int(s.serial, 0)
        or not (s.capacity == 6 or s.capacity == 9 or s.capacity == 12)
        or type(s.cooler) ~= "table" or type(s.receipts) ~= "table" or #s.cooler > s.capacity
        or #s.receipts > M.KEEP_RECEIPTS then
        return nil, "malformed state"
    end
    if s.level > 0 and s.expiry == 0 then return nil, "malformed state" end
    local seen = {}
    for _, e in ipairs(s.cooler) do
        if type(e) ~= "table" or not token(e.id) or seen[e.id] or type(e.key) ~= "string"
            or not int(e.oz, 1, 16*2000) or type(e.legal) ~= "boolean" then
            return nil, "malformed state"
        end
        if cat and not cat.fish[e.key] then return nil, "unknown species in cooler" end
        seen[e.id] = true
    end
    local ids = {}
    for _, r in ipairs(s.receipts) do
        if type(r) ~= "table" or not token(r.id) or not token(r.quote) or ids[r.quote]
            or not (r.kind == "sell" or r.kind == "pass" or r.kind == "upgrade")
            or not int(r.credit, 0, M.MAX_CREDIT) or not int(r.debit, 0, M.MAX_CREDIT)
            or type(r.items) ~= "table" then
            return nil, "malformed state"
        end
        for _, id in ipairs(r.items) do
            -- A sold fish can never be in the cooler again.
            if not token(id) or seen[id] then return nil, "malformed state" end
        end
        ids[r.quote] = true
    end
    return true
end

function M.new(owner, session)
    return {v=1, owner=owner, session=session, total=0, pending=0, claim="idle", level=0,
        expiry=0, capacity=6, serial=0, cooler={}, receipts={}}
end

-- Everything a quote depends on. Any change between quote and confirm makes it stale.
function M.fingerprint(s)
    local parts = {s.owner, s.session, s.total, s.pending, s.claim, s.level, s.expiry,
        s.capacity, s.serial}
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
    local id = s.session..":"..catch.landing
    for _, e in ipairs(s.cooler) do if e.id == id then return nil, "already kept" end end
    for _, r in ipairs(s.receipts) do
        for _, sold in ipairs(r.items) do if sold == id then return nil, "already sold" end end
    end
    if #s.cooler >= s.capacity then return nil, "cooler full" end
    return true, id
end

-- Returns the state after a verified stow. The integration calls it only after the game
-- confirms the fish was actually stowed (E01).
function M.keep(s, cat, catch, ctx)
    local ok, id = M.can_keep(s, cat, catch, ctx)
    if not ok then return nil, id end
    local n = copy(s)
    n.cooler[#n.cooler+1] = {id=id, key=catch.key, oz=catch.oz, legal=true}
    return n, id
end

-- What the player still needs for a pass tier. Used for "cost and remaining requirements".
function M.pass_status(s, tier, minute)
    local t = M.licences[tier]
    if not t or not M.validate(s) then return nil, "unknown" end
    local xp = s.total*M.XP_PER_FISH
    return {name=t.name, price=t.price, xp=t.xp, xpShort=math.max(0, t.xp-xp),
        creditShort=math.max(0, t.price-s.pending),
        held=legalTier(s, minute) ~= nil and legalTier(s, minute) >= tier}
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

local function claimIdle(s)
    if s.claim ~= "idle" then return nil, "wallet claim pending" end
    return true
end

local function priced(s, cat, request)
    local kind = request.kind
    if kind == "sell" then
        if type(request.ids) ~= "table" or #request.ids == 0 then return nil, "nothing selected" end
        local byId, items, credit, seen = {}, {}, 0, {}
        for _, e in ipairs(s.cooler) do byId[e.id] = e end
        for _, id in ipairs(request.ids) do
            local e = byId[id]
            if seen[id] then return nil, "duplicate selection" end
            seen[id] = true
            if not e then return nil, "fish not in cooler" end
            if e.legal ~= true then return nil, "not a legal entry" end
            local g = cat.fish[e.key] and cat.guide[e.key]
            if not g then return nil, "unknown species" end
            items[#items+1] = {id=e.id, key=e.key, oz=e.oz, price=g.price}
            credit = credit+g.price
        end
        if s.pending+credit > M.MAX_CREDIT then return nil, "credit limit" end
        return {kind=kind, items=items, credit=credit, debit=0}
    elseif kind == "pass" then
        local i = request.tier
        local t = int(i, 1, #M.licences) and M.licences[i]
        if not t then return nil, "unknown pass" end
        return {kind=kind, tier=i, credit=0, debit=t.price}
    elseif kind == "upgrade" then
        local u = M.upgrades[s.capacity]
        if not u then return nil, "cooler at maximum" end
        return {kind=kind, from=s.capacity, slots=u.slots, credit=0, debit=u.cost}
    end
    return nil, "unknown request"
end

-- Checks that apply both when quoting and when confirming.
local function allowed(s, cat, offer, ctx)
    local ok, why = claimIdle(s)
    if not ok then return nil, why end
    if offer.kind == "sell" then
        if ctx.channel ~= "shop" then return nil, "sell at the supplier" end
    elseif offer.kind == "pass" then
        local tier = legalTier(s, ctx.minute)
        if not tier then return nil, "game clock unknown" end
        local t = M.licences[offer.tier]
        if s.total*M.XP_PER_FISH < t.xp then return nil, "needs "..t.xp.." XP" end
        if tier >= offer.tier then return nil, "pass already held" end
    end
    if s.pending < offer.debit then return nil, "not enough Club credit" end
    return true
end

local function same(a, b)
    if a.kind ~= b.kind or a.credit ~= b.credit or a.debit ~= b.debit or a.tier ~= b.tier
        or a.from ~= b.from or a.slots ~= b.slots then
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

-- request: {kind="sell", ids={...}} | {kind="pass", tier=n} | {kind="upgrade"}
function M.quote(s, cat, ctx, request)
    local ok, why = M.validate(s, cat)
    if not ok then return nil, why end
    ok, why = context(s, ctx)
    if not ok then return nil, why end
    if type(request) ~= "table" then return nil, "unknown request" end
    local offer
    offer, why = priced(s, cat, request)
    if not offer then return nil, why end
    ok, why = allowed(s, cat, offer, ctx)
    if not ok then return nil, why end
    offer.id = "q:"..s.session..":"..s.serial..":"..ctx.tick..":"..offer.kind
    offer.channel, offer.tick, offer.basis = ctx.channel, ctx.tick, M.fingerprint(s)
    offer.request = request.kind == "sell" and {kind="sell", ids={table.unpack(request.ids)}}
        or {kind=request.kind, tier=request.tier}
    return offer
end

-- Applies a quote. Returns newState, receipt. On replay returns nil, "already applied",
-- original receipt. Inventory and credit change together in the one returned state.
function M.confirm(s, cat, q, ctx)
    local ok, why = M.validate(s, cat)
    if not ok then return nil, why end
    if type(q) ~= "table" or not token(q.id) then return nil, "unknown quote" end
    for _, r in ipairs(s.receipts) do
        if r.quote == q.id then return nil, "already applied", r end
    end
    ok, why = context(s, ctx)
    if not ok then return nil, why end
    if q.channel ~= ctx.channel then return nil, "unknown context" end
    if not int(q.tick, 0) or ctx.tick < q.tick then return nil, "quote stale" end
    if ctx.tick-q.tick > M.QUOTE_MS then return nil, "quote expired" end
    if q.basis ~= M.fingerprint(s) then return nil, "quote stale" end
    -- Recompute from the current state and catalogue; any difference refuses.
    local offer
    offer, why = priced(s, cat, q.request or {})
    if not offer then return nil, why end
    if not same(offer, q) then return nil, "quote stale" end
    ok, why = allowed(s, cat, offer, ctx)
    if not ok then return nil, why end

    local n = copy(s)
    n.serial = s.serial+1
    local receipt = {id="r:"..s.owner..":"..s.session..":"..n.serial, quote=q.id, kind=q.kind,
        credit=offer.credit, debit=offer.debit, items={}}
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
    else
        n.capacity = offer.slots
    end
    n.pending = s.pending+offer.credit-offer.debit
    table.insert(n.receipts, receipt)
    while #n.receipts > M.KEEP_RECEIPTS do table.remove(n.receipts, 1) end
    assert(M.validate(n, cat))
    return n, receipt
end

-- Snapshot text, for tests and for a later integration to store beside club.txt.
-- This module performs no file I/O.
function M.encode(s)
    assert(M.validate(s))
    local out = {"shop1", "owner "..s.owner, "session "..s.session, "total "..s.total,
        "pending "..s.pending, "claim "..s.claim, "level "..s.level, "expiry "..s.expiry,
        "capacity "..s.capacity, "serial "..s.serial}
    for _, e in ipairs(s.cooler) do
        out[#out+1] = ("kept %s %s %d %d"):format(e.id, e.key, e.oz, e.legal and 1 or 0)
    end
    for _, r in ipairs(s.receipts) do
        out[#out+1] = ("receipt %s %s %s %d %d %s"):format(r.id, r.quote, r.kind, r.credit, r.debit,
            #r.items > 0 and table.concat(r.items, ",") or "-")
    end
    return table.concat(out, "\n").."\n"
end

function M.decode(text, cat)
    if type(text) ~= "string" or text:sub(-1) ~= "\n" then return nil, "malformed state" end
    local lines = {}
    for line in text:gmatch("([^\n]*)\n") do lines[#lines+1] = line end
    if lines[1] ~= "shop1" then return nil, "malformed state" end
    local s = {v=1, cooler={}, receipts={}}
    local order = {"owner", "session", "total", "pending", "claim", "level", "expiry", "capacity", "serial"}
    for i, name in ipairs(order) do
        local value = lines[i+1] and lines[i+1]:match("^"..name.." (.+)$")
        if not value then return nil, "malformed state" end
        if name == "owner" or name == "session" or name == "claim" then s[name] = value
        else
            if not value:match("^%d+$") or #value > 15 then return nil, "malformed state" end
            s[name] = math.tointeger(tonumber(value))
        end
    end
    for i = #order+2, #lines do
        local line = lines[i]
        local id, key, oz, legal = line:match("^kept (%S+) (%x+) (%d+) ([01])$")
        if id and #s.receipts == 0 then
            s.cooler[#s.cooler+1] = {id=id, key=key, oz=math.tointeger(tonumber(oz)), legal=legal == "1"}
        else
            local rid, quote, kind, credit, debit, items = line:match("^receipt (%S+) (%S+) (%a+) (%d+) (%d+) (%S+)$")
            if not rid then return nil, "malformed state" end
            local list = {}
            if items ~= "-" then for item in (items..","):gmatch("([^,]+),") do list[#list+1] = item end end
            s.receipts[#s.receipts+1] = {id=rid, quote=quote, kind=kind,
                credit=math.tointeger(tonumber(credit)), debit=math.tointeger(tonumber(debit)), items=list}
        end
    end
    local ok, why = M.validate(s, cat)
    if not ok then return nil, why end
    return s
end

-- Reads the fields the shop needs from a v1 club.txt written by Club/main.lua. Older cooler
-- lines carry no identity, so they get positional ids once, here. The integration must store
-- those ids from then on (see README, persistence gates).
function M.from_club(text, owner, cat)
    if type(text) ~= "string" then return nil, "malformed state" end
    local r, _, n, p = text:match("^v1 (%d+) (%d+) (%d+) (%d+) %d+ %d+ %S+ %d+\n")
    local claim = text:match("^[^\n]+\n[^\n]+\n([^\n]+)\nserial %d+\n")
    if not r or not claim then return nil, "malformed state" end
    local s = M.new(owner, r)
    s.total, s.pending, s.claim = math.tointeger(tonumber(n)), math.tointeger(tonumber(p)), claim
    local t, e = text:match("\nmember (%d+) (%d+) %d+ %d+ %S+")
    if t then s.level, s.expiry = math.tointeger(tonumber(t)), math.tointeger(tonumber(e)) end
    local slots = tonumber(text:match("\ncapacity (%d+)"))
    if slots then s.capacity = math.tointeger(slots) end
    local i = 0
    for key, oz, permit in text:gmatch("\nkept (%x+) (%d+) (%d+)") do
        i = i+1
        s.cooler[i] = {id="legacy:"..r..":"..i, key=key, oz=math.tointeger(tonumber(oz)), legal=permit == "1"}
    end
    local ok, why = M.validate(s, cat)
    if not ok then return nil, why end
    return s
end

return M
