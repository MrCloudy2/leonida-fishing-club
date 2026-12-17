-- E04 · Story-money payments for the Club shop. Lua 5.4. No game calls and no file access of
-- its own: storage, the ledger, identity, the clock and the wallet adapter are injected.
--
-- Rules:
--   * Opt-in. Without an enabled adapter nothing is written and the shop keeps Club credit.
--   * A sale or a withdrawal is committed to the ledger first (fish out, quest credit down),
--     and the payout it owes is derived from the ledger receipt. It is then paid at most once.
--   * A purchase is charged first. The pass or upgrade is granted only with a paid answer.
--   * The journal records "sent" and reads it back before the wallet is asked. An answer that
--     never comes, a lost reply or a raised error locks the journal for review. Only a
--     definite "blocked" may be retried, under a new request id.
--   * Club credit is split into legacy (held at enrolment), club-held sales and quest credit.
--     Old balances stay legacy. Only quest credit can be withdrawn at a supplier.
local P = {}

P.JOURNAL = "payments.txt"
P.WAIT_MS = 5000          -- a wallet answer must arrive within this, as in wallet.inc
P.CASH_CAP = 20000        -- story pocket cash limit (Kerosene research/cash/NOTES.md)
P.MAX_ENTRIES = 48
local NAME = "^[%w_%.%-]+$"

-- Price profiles -----------------------------------------------------------------------------
-- "club" is today's Club (no table, shop defaults). "story" is the E04 test profile for game
-- money: higher passes and upgrades, sales at five times the guide price.
P.profiles = {
    club = nil,
    story = {licences={400, 1500, 4000}, upgrades={[6]=750, [9]=2000}, sale=500},
}

-- A catalogue carrying a price table. The fish and guide tables are shared, never changed.
function P.catalogue(shop, cat, prices)
    local ok, why = shop.check_prices(prices)
    if not ok then return nil, why end
    return {fish=cat.fish, guide=cat.guide, prices=prices}
end

-- Wallet adapters ----------------------------------------------------------------------------
-- adapter.caps() -> {credit=bool, debit=bool, simulated=bool, why=}
-- adapter.balance() -> integer cash or nil
-- adapter.submit(req) -> "sent" | "blocked"[, why]   req = {id, dir="in"|"out", amount, owner, save}
-- adapter.poll(id) -> "paid" | "blocked" | "pending" | "review"

-- Default: no story money at all.
function P.disabled()
    return {name="disabled", caps=function() return {credit=false, debit=false, why="story money disabled"} end,
        balance=function() return nil end, submit=function() return "blocked", "story money disabled" end,
        poll=function() return "blocked" end}
end

-- The live game, as far as evidence goes on 17 December 2026. Nothing is enabled:
--   credit: wallet.inc pays one Club claim per session, bounded by Club pending, with a
--           single receipt slot. It cannot carry id-keyed sale payouts or withdrawals yet.
--   debit:  no game-booked debit is known. Kerosene and ViceHook lower cash only by writing
--           the quantity, which the brief forbids. Bank (BuckMe) is credit-only there too.
function P.live()
    return {name="live", caps=function()
            return {credit=false, debit=false, why="no verified id-keyed credit or debit path"}
        end, balance=function() return nil end,
        submit=function() return "blocked", "live story money unsupported" end,
        poll=function() return "blocked" end}
end

-- SIMULATION. An in-memory pocket that behaves like the game's: integer cash, a $20,000 cap,
-- credit and debit by request id, answers on poll. It survives "restarts" when the same table
-- is passed again, like the game's wallet. faults[id or "*"] = "lose" (applied, never
-- answered), "drop" (not applied, never answered), "raise" (applied, submit raises),
-- "raise-early" (not applied, submit raises), "slow" (answer after two polls), "block"
-- (refused, answered blocked).
function P.simulated(opts)
    opts = opts or {}
    local w = {name="simulated", cash=opts.cash or 0, cap=opts.cap or P.CASH_CAP, faults=opts.faults or {},
        answers={}, applied={}, log={}, polls={}}
    function w.caps() return {credit=true, debit=true, simulated=true} end
    function w.balance() return w.cash end
    function w.submit(req)
        assert(type(req) == "table" and type(req.id) == "string", "request")
        if w.applied[req.id] ~= nil then error("duplicate request id "..req.id) end
        local f = w.faults[req.id] or w.faults["*"]
        if f == "raise-early" or f == "drop" then
            w.applied[req.id] = false
            if f == "raise-early" then error("wallet bridge unavailable") end
            return "sent"
        end
        if f == "block" then w.applied[req.id], w.answers[req.id] = false, "blocked"; return "sent" end
        local ok = req.amount >= 1 and (req.dir == "in" and w.cash+req.amount <= w.cap
            or req.dir == "out" and w.cash >= req.amount)
        if ok then w.cash = w.cash+(req.dir == "in" and req.amount or -req.amount) end
        w.applied[req.id] = ok
        w.log[#w.log+1] = {id=req.id, dir=req.dir, amount=req.amount, ok=ok}
        if f ~= "lose" then w.answers[req.id] = ok and "paid" or "blocked" end
        if f == "raise" then error("reply lost") end
        return "sent"
    end
    function w.poll(id)
        local f = w.faults[id] or w.faults["*"]
        if f == "slow" then
            w.polls[id] = (w.polls[id] or 0)+1
            if w.polls[id] < 3 then return "pending" end
        end
        return w.answers[id] or "pending"
    end
    return w
end

-- Journal text -------------------------------------------------------------------------------
local function digest(text)
    local a, b = 0x811C9DC5, 0x6C8E9CF5
    for i = 1, #text do
        local c = text:byte(i)
        a = ((a ~ c)*0x01000193) & 0xFFFFFFFF
        b = ((b ~ c)*0x01000193 ~ (b >> 13)) & 0xFFFFFFFF
    end
    return ("%08x%08x"):format(a, b)
end
local function hex(s) return (s:gsub(".", function(c) return ("%02x"):format(c:byte()) end)) end
local function unhex(s)
    if #s % 2 ~= 0 or s:find("[^%x]") then return nil end
    return (s:gsub("%x%x", function(h) return string.char(tonumber(h, 16)) end))
end
local function int(v, lo, hi) return math.type(v) == "integer" and v >= (lo or 0) and v <= (hi or 999999999999) end
local function tok(v) return type(v) == "string" and #v >= 1 and #v <= 64 and v:match(NAME) ~= nil end

local STATES = {owed=true, sent=true, paid=true, granted=true, blocked=true, review=true}
local QF = {"owner", "session", "channel", "tick", "kind", "tier", "from", "slots", "credit", "debit",
    "payout", "charge", "id", "basis"}

-- A purchase quote is kept in the journal so a paid charge can still be granted after a reload.
local function quoteText(q)
    local t = {}
    for _, k in ipairs(QF) do
        local v = q[k]
        if k == "basis" then v = hex(v) end
        t[#t+1] = k.."="..(v == nil and "-" or tostring(v))
    end
    return table.concat(t, " ")
end
local function quoteOf(text)
    local q = {}
    for k, v in text:gmatch("(%a+)=(%S+)") do
        local text = {owner=1, session=1, channel=1, kind=1, id=1}
        if v ~= "-" then q[k] = k == "basis" and unhex(v) or text[k] and v or math.tointeger(tonumber(v)) end
    end
    for _, k in ipairs({"owner", "session", "channel", "kind", "id", "basis"}) do
        if type(q[k]) ~= "string" then return nil end
    end
    q.request = {kind=q.kind, tier=q.tier, pay="cash"}
    return q
end

function P.encode(j)
    local out = {("pay1 %s %s %s %d %d %d %d"):format(j.owner, j.save, j.adapter, j.legacy, j.sales, j.mark, j.seq)}
    for _, e in ipairs(j.entries) do
        out[#out+1] = ("e %s %s %s %d %s %s %s %s %s %d %d"):format(e.id, e.dir, e.kind, e.amount, e.state,
            e.quote, e.receipt or "-", e.site, e.session, e.attempt, e.tick)
        if e.q then out[#out+1] = "q "..e.id.." "..quoteText(e.q) end
    end
    local body = table.concat(out, "\n").."\n"
    return body.."end "..digest(body).."\n"
end

function P.decode(text)
    if type(text) ~= "string" then return nil, "journal missing" end
    local body, d = text:match("^(.*\n)end (%x+)\n$")
    if not body or digest(body) ~= d then return nil, "journal torn or edited" end
    local j = {entries={}}
    local byId = {}
    for line in body:gmatch("([^\n]*)\n") do
        if not j.owner then
            local o, s, a, l, sa, m, n = line:match("^pay1 (%S+) (%S+) (%S+) (%d+) (%d+) (%d+) (%d+)$")
            if not o then return nil, "journal torn or edited" end
            j.owner, j.save, j.adapter = o, s, a
            j.legacy, j.sales, j.mark, j.seq = math.tointeger(tonumber(l)), math.tointeger(tonumber(sa)),
                math.tointeger(tonumber(m)), math.tointeger(tonumber(n))
        elseif line:sub(1, 2) == "e " then
            local id, dir, kind, amount, state, quote, rec, site, sess, att, tick =
                line:match("^e (%S+) (%S+) (%S+) (%d+) (%S+) (%S+) (%S+) (%S+) (%S+) (%d+) (%d+)$")
            if not id or byId[id] or not STATES[state] or not (dir == "in" or dir == "out") then
                return nil, "journal torn or edited"
            end
            local e = {id=id, dir=dir, kind=kind, amount=math.tointeger(tonumber(amount)), state=state,
                quote=quote, receipt=rec ~= "-" and rec or nil, site=site, session=sess,
                attempt=math.tointeger(tonumber(att)), tick=math.tointeger(tonumber(tick))}
            j.entries[#j.entries+1], byId[id] = e, e
        else
            local id, rest = line:match("^q (%S+) (.+)$")
            local e = id and byId[id]
            if not e or e.q then return nil, "journal torn or edited" end
            e.q = quoteOf(rest)
            if not e.q then return nil, "journal torn or edited" end
        end
    end
    if not j.owner then return nil, "journal torn or edited" end
    return j
end

-- The session handle ---------------------------------------------------------------------------
-- opts = {shop, ledger, storage, cat (with prices), adapter, identity=function() -> {owner,
--   session, save, verified=true}, clock=function() -> ms, enable=bool}
local H = {}
H.__index = H

function P.open(opts)
    assert(opts.shop and opts.ledger and opts.storage and opts.cat and opts.identity, "payments options")
    return setmetatable({shop=opts.shop, ledger=opts.ledger, st=opts.storage, cat=opts.cat,
        adapter=opts.adapter or P.disabled(), identity=opts.identity, clock=opts.clock or function() return 0 end,
        enable=opts.enable == true, mode="off"}, H)
end

local function who(h)
    local ok, id = pcall(h.identity)
    if not ok or type(id) ~= "table" or id.verified ~= true or not tok(id.owner) or not tok(id.session)
        or not tok(id.save) then
        return nil
    end
    return id
end

-- Writes and reads back. "written", "unchanged" (old text still there) or "torn".
local function put(h, text, old)
    pcall(h.st.replace, P.JOURNAL, text)
    local back = h.st.read(P.JOURNAL)
    if back == text then return "written" end
    if back == old then return "unchanged" end
    return "torn"
end

function H:lock(why)
    self.review = self.review or why
    self.mode = "review"
    return nil, "payments need review: "..why
end

-- Persist the journal. Anything but a confirmed write stops further wallet requests.
function H:save()
    local text = P.encode(self.j)
    if text == self.text then return true end
    local r = put(self, text, self.text)
    if r == "written" then self.text = text; return true end
    if r == "unchanged" then
        -- Nothing landed: continue from the stored journal, never from memory.
        self.j = assert(P.decode(self.text))
        return nil, "journal not saved"
    end
    return self:lock("journal write uncertain")
end

local function serialOf(rid) return math.tointeger(tonumber((rid or ""):match(":(%d+)$"))) end

-- Bucket accounting over committed ledger receipts newer than the journal mark. A payout
-- receipt becomes one owed entry. Debits draw legacy first, then club-held sales, then quest.
function H:reconcile(ctx)
    local s, j = self.view.state, self.j
    local list = {}
    for _, r in ipairs(s.receipts) do
        local n = serialOf(r.id)
        if n and n > j.mark then list[#list+1] = {n=n, r=r} end
    end
    table.sort(list, function(a, b) return a.n < b.n end)
    for _, x in ipairs(list) do
        local r = x.r
        if r.kind == "withdraw" then
            -- quest credit, paid out below
        elseif r.debit > 0 then
            local d = r.debit
            local a = math.min(d, j.legacy); j.legacy = j.legacy-a; d = d-a
            local b = math.min(d, j.sales); j.sales = j.sales-b
        elseif r.credit > 0 and r.kind == "sell" then
            j.sales = j.sales+r.credit
        end
        local payout = r.payout or 0
        if payout > 0 then
            local found
            for _, e in ipairs(j.entries) do if e.receipt == r.id then found = true end end
            if not found then
                j.seq = j.seq+1
                j.entries[#j.entries+1] = {id="p"..j.seq, dir="in", kind=r.kind, amount=payout, state="owed",
                    quote=r.quote, receipt=r.id, site=ctx and ctx.site or "-", session=s.session, attempt=0, tick=0}
            end
        end
        j.mark = x.n
    end
    -- A ViceMenu claim pays out all pending without a receipt; clamp the labels, legacy first.
    local over = j.legacy+j.sales-s.pending
    if over > 0 then
        local a = math.min(over, j.legacy); j.legacy = j.legacy-a
        j.sales = math.max(0, j.sales-(over-a))
    end
    -- Settled entries leave once their receipt has left the ledger.
    local present = {}
    for _, r in ipairs(s.receipts) do present[r.id] = true end
    local keep = {}
    for _, e in ipairs(j.entries) do
        local done = e.state == "paid" and e.dir == "in" or e.state == "granted" or e.state == "blocked"
        if not (done and #j.entries > P.MAX_ENTRIES/2 and not present[e.receipt or ""]) then keep[#keep+1] = e end
    end
    j.entries = keep
    if #j.entries > P.MAX_ENTRIES then return self:lock("journal full") end
    return self:save()
end

function H:reload()
    local id = who(self)
    if not id then return self:lock("owner unknown") end
    if self.id and (id.owner ~= self.id.owner or id.save ~= self.id.save) then
        self.halted = "owner changed"
        return nil, self.halted
    end
    local v, why = self.ledger.load(self.st, self.cat, {owner=id.owner, session=id.session, verified=true})
    if not v or v.locked then return nil, v and v.locked or why end
    self.view = v
    return v
end

-- Load or enrol. Returns the handle's mode: "off", "on" or "review", and a reason.
function H:load()
    local id = who(self)
    if not id then return "off", "owner unknown" end
    local caps = self.adapter.caps()
    local raw = self.st.read(P.JOURNAL)
    if raw == nil and not (self.enable and (caps.credit or caps.debit)) then return "off", caps.why end
    local v, why = self.ledger.load(self.st, self.cat, {owner=id.owner, session=id.session, verified=true})
    if not v then return "off", why end
    if v.locked then return "off", v.locked end
    self.id, self.view = id, v
    if raw == nil then
        -- Enrol: today's Club credit stays labelled legacy. Earlier receipts were settled in credit.
        self.j = {owner=id.owner, save=id.save, adapter=self.adapter.name, legacy=v.state.pending, sales=0,
            mark=v.state.serial, seq=0, entries={}}
        self.text = nil
        local ok, err = self:save()
        if not ok then return "off", err end
    else
        local j, jwhy = P.decode(raw)
        if not j then self.mode = "review"; self.review = jwhy; return "review", jwhy end
        if j.owner ~= id.owner then return "off", "journal belongs to another owner" end
        if j.save ~= id.save then return "off", "journal belongs to another save" end
        self.j, self.text = j, raw
        if j.adapter ~= self.adapter.name then
            for _, e in ipairs(j.entries) do
                if e.state == "sent" or e.state == "paid" and e.dir == "out" then
                    self:lock("adapter changed with a payment open"); return "review", self.review
                end
            end
            j.adapter = self.adapter.name
        end
        for _, e in ipairs(j.entries) do
            if e.state == "review" then self:lock("entry "..e.id.." needs review"); return "review", self.review end
        end
    end
    self.mode = "on"
    local ok, err = self:reconcile()
    if not ok then return self.mode, err end
    -- A request sent by an earlier process gets one poll. No answer means review, never a resend.
    for _, e in ipairs(self.j.entries) do
        if e.state == "sent" and e.session ~= id.session then self:answer(e, true) end
    end
    self:step()
    return self.mode, self.review
end

local function inFlight(j)
    for _, e in ipairs(j.entries) do
        if e.state == "sent" or e.state == "paid" and e.dir == "out" then return e end
    end
end

function H:check()
    if self.mode ~= "on" then return nil, self.review and ("payments need review: "..self.review) or "story money off" end
    if self.halted then return nil, self.halted end
    local id = who(self)
    if not id or id.owner ~= self.id.owner or id.save ~= self.id.save then
        self.halted = "owner changed"
        return nil, self.halted
    end
    if id.session ~= self.id.session then self.halted = "session changed"; return nil, self.halted end
    return id
end

local function reqId(h, e) return h.j.owner..":"..e.id..":"..e.attempt end

-- Records "sent", reads it back, then asks the wallet. Never asks before the record is durable.
function H:send(e)
    e.state, e.attempt, e.tick = "sent", e.attempt+1, self.clock()
    local ok, why = self:save()
    if not ok then return nil, why end
    local done, r, rwhy = pcall(self.adapter.submit, {id=reqId(self, e), dir=e.dir, amount=e.amount,
        owner=self.j.owner, save=self.j.save})
    if done and r == "blocked" then return self:settle(e, "blocked", rwhy) end
    -- "sent", an error or anything else: only the poll can tell, within the deadline.
    return true
end

function H:settle(e, result, why)
    if result == "paid" then
        e.state = "paid"
    elseif result == "blocked" then
        -- Definitely not paid. A payout stays owed for a later retry; a purchase is simply off.
        e.state = e.dir == "in" and "owed" or "blocked"
        self.notice = why or "wallet refused the payment"
    else
        e.state = "review"
        local ok = self:save()
        self:lock("payment "..e.id.." outcome unknown")
        return nil, self.review
    end
    return self:save()
end

function H:answer(e, final)
    local done, r = pcall(self.adapter.poll, reqId(self, e))
    if not done then r = "review" end
    if r == "paid" or r == "blocked" or r == "review" then return self:settle(e, r) end
    if final or self.clock()-e.tick > P.WAIT_MS then return self:settle(e, "review") end
    return true
end

-- Grants a paid purchase through the ledger. Idempotent through the shop's quote ids.
function H:grant(e, id)
    local v, why = self:reload()
    if not v then return nil, why end
    for _, r in ipairs(v.state.receipts) do
        if r.quote == e.quote then e.state, e.receipt = "granted", r.id; return self:reconcile() end
    end
    local ctx = {owner=id.owner, session=id.session, channel=e.q.channel, tick=self.clock(),
        minute=self.minute, payment={quote=e.quote, amount=e.amount, status="paid", id=reqId(self, e)}}
    local nv, receipt = self.ledger.confirm(self.st, self.cat, v, e.q, ctx)
    if nv then
        self.view, e.state, e.receipt = nv, "granted", receipt.id
        return self:reconcile()
    end
    if tostring(receipt):match("^uncertain") or receipt == "ambiguous write" or receipt == "stale snapshot"
        or receipt == "game clock unknown" then
        return nil, receipt   -- try again next step; the paid charge is kept
    end
    e.state = "review"
    self:save()
    return self:lock("paid "..e.id.." could not be granted: "..tostring(receipt))
end

-- Advances open payments. Call once per frame or tick. minute is the game minute (passes).
function H:step(minute)
    if minute then self.minute = minute end
    local id = self:check()
    if not id then return nil end
    for _, e in ipairs(self.j.entries) do
        if e.state == "sent" then
            local ok = self:answer(e)
            if not ok then return nil end
        end
        if e.state == "paid" and e.dir == "out" then self:grant(e, id) end
    end
    if not inFlight(self.j) and self.adapter.caps().credit then
        for _, e in ipairs(self.j.entries) do
            if e.state == "owed" and not self.notice then return self:send(e) end
        end
    end
    return true
end

-- Shop actions ------------------------------------------------------------------------------
-- ctx is the shop context (owner, session, channel, tick, minute, proximity) plus save and site.
function H:bound(ctx)
    local id, why = self:check()
    if not id then return nil, why end
    if type(ctx) ~= "table" or ctx.owner ~= id.owner or ctx.session ~= id.session or ctx.save ~= id.save
        or not tok(ctx.site) then
        return nil, "unknown context"
    end
    if ctx.channel == "shop" and (type(ctx.proximity) ~= "table" or ctx.proximity.supplier ~= ctx.site) then
        return nil, "wrong site"
    end
    if inFlight(self.j) then return nil, "payment in progress" end
    local v, lwhy = self:reload()
    if not v then return nil, lwhy end
    local ok, rwhy = self:reconcile(ctx)
    if not ok then return nil, rwhy end
    return id
end

-- Pass or upgrade paid with story money. request = {kind="pass", tier=n} | {kind="upgrade"}.
function H:buy(request, ctx)
    local id, why = self:bound(ctx)
    if not id then return nil, why end
    if not self.adapter.caps().debit then return nil, "story money purchases unavailable" end
    local q
    q, why = self.ledger.quote(self.view, self.cat, ctx, {kind=request.kind, tier=request.tier, pay="cash"})
    if not q then return nil, why end
    local cash = self.adapter.balance()
    if not int(cash) then return nil, "wallet unavailable" end
    if cash < q.charge then return nil, "not enough money" end
    local j = self.j
    j.seq = j.seq+1
    local e = {id="p"..j.seq, dir="out", kind=q.kind, amount=q.charge, state="owed", quote=q.id,
        site=ctx.site, session=id.session, attempt=0, tick=0, q=q}
    j.entries[#j.entries+1] = e
    self.minute = ctx.minute
    local ok, err = self:send(e)
    if not ok then return nil, err end
    return e
end

-- Sale paid out to the player. The fish leave the cooler in the ledger first.
function H:sell(ids, ctx)
    return self:credit(ctx, {kind="sell", ids=ids, pay="cash"})
end

-- Quest credit withdrawn as cash at the supplier.
function H:withdraw(amount, ctx)
    local id, why = self:bound(ctx)
    if not id then return nil, why end
    if not int(amount, 1) or amount > self:summary().quest then return nil, "more than your quest credit" end
    return self:credit(ctx, {kind="withdraw", amount=amount, pay="cash"}, true)
end

function H:credit(ctx, request, bound)
    if not bound then
        local id, why = self:bound(ctx)
        if not id then return nil, why end
    end
    if not self.adapter.caps().credit then return nil, "story money payouts unavailable" end
    local q, why = self.ledger.quote(self.view, self.cat, ctx, request)
    if not q then return nil, why end
    if self:summary().cash and self:summary().cash+q.payout > P.CASH_CAP then return nil, "make room in your wallet first" end
    local v, receipt = self.ledger.confirm(self.st, self.cat, self.view, q, ctx)
    if not v then
        -- Reload decides; reconcile picks up a receipt that did land.
        self:reload()
        if self.view then self:reconcile(ctx) end
        return nil, receipt
    end
    self.view = v
    local ok, err = self:reconcile(ctx)
    if not ok then return nil, err end
    self.notice = nil
    self:step()
    for _, e in ipairs(self.j.entries) do if e.receipt == receipt.id then return e, receipt end end
    return nil, "payout not recorded"
end

-- The counter host calls this after committing a counter sale (see P.counter_shop).
function H:refresh(ctx)
    local id, why = self:check()
    if not id then return nil, why end
    local v, lwhy = self:reload()
    if not v then return nil, lwhy end
    local ok, err = self:reconcile(ctx)
    if not ok then return nil, err end
    self.notice = nil
    return self:step()
end

function H:summary()
    local j, s = self.j, self.view and self.view.state
    if not j or not s then return {mode=self.mode, review=self.review} end
    local owed, open = 0, 0
    for _, e in ipairs(j.entries) do
        if e.dir == "in" and (e.state == "owed" or e.state == "sent") then owed = owed+e.amount end
        if e.state ~= "paid" and e.state ~= "granted" and e.state ~= "blocked" then open = open+1 end
    end
    local caps = self.adapter.caps()
    return {mode=self.mode, review=self.review, halted=self.halted, pending=s.pending, legacy=j.legacy,
        sales=j.sales, quest=math.max(0, s.pending-j.legacy-j.sales), owed=owed, open=open,
        cash=self.adapter.balance(), simulated=caps.simulated == true,
        label=caps.simulated and "SIMULATED story money" or nil}
end

-- The shop module as the counter should see it while cash sales are on: every sale request is
-- paid out in story money. Passes and upgrades stay on Club credit at the counter until N05
-- wires H:buy into it.
function P.counter_shop(shop)
    local proxy = setmetatable({}, {__index=shop})
    function proxy.quote(s, cat, ctx, req)
        if type(req) == "table" and req.kind == "sell" then
            req = {kind="sell", ids=req.ids, pay="cash"}
        end
        return shop.quote(s, cat, ctx, req)
    end
    return proxy
end

-- Progression model --------------------------------------------------------------------------
-- A planning model, not gameplay: tier-1 sales at the cheapest-to-dearest guide average, the
-- Club contract cycle (3 landings $75, 2 landings $120, then a 5 lb fish taking `heavy`
-- landings, $150), 10 XP per landing. Returns landings to milestones from zero cash.
function P.progression(shop, cat, opts)
    opts = opts or {}
    local heavy = opts.heavy or 3
    local cash, quest, landings, cooler = opts.cash or 0, 0, 0, 0
    local cycle = {{3, 75}, {2, 120}, {heavy, 150}}
    local stage, progress = 1, 0
    local sum, n = 0, 0
    for key, g in pairs(cat.guide) do
        if g.tier == 1 then sum, n = sum+shop.sale_price(cat, key), n+1 end
    end
    local fish = sum//n
    local shore, up9 = shop.licence_price(cat, 1), shop.upgrade_cost(cat, 6)
    local out = {fish=fish, shore=shore, upgrade=up9}
    local pass, capacity, spent, earned = false, 6, 0, 0
    while landings < 400 and not (out.recovered and out.nine) do
        landings = landings+1
        progress = progress+1
        if progress >= cycle[stage][1] then
            quest, progress, stage = quest+cycle[stage][2], 0, stage % #cycle+1
        end
        if pass then
            cooler = cooler+1
            if cooler >= capacity then
                cash, earned, cooler = cash+cooler*fish, earned+cooler*fish, 0
                out.trip = out.trip or landings
            end
        end
        if not pass and landings*shop.XP_PER_FISH >= shop.licences[1].xp then
            if cash < shore and quest >= shore-cash then
                quest, cash = quest-(shore-cash), shore     -- withdraw quest credit at the supplier
            end
            if cash >= shore then
                cash, pass, spent = cash-shore, true, shore
                out.shore_at = landings
            end
        end
        if pass and not out.recovered and earned >= spent then out.recovered = landings end
        if pass and capacity == 6 and cash+quest >= up9 then
            local from = math.min(cash, up9)
            cash, quest = cash-from, quest-(up9-from)
            capacity, spent = 9, spent+up9
            out.nine = landings
        end
    end
    return out
end

return P
