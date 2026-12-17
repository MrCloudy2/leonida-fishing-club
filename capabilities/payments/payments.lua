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
-- adapter.submit(req) -> "sent" | "blocked"[, why]   req = {id, dir="in"|"out", amount, owner, save, ref}
-- adapter.poll(id) -> "paid" | "blocked" | "pending" | "review", echo of the booked terms
--   (req fields id, dir, amount, owner, save, ref). An answer whose echo differs is not trusted.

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

-- SIMULATION. An in-memory pocket that behaves like an id-keyed game wallet: integer cash, a
-- $20,000 cap, one booking per request id, answers on poll that echo the booked terms. A
-- repeated id is never booked again and keeps its first terms. It survives "restarts" when the
-- same table is passed again, like the game's wallet. faults[id or "*"] = "lose" (booked, never
-- answered), "drop" (not booked, never answered), "raise" (booked, submit raises),
-- "raise-early" (not booked, submit raises), "slow" (answer after two polls), "block"
-- (refused, answered blocked).
local TERMS = {"id", "dir", "amount", "owner", "save", "ref"}
function P.simulated(opts)
    opts = opts or {}
    local w = {name="simulated", cash=opts.cash or 0, cap=opts.cap or P.CASH_CAP, faults=opts.faults or {},
        answers={}, booked={}, log={}, polls={}, repeats=0}
    function w.caps() return {credit=true, debit=true, simulated=true} end
    function w.balance() return w.cash end
    function w.submit(req)
        assert(type(req) == "table" and type(req.id) == "string", "request")
        if w.booked[req.id] then w.repeats = w.repeats+1; return "sent" end
        local terms = {}
        for _, k in ipairs(TERMS) do terms[k] = req[k] end
        w.booked[req.id] = terms
        local f = w.faults[req.id] or w.faults["*"]
        if f == "raise-early" or f == "drop" then
            if f == "raise-early" then error("wallet bridge unavailable") end
            return "sent"
        end
        if f == "block" then w.answers[req.id] = "blocked"; return "sent" end
        local ok = req.amount >= 1 and (req.dir == "in" and w.cash+req.amount <= w.cap
            or req.dir == "out" and w.cash >= req.amount)
        if ok then w.cash = w.cash+(req.dir == "in" and req.amount or -req.amount) end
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
        return w.answers[id] or "pending", w.booked[id]
    end
    return w
end

-- Journal text -------------------------------------------------------------------------------
-- payments.txt: header, entries, a digest line. payments-anchor.txt names the last committed
-- revision. A missing, older, forked or edited journal locks, as in the shop ledger.
local function digest(text)
    local a, b = 0x811C9DC5, 0x6C8E9CF5
    for i = 1, #text do
        local c = text:byte(i)
        a = ((a ~ c)*0x01000193) & 0xFFFFFFFF
        b = ((b ~ c)*0x01000193 ~ (b >> 13)) & 0xFFFFFFFF
    end
    return ("%08x%08x"):format(a, b)
end
P.ANCHOR = "payments-anchor.txt"
local ZERO = ("0"):rep(16)
local function hex(s) return (s:gsub(".", function(c) return ("%02x"):format(c:byte()) end)) end
local function unhex(s)
    if #s % 2 ~= 0 or s:find("[^%x]") then return nil end
    return (s:gsub("%x%x", function(h) return string.char(tonumber(h, 16)) end))
end
local function int(v, lo, hi) return math.type(v) == "integer" and v >= (lo or 0) and v <= (hi or 999999999999) end
local function tok(v) return type(v) == "string" and #v >= 1 and #v <= 64 and v:match(NAME) ~= nil end

local STATES = {owed=true, sent=true, paid=true, granted=true, blocked=true, review=true}
local QF = {"owner", "session", "channel", "tick", "kind", "tier", "from", "slots", "credit", "debit",
    "payout", "charge", "site", "generation", "id", "basis"}
local QTEXT = {owner=1, session=1, channel=1, kind=1, id=1, site=1}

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
        if v ~= "-" then q[k] = k == "basis" and unhex(v) or QTEXT[k] and v or math.tointeger(tonumber(v)) end
    end
    for _, k in ipairs({"owner", "session", "channel", "kind", "id", "basis"}) do
        if type(q[k]) ~= "string" then return nil end
    end
    q.request = {kind=q.kind, tier=q.tier, pay="cash"}
    return q
end

function P.encode(j)
    local out = {("pay2 %s %s %s %s %d %s %d %d %d %d"):format(j.owner, j.save, j.adapter, j.epoch, j.rev, j.prev,
        j.legacy, j.sales, j.mark, j.seq)}
    for _, e in ipairs(j.entries) do
        out[#out+1] = ("e %s %s %s %d %s %s %s %s %d %s %d %d"):format(e.id, e.dir, e.kind, e.amount, e.state,
            e.quote, e.receipt or "-", e.site, e.generation, e.session, e.attempt, e.tick)
        if e.q then out[#out+1] = "q "..e.id.." "..quoteText(e.q) end
    end
    local body = table.concat(out, "\n").."\n"
    return body.."end "..digest(body).."\n"
end

local function n(v) return math.tointeger(tonumber(v)) end
function P.decode(text)
    if type(text) ~= "string" then return nil, "journal missing" end
    local body, d = text:match("^(.*\n)end (%x+)\n$")
    if not body or digest(body) ~= d then return nil, "journal torn or edited" end
    local j = {entries={}}
    local byId = {}
    for line in body:gmatch("([^\n]*)\n") do
        if not j.owner then
            local o, s, a, ep, rev, prev, l, sa, m, sq =
                line:match("^pay2 (%S+) (%S+) (%S+) (%x+) (%d+) (%x+) (%d+) (%d+) (%d+) (%d+)$")
            if not o then return nil, "journal torn or edited" end
            j.owner, j.save, j.adapter, j.epoch, j.prev = o, s, a, ep, prev
            j.rev, j.legacy, j.sales, j.mark, j.seq = n(rev), n(l), n(sa), n(m), n(sq)
        elseif line:sub(1, 2) == "e " then
            local id, dir, kind, amount, state, quote, rec, site, gen, sess, att, tick =
                line:match("^e (%S+) (%S+) (%S+) (%d+) (%S+) (%S+) (%S+) (%S+) (%d+) (%S+) (%d+) (%d+)$")
            if not id or byId[id] or not STATES[state] or not (dir == "in" or dir == "out") then
                return nil, "journal torn or edited"
            end
            local e = {id=id, dir=dir, kind=kind, amount=n(amount), state=state, quote=quote,
                receipt=rec ~= "-" and rec or nil, site=site, generation=n(gen), session=sess,
                attempt=n(att), tick=n(tick)}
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

local function anchorText(j, text) return ("anchor pay2 %s %s %s %d %s\n"):format(j.owner, j.save, j.epoch, j.rev, digest(text)) end
local function anchorOf(raw)
    if type(raw) ~= "string" then return nil end
    local o, s, ep, rev, d = raw:match("^anchor pay2 (%S+) (%S+) (%x+) (%d+) (%x+)\n$")
    if not o then return false end
    return {owner=o, save=s, epoch=ep, rev=n(rev), digest=d}
end

-- The session handle ---------------------------------------------------------------------------
-- opts = {shop, ledger, storage, cat (with prices), adapter, identity=function() -> {owner,
--   session, save, verified=true}, clock=function() -> ms, enable=bool, live_site=function(site,
--   generation) -> bool (the N03 registry check, optional)}
local H = {}
H.__index = H

function P.open(opts)
    assert(opts.shop and opts.ledger and opts.storage and opts.cat and opts.identity, "payments options")
    return setmetatable({shop=opts.shop, ledger=opts.ledger, st=opts.storage, cat=opts.cat,
        adapter=opts.adapter or P.disabled(), identity=opts.identity, clock=opts.clock or function() return 0 end,
        enable=opts.enable == true, live_site=opts.live_site, mode="off"}, H)
end

-- The current identity, copied by value.
local function who(h)
    local ok, id = pcall(h.identity)
    if not ok or type(id) ~= "table" or id.verified ~= true or not tok(id.owner) or not tok(id.session)
        or not tok(id.save) then
        return nil
    end
    return {owner=id.owner, session=id.session, save=id.save}
end

local function lock(h, why)
    h.review = h.review or why
    h.mode = "review"
    return nil, "payments need review: "..why
end

-- Persists the journal as the next revision. Compare-and-swap on both files: a handle whose
-- texts are no longer the stored ones stops without writing. The anchor follows the journal.
local function save(h)
    local j = h.j
    local old = h.text
    if h.st.read(P.JOURNAL) ~= old or h.st.read(P.ANCHOR) ~= h.anchorText then
        h.halted = "stale payments handle"
        return lock(h, "journal changed under this handle")
    end
    if old and P.encode(j) == old then return true end   -- nothing changed, no new revision
    -- Never let the journal run two revisions ahead of its anchor: repair a lagging one first.
    if old and h.anchorText ~= anchorText(j, old) then
        local fix = anchorText(j, old)
        pcall(h.st.replace, P.ANCHOR, fix)
        if h.st.read(P.ANCHOR) ~= fix then return lock(h, "payments anchor write failed") end
        h.anchorText = fix
    end
    j.rev, j.prev = (old and j.rev+1 or 1), old and digest(old) or ZERO
    local text = P.encode(j)
    pcall(h.st.replace, P.JOURNAL, text)
    local back = h.st.read(P.JOURNAL)
    if back ~= text then
        if back == old then
            -- Nothing landed: continue from the stored journal, never from memory.
            if old then h.j = assert(P.decode(old)) end
            return nil, "journal not saved"
        end
        return lock(h, "journal write uncertain")
    end
    h.text = text
    local a = anchorText(j, text)
    pcall(h.st.replace, P.ANCHOR, a)
    -- Only the new anchor or its verified predecessor can recover this revision.
    -- Do not submit a wallet request if a restart would reject the pair.
    local backAnchor = h.st.read(P.ANCHOR)
    if backAnchor ~= a and (not old or backAnchor ~= h.anchorText) then
        return lock(h, "payments anchor write uncertain")
    end
    h.anchorText = backAnchor
    return true
end

local function serialOf(rid) return n((rid or ""):match(":(%d+)$")) end

-- Bucket accounting over committed ledger receipts newer than the journal mark. A payout
-- receipt becomes one owed entry. Debits draw legacy first, then club-held sales, then quest.
-- A ledger older than the journal, or receipts missing between the mark and the newest
-- receipt, lock: a payout could otherwise be lost or paid twice.
local function reconcile(h, ctx)
    local s, j = h.view.state, h.j
    if s.serial < j.mark then return lock(h, "ledger older than payments journal") end
    local list = {}
    for _, r in ipairs(s.receipts) do
        local k = serialOf(r.id)
        if k and k > j.mark then list[#list+1] = {n=k, r=r} end
    end
    table.sort(list, function(a, b) return a.n < b.n end)
    if #list > 0 and list[1].n ~= j.mark+1 or s.serial > j.mark and #list == 0 then
        return lock(h, "ledger receipts missing since the journal")
    end
    for i, x in ipairs(list) do
        if i > 1 and x.n ~= list[i-1].n+1 then return lock(h, "ledger receipts missing since the journal") end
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
                local p = ctx and ctx.proximity or {}
                j.entries[#j.entries+1] = {id="p"..j.seq, dir="in", kind=r.kind, amount=payout, state="owed",
                    quote=r.quote, receipt=r.id, site=p.site or "-", generation=p.generation or 0,
                    session=s.session, attempt=0, tick=0}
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
    if #j.entries > P.MAX_ENTRIES then return lock(h, "journal full") end
    return save(h)
end

local function reload(h)
    local id = who(h)
    if not id or id.owner ~= h.id.owner or id.save ~= h.id.save or id.session ~= h.id.session then
        h.halted = "owner changed"
        return nil, h.halted
    end
    local v, why = h.ledger.load(h.st, h.cat, {owner=id.owner, session=id.session, verified=true})
    if not v or v.locked then return nil, v and v.locked or why end
    h.view = v
    return v
end

-- Checks the stored journal against its anchor. Returns journal or nil, reason.
local function inspect(raw, rawAnchor)
    local a = anchorOf(rawAnchor)
    if raw == nil and a == nil then return nil end
    if raw == nil then return false, "payments journal missing" end
    if not a then return false, a == nil and "payments anchor missing" or "payments anchor unreadable" end
    local j, why = P.decode(raw)
    if not j then return false, why end
    if j.owner ~= a.owner or j.save ~= a.save or j.epoch ~= a.epoch then return false, "journal and anchor disagree" end
    if j.rev == a.rev and digest(raw) == a.digest then return j end
    if j.rev == a.rev+1 and j.prev == a.digest then return j end   -- the anchor write was lost
    if j.rev < a.rev then return false, "older journal than anchor" end
    return false, "competing payments journal"
end

local answer
-- Opens the stored journal. Never enrols: a first enrolment is the explicit H:enrol().
-- The ledger keeps the enrolment epoch (state.pay) as evidence independent of payments.txt and
-- its anchor, so losing both files after a debit locks instead of starting a fresh journal.
-- Returns the handle's mode: "off", "on" or "review", and a reason.
function H:load(enrolling)
    local id = who(self)
    if not id then return "off", "owner unknown" end
    local caps = self.adapter.caps()
    -- Disabled, or an adapter that can move no money: no writes and no wallet calls at all.
    if not self.enable or not (caps.credit or caps.debit) then return "off", caps.why or "story money off" end
    local raw, rawAnchor = self.st.read(P.JOURNAL), self.st.read(P.ANCHOR)
    local j, jwhy = inspect(raw, rawAnchor)
    if j == false then self.mode, self.review = "review", jwhy; return "review", jwhy end
    if j and j.owner ~= id.owner then return "off", "journal belongs to another owner" end
    if j and j.save ~= id.save then return "off", "journal belongs to another save" end
    local v, why = self.ledger.load(self.st, self.cat, {owner=id.owner, session=id.session, verified=true})
    if not v then return "off", why end
    if v.locked then return "off", v.locked end
    self.id, self.view = id, v
    self.text, self.anchorText = raw, rawAnchor
    if not j then
        if v.state.pay ~= nil and not enrolling then
            self.mode, self.review = "review", "payments journal missing"
            return "review", self.review
        end
        -- Cash receipts in the ledger mean an earlier journal existed: never start again.
        for _, r in ipairs(v.state.receipts) do
            if r.payout or r.charge or r.kind == "withdraw" then
                self.mode, self.review = "review", "payments journal missing"
                return "review", self.review
            end
        end
        if not enrolling then return "off", "not enrolled" end
        return "enrol"
    end
    if j.epoch ~= v.state.pay then
        self.mode, self.review = "review", "journal and ledger enrolment disagree"
        return "review", self.review
    end
    self.j = j
    if j.adapter ~= self.adapter.name then
        for _, e in ipairs(j.entries) do
            if e.state == "sent" or e.state == "paid" and e.dir == "out" then
                lock(self, "adapter changed with a payment open"); return "review", self.review
            end
        end
        j.adapter = self.adapter.name
    end
    for _, e in ipairs(j.entries) do
        if e.state == "review" then lock(self, "entry "..e.id.." needs review"); return "review", self.review end
    end
    self.mode = "on"
    local ok, err = reconcile(self)
    if not ok then return self.mode, err end
    -- A request sent by an earlier process gets one poll. No answer means review, never a resend.
    for _, e in ipairs(self.j.entries) do
        if e.state == "sent" and e.session ~= id.session then answer(self, e, true) end
    end
    self:step()
    return self.mode, self.review
end

-- First-time enrolment, only on an explicit player action. The epoch goes into the ledger
-- first, then the journal. A journal write that fails after the ledger step leaves the
-- ledger enrolled without a journal: that locks for manual review and is never redone.
function H:enrol()
    local mode, why = self:load(true)
    if mode ~= "enrol" then return mode, mode == "on" and "already enrolled" or why end
    local id, v = self.id, self.view
    if v.state.claim ~= "idle" then return "off", "wallet claim pending" end
    local epoch = digest(table.concat({id.owner, id.save, id.session, tostring(self.clock()), v.revision, v.text}, "\n"))
    local nv, ewhy = self.ledger.enrol(self.st, self.cat, v, epoch)
    if not nv then
        local back = self.ledger.load(self.st, self.cat, {owner=id.owner, session=id.session, verified=true})
        if back and not back.locked and back.state.pay == nil then return "off", ewhy end
        self.mode, self.review = "review", "enrolment uncertain"
        return "review", self.review
    end
    self.view = nv
    -- Today's Club credit stays labelled legacy. Earlier receipts were settled in credit.
    -- The epoch makes every request id of this journal new to the wallet.
    self.j = {owner=id.owner, save=id.save, adapter=self.adapter.name, rev=0, prev=ZERO, epoch=epoch,
        legacy=nv.state.pending, sales=0, mark=nv.state.serial, seq=0, entries={}}
    local ok, err = save(self)
    if not ok then
        self.mode, self.review = "review", self.review or "enrolment journal not saved"
        return "review", err
    end
    self.mode = "on"
    return "on"
end

local function inFlight(j)
    for _, e in ipairs(j.entries) do
        if e.state == "sent" or e.state == "paid" and e.dir == "out" then return e end
    end
end

-- Callers get copies; the handle acts only on the journal as stored. Before every step or
-- action the stored texts must still be the ones this handle wrote, and the working journal
-- is decoded again from them, so a changed table in memory cannot grant or resend anything.
local function copy(t)
    if type(t) ~= "table" then return t end
    local c = {}
    for k, v in pairs(t) do c[k] = copy(v) end
    return c
end
local function durable(h)
    if h.mode ~= "on" then return nil end
    if h.st.read(P.JOURNAL) ~= h.text or h.st.read(P.ANCHOR) ~= h.anchorText then
        h.halted = "stale payments handle"
        return lock(h, "journal changed under this handle")
    end
    local j = P.decode(h.text)
    if not j then return lock(h, "journal torn or edited") end
    h.j = j
    return j
end

-- A copy of one stored entry, by id.
function H:entry(id)
    for _, e in ipairs(self.j and self.j.entries or {}) do if e.id == id then return copy(e) end end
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
    local ok, why = durable(self)
    if not ok then return nil, why end
    return id
end

-- The exact terms of one wallet request. The id is new for every journal, entry and attempt.
local function terms(h, e)
    return {id=h.j.epoch..":"..e.id..":"..e.attempt, dir=e.dir, amount=e.amount, owner=h.j.owner, save=h.j.save,
        ref=e.receipt or e.quote}
end

local function settle(h, e, result, why)
    if result == "paid" then
        e.state = "paid"
    elseif result == "blocked" then
        -- Definitely not paid. A payout stays owed for a later retry; a purchase is simply off.
        e.state = e.dir == "in" and "owed" or "blocked"
        h.notice = why or "wallet refused the payment"
    else
        e.state = "review"
        save(h)
        lock(h, "payment "..e.id.." outcome unknown")
        return nil, h.review
    end
    return save(h)
end

-- Records "sent", reads it back, then asks the wallet. Never asks before the record is durable.
local function send(h, e)
    e.state, e.attempt, e.tick = "sent", e.attempt+1, h.clock()
    local ok, why = save(h)
    if not ok then return nil, why end
    local done, r, rwhy = pcall(h.adapter.submit, terms(h, e))
    if done and r == "blocked" then return settle(h, e, "blocked", rwhy) end
    -- "sent", an error or anything else: only the poll can tell, within the deadline.
    return true
end

-- An answer counts only if the wallet echoes exactly the terms this entry sent.
answer = function(self, e, final)
    local want = terms(self, e)
    local done, r, echo = pcall(self.adapter.poll, want.id)
    if not done then r = "review" end
    if r == "paid" or r == "blocked" then
        local same = type(echo) == "table"
        for _, k in ipairs(TERMS) do same = same and echo[k] == want[k] end
        if not same then r = "review" end
    end
    if r == "paid" or r == "blocked" or r == "review" then return settle(self, e, r) end
    if final or self.clock()-e.tick > P.WAIT_MS then return settle(self, e, "review") end
    return true
end

-- Grants a paid purchase through the ledger. Idempotent through the shop's quote ids.
local function grant(h, e, id)
    -- Only an entry that is stored as paid, with the terms it was charged under, is granted.
    local stored
    for _, x in ipairs(assert(P.decode(h.text)).entries) do if x.id == e.id then stored = x end end
    if h.mode ~= "on" or not stored or stored.state ~= "paid" or stored.dir ~= "out" or stored.amount ~= e.amount
        or stored.quote ~= e.quote or not stored.q or stored.q.id ~= e.quote or stored.q.charge ~= e.amount then
        return nil, "not paid"
    end
    local v, why = reload(h)
    if not v then return nil, why end
    for _, r in ipairs(v.state.receipts) do
        if r.quote == e.quote then e.state, e.receipt = "granted", r.id; return reconcile(h) end
    end
    local ctx = {owner=id.owner, session=id.session, channel=e.q.channel, tick=h.clock(),
        minute=h.minute, payment={quote=e.quote, amount=e.amount, status="paid", id=terms(h, e).id}}
    local nv, receipt = h.ledger.confirm(h.st, h.cat, v, e.q, ctx)
    if nv then
        h.view, e.state, e.receipt = nv, "granted", receipt.id
        return reconcile(h)
    end
    if tostring(receipt):match("^uncertain") or receipt == "ambiguous write" or receipt == "stale snapshot"
        or receipt == "game clock unknown" then
        return nil, receipt   -- try again next step; the paid charge is kept
    end
    e.state = "review"
    save(h)
    return lock(h, "paid "..e.id.." could not be granted: "..tostring(receipt))
end

-- Advances open payments. Call once per frame or tick. minute is the game minute (passes).
function H:step(minute)
    if minute then self.minute = minute end
    local id = self:check()
    if not id then return nil end
    for _, e in ipairs(self.j.entries) do
        if e.state == "sent" then
            local ok = answer(self, e)
            if not ok then return nil end
        end
        if e.state == "paid" and e.dir == "out" then grant(self, e, id) end
    end
    if self.mode == "on" and not inFlight(self.j) and self.adapter.caps().credit then
        for _, e in ipairs(self.j.entries) do
            if e.state == "owed" and not self.notice then return send(self, e) end
        end
    end
    return self.mode == "on" or nil
end

-- Shop actions ------------------------------------------------------------------------------
-- ctx is the shop context on channel "shop" plus save, site and generation. The proximity must
-- come from the N03 registry (reg:proximity), so it names the same site and generation.
local function bound(h, ctx)
    local id, why = h:check()
    if not id then return nil, why end
    if type(ctx) ~= "table" or ctx.owner ~= id.owner or ctx.session ~= id.session or ctx.save ~= id.save
        or not tok(ctx.site) or not int(ctx.generation) then
        return nil, "unknown context"
    end
    if ctx.channel ~= "shop" then return nil, "pay at the supplier" end
    local p = ctx.proximity
    if type(p) ~= "table" or p.supplier ~= h.shop.supplier.id or p.site ~= ctx.site
        or p.generation ~= ctx.generation then
        return nil, "wrong site"
    end
    if h.live_site and not h.live_site(ctx.site, ctx.generation) then return nil, "wrong site" end
    if inFlight(h.j) then return nil, "payment in progress" end
    local v, lwhy = reload(h)
    if not v then return nil, lwhy end
    local ok, rwhy = reconcile(h, ctx)
    if not ok then return nil, rwhy end
    return id
end

local function cash(h)
    local ok, c = pcall(h.adapter.balance)
    return ok and int(c) and c or nil
end

-- Pass or upgrade paid with story money. request = {kind="pass", tier=n} | {kind="upgrade"}.
function H:buy(request, ctx)
    local id, why = bound(self, ctx)
    if not id then return nil, why end
    if not self.adapter.caps().debit then return nil, "story money purchases unavailable" end
    if type(request) ~= "table" or not (request.kind == "pass" or request.kind == "upgrade") then
        return nil, "unknown request"
    end
    local q
    q, why = self.ledger.quote(self.view, self.cat, ctx, {kind=request.kind, tier=request.tier, pay="cash"})
    if not q then return nil, why end
    local c = cash(self)
    if not c then return nil, "wallet unavailable" end
    if c < q.charge then return nil, "not enough money" end
    local j = self.j
    j.seq = j.seq+1
    local e = {id="p"..j.seq, dir="out", kind=q.kind, amount=q.charge, state="owed", quote=q.id,
        site=ctx.site, generation=ctx.generation, session=id.session, attempt=0, tick=0, q=q}
    j.entries[#j.entries+1] = e
    self.minute = ctx.minute
    local ok, err = send(self, e)
    if not ok then return nil, err end
    return self:entry(e.id)
end

-- Commits a payout operation, then pays it. Private: only sell and withdraw call it.
local function credit(h, ctx, request)
    if not h.adapter.caps().credit then return nil, "story money payouts unavailable" end
    local q, why = h.ledger.quote(h.view, h.cat, ctx, request)
    if not q then return nil, why end
    local c = cash(h)
    if not c then return nil, "wallet unavailable" end
    if c+q.payout > P.CASH_CAP then return nil, "make room in your wallet first" end
    local v, receipt = h.ledger.confirm(h.st, h.cat, h.view, q, ctx)
    if not v then
        -- Reload decides; reconcile picks up a receipt that did land.
        if reload(h) then reconcile(h, ctx) end
        return nil, receipt
    end
    h.view = v
    local ok, err = reconcile(h, ctx)
    if not ok then return nil, err end
    h.notice = nil
    h:step()
    for _, e in ipairs(h.j.entries) do if e.receipt == receipt.id then return h:entry(e.id), copy(receipt) end end
    return nil, "payout not recorded"
end

-- Sale paid out to the player. The fish leave the cooler in the ledger first.
function H:sell(ids, ctx)
    local id, why = bound(self, ctx)
    if not id then return nil, why end
    return credit(self, ctx, {kind="sell", ids=ids, pay="cash"})
end

-- Quest credit withdrawn as cash at the supplier. Legacy and club-held sales credit stay.
function H:withdraw(amount, ctx)
    local id, why = bound(self, ctx)
    if not id then return nil, why end
    local quest = self:summary().quest
    if not int(amount, 1) or amount > quest then return nil, "more than your quest credit" end
    local c = {}
    for k, v in pairs(ctx) do c[k] = v end
    c.allowance = quest
    return credit(self, c, {kind="withdraw", amount=amount, pay="cash"})
end

-- The counter host calls this after committing a counter sale (see P.counter_shop).
function H:refresh(ctx)
    local id, why = self:check()
    if not id then return nil, why end
    local v, lwhy = reload(self)
    if not v then return nil, lwhy end
    local ok, err = reconcile(self, ctx)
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
        cash=cash(self), simulated=caps.simulated == true,
        label=caps.simulated and "SIMULATED story money" or nil}
end

-- The shop module and catalogue the counter should use while cash sales are on.
--   * Sales are paid out in story money, stamped with the bound N03 site and generation
--     (stamp() returns desk.bound or nil).
--   * Withdrawals and cash purchases are refused here: they go through the payments handle.
--   * Displayed prices are the effective ones: fish rows, pass rows and upgrade rows show
--     exactly what the quote charges or pays, not the Club defaults.
function P.counter_shop(shop, cat, stamp)
    local guide = {}
    for key, g in pairs(cat.guide) do
        guide[key] = {tier=g.tier, price=shop.sale_price(cat, key), spot=g.spot, lure=g.lure}
    end
    local licences, upgrades = {}, {}
    for i, t in ipairs(shop.licences) do licences[i] = {name=t.name, xp=t.xp, price=shop.licence_price(cat, i)} end
    for from, u in pairs(shop.upgrades) do upgrades[from] = {slots=u.slots, cost=shop.upgrade_cost(cat, from)} end
    local p = {licences={}, upgrades={}, sale=100}
    for i, t in ipairs(licences) do p.licences[i] = t.price end
    for from, u in pairs(upgrades) do p.upgrades[from] = u.cost end
    local display = {fish=cat.fish, guide=guide, prices=p}
    local proxy = setmetatable({licences=licences, upgrades=upgrades}, {__index=shop})
    local function stamped(ctx)
        local b = stamp and stamp()
        if type(ctx) ~= "table" or type(ctx.proximity) ~= "table" or type(b) ~= "table" then return ctx end
        local c, pr = {}, {}
        for k, v in pairs(ctx) do c[k] = v end
        for k, v in pairs(ctx.proximity) do pr[k] = v end
        pr.site, pr.generation, c.proximity = b.site, b.generation, pr
        return c
    end
    function proxy.quote(s, c, ctx, req)
        if type(req) == "table" then
            if req.kind == "withdraw" or req.pay == "cash" then return nil, "unknown request" end
            if req.kind == "sell" then req = {kind="sell", ids=req.ids, pay="cash"} end
        end
        return shop.quote(s, c, stamped(ctx), req)
    end
    function proxy.confirm(s, c, q, ctx)
        if type(q) == "table" and (q.kind == "withdraw" or (q.charge or 0) > 0) then return nil, "unknown quote" end
        return shop.confirm(s, c, q, stamped(ctx))
    end
    return proxy, display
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
