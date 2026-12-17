-- QUEST01 · First delivery at Key Lento. Lua 5.4, no I/O, no game calls, no money writes.
-- The quest reads the one Club ledger the host injects each frame and moves only on what that
-- ledger proves: a held pass, a legal cooler entry and a supplier sale receipt made after the
-- player accepted. Dialogue, phone invitation and tracker are a view model. The host persists
-- the quest's own one-line record and acknowledges each save before the quest shows its result.
local Q = {}
Q.__index = Q

Q.VERSION = 1
Q.CONFIRM_DELAY_MS = 300   -- a choice cannot be taken this soon after it appears
Q.TICK_GAP_MS = 5000       -- a longer frame gap (pause, load) closes the conversation
Q.NOTICE_MS = 5000
Q.RETRY_MS = 2000          -- after a failed save
Q.MAX_SIGNALS = 16
Q.MAX_INPUTS = 8

Q.CONTACT = {name="Dot Calloway", short="Dot", role="Dockmaster, Key Lento landing"}
Q.TITLE = "First delivery"
Q.UNLOCK = {id="tide_chart", name="Dot's tide chart",
    text="Where each fish you can keep runs, and what the counter pays for it"}

-- Original lines. Each node is a list of lines; "offer" ends with the choice.
Q.SCRIPT = {
    intro = {
        "You've been eyeing the water. Dot Calloway. I keep the Key Lento landing for the Fishing Club.",
        "The Club buys clean catch only. You need a pass to keep a fish, and I only buy fish kept legally.",
        "Start with a Shore pass from my counter. It takes 100 XP and $75 of Club credit.",
        "Then keep one legal fish on ice, bring it here and sell it over the counter. That's a first delivery.",
        "Do that and I'll mark up my tide chart for you. Where the good fish run, and what I pay.",
    },
    member = {
        "There you are. Dot Calloway, Key Lento landing. The Club tells me you already fish for us.",
        "I'd like a first delivery from you here: a legal fish, sold over my counter. Your pass and cooler count.",
        "Do that and my tide chart is yours.",
    },
    offer = "So, are you in?",
    accepted = "Good. The list is on your phone. I'll be here.",
    declined = "Fair enough. Find me at the landing, or answer my message when you're ready.",
    status = "Here's where you stand.",
    done = "That's a proper delivery. The chart's yours. Come back with more.",
    resume = "Where was I...",
    phone = "Heard you've been fishing. Come see me at the Key Lento landing, or reply here.",
    phone_member = "The Club tells me you fish for us. I have a delivery for you at Key Lento. Reply here.",
}

local STAGES = {invited=true, declined=true, active=true, done=true}
local REASONS = {dock=true, first_catch=true, magazine=true, member=true}

local function int(v, lo, hi)
    return math.type(v) == "integer" and v >= (lo or 0) and v <= (hi or 999999999999)
end
-- "r:<session>:<serial>" as shop.confirm writes it. Returns session, serial.
function Q.receiptId(id)
    if type(id) ~= "string" or #id > 64 then return nil end
    local session, serial = id:match("^r:([%w_%.%-]+):(%d+)$")
    serial = serial and #serial <= 12 and math.tointeger(tonumber(serial))
    if not session or not serial or serial < 1 then return nil end
    return session, serial
end

local function word(v) return type(v) == "string" and #v >= 1 and #v <= 64 and v:match("^[%w_%.:%-]+$") ~= nil end

-- Record --------------------------------------------------------------------------------
-- quest1 <version> <stage> <owner> <reason> <base serial> <receipt|-> <announced 0|1>
function Q.encode(r)
    return ("quest1 %d %s %s %s %d %s %d\n"):format(Q.VERSION, r.stage, r.owner, r.reason,
        r.base or 0, r.receipt or "-", r.announced and 1 or 0)
end

-- Returns a record, nil for no record, or {stage="hold", why=} for anything unreadable.
function Q.decode(text)
    if text == nil then return nil end
    if type(text) ~= "string" then return {stage="hold", why="unreadable"} end
    local v = text:match("^quest1 (%d+) ")
    if not v then return {stage="hold", why="unreadable"} end
    if tonumber(v) ~= Q.VERSION then return {stage="hold", why="newer version"} end
    local stage, owner, reason, base, receipt, ann =
        text:match("^quest1 %d+ (%l+) (%S+) (%S+) (%d+) (%S+) ([01])\n$")
    base = base and #base <= 12 and math.tointeger(tonumber(base))
    if not stage or not STAGES[stage] or not word(owner) or not REASONS[reason] or not base
        or (stage == "done") ~= (receipt ~= "-") then
        return {stage="hold", why="unreadable"}
    end
    -- A completed record names one canonical receipt numbered after the acceptance.
    if stage == "done" then
        local _, serial = Q.receiptId(receipt)
        if not serial or serial <= base then return {stage="hold", why="unreadable"} end
    end
    return {stage=stage, owner=owner, reason=reason, base=base,
        receipt=receipt ~= "-" and receipt or nil, announced=ann == "1"}
end

-- opts: {shop=, catalogue=, record=<text or nil>, magazine=<true only once the read flag is verified>}
function Q.new(opts)
    assert(type(opts) == "table" and type(opts.shop) == "table" and type(opts.catalogue) == "table")
    local rec = Q.decode(opts.record)
    return setmetatable({shop=opts.shop, cat=opts.catalogue, magazine=opts.magazine == true,
        rec=rec, pending=nil, token=0, retryAt=nil, held={}, talk=nil, resume=nil,
        lastTick=nil, signalSession=nil, signalSeq=nil, maxSerial=nil, reached=nil,
        notice=nil, noticeUntil=0, effects={}}, Q)
end

function Q:stage() return self.rec and self.rec.stage or "new" end

-- Trusted evidence ------------------------------------------------------------------------
-- The ledger counts only for a verified owner that matches the quest's owner, unlocked, valid,
-- and never older than a serial already seen in this process.
function Q:trust(env)
    if not word(env.owner) then return nil, "Save owner unknown. Quest paused" end
    if self.rec and self.rec.owner and self.rec.owner ~= env.owner then
        return nil, "This quest belongs to another save"
    end
    local v = env.ledger
    if type(v) ~= "table" or type(v.state) ~= "table" then return nil, "Club ledger unavailable" end
    if v.locked then return nil, "Club ledger needs review. Quest paused" end
    if v.readonly then return nil, "Club ledger is read-only. Finish the wallet claim in ViceMenu" end
    if v.owner ~= env.owner or v.state.owner ~= env.owner then return nil, "This quest belongs to another save" end
    if not word(env.session) or v.state.session ~= env.session or v.session ~= env.session then
        return nil, "Club ledger is from another session. Quest paused"
    end
    if math.type(v.revision) ~= "integer" or v.revision < 1 then return nil, "Club ledger unavailable" end
    local s = v.state
    if not self.shop.validate(s, self.cat) then return nil, "Club ledger unreadable" end
    local floor = math.max(self.maxSerial or 0, self.rec and self.rec.base or 0)
    if s.serial < floor or v.revision < (self.maxRevision or 0) then
        return nil, "Club ledger went back. Quest paused"
    end
    local ok, why = self:receipts(s)
    if not ok then return nil, why end
    if self.rec and self.rec.stage == "done" then
        ok, why = self:proven(s)
        if not ok then return nil, why end
    end
    self.maxSerial, self.maxRevision = s.serial, v.revision
    return s
end

-- The receipt window must be what shop.confirm leaves: one receipt per serial, contiguous up to
-- the shop serial, from the current or earlier sessions in order. Anything else is ambiguous.
function Q:receipts(s)
    local order = {}
    for i, p in ipairs(s.past) do order[p] = i end
    order[s.session] = #s.past+1
    local n, at = #s.receipts, 0
    if n ~= math.min(s.serial, self.shop.KEEP_RECEIPTS) then
        -- Receipts are only ever dropped from the front, and 16 are kept.
        return nil, "Club receipts need review. Quest paused"
    end
    for i, r in ipairs(s.receipts) do
        local session, serial = Q.receiptId(r.id)
        local o = session and order[session]
        if not o or o < at or serial ~= s.serial-n+i then return nil, "Club receipts need review. Quest paused" end
        at = o
    end
    return true
end

-- A supplier sale in the receipt's own terms: sold entries of known sessions, priced from the
-- catalogue, no debit. Sales exist only on channel "shop", the counter.
function Q:sale(s, r)
    if r.kind ~= "sell" or r.debit ~= 0 or type(r.quote) ~= "string" or #r.quote ~= 18 or not r.quote:match("^q:%x+$")
        or #r.items < 1 or #r.items > 12 then
        return false
    end
    local known = {[s.session]=true}
    for _, p in ipairs(s.past) do known[p] = true end
    local lo, hi = math.huge, 0
    for _, g in pairs(self.cat.guide) do lo, hi = math.min(lo, g.price), math.max(hi, g.price) end
    for _, id in ipairs(r.items) do
        local session, landing = tostring(id):match("^([%w_%.%-]+):(%d+)$")
        landing = landing and math.tointeger(tonumber(landing))
        if not session or not known[session] or not landing or landing < 1
            or (session == s.session and landing > s.guard) then
            return false
        end
    end
    return r.credit >= lo*#r.items and r.credit <= hi*#r.items
end

-- A completed record must agree with the ledger: its receipt not ahead of the shop serial, and
-- while the receipt is still in the window, the same valid sale. An evicted receipt stays proven.
function Q:proven(s)
    local session, serial = Q.receiptId(self.rec.receipt)
    if not serial or serial <= self.rec.base then return nil, "Quest record needs review" end
    if serial > s.serial then return nil, "Club ledger went back. Quest paused" end
    local oldest = s.serial-#s.receipts+1
    if serial < oldest then
        if session == s.session then return true end
        for _, past in ipairs(s.past) do if past == session then return true end end
        return nil, "Quest record needs review"
    end
    for _, r in ipairs(s.receipts) do
        if r.id == self.rec.receipt then
            if self:sale(s, r) then return true end
            break
        end
    end
    return nil, "Quest record needs review"
end

-- A supplier sale proven by the ledger: a valid sell receipt numbered after acceptance.
-- The receipt window was checked in trust().
function Q:delivery(s, base)
    for _, r in ipairs(s.receipts) do
        local _, serial = Q.receiptId(r.id)
        if serial and serial > base and self:sale(s, r) then return r end
    end
end

local function legalFish(s)
    local n = 0
    for _, e in ipairs(s.cooler) do if e.legal and not e.id:match("^legacy:") then n = n+1 end end
    return n
end

local function member(s) return s.total >= 2 or s.level > 0 or legalFish(s) > 0 end

-- Objectives and the reason each is not done, from the ledger only.
function Q:objectives(s, minute)
    local shop = self.shop
    local delivered = self.rec and self.rec.stage == "done" or (self.rec and self.rec.stage == "active" and self:delivery(s, self.rec.base) ~= nil)
    local kept = delivered or legalFish(s) > 0
    local clock = int(minute)
    local held = clock and s.level >= 1 and s.expiry > minute
    local passDone = kept or held
    local out = {}
    local why
    if not passDone then
        local st = shop.pass_status(s, 1, clock and minute or 0)
        local xp = s.total*shop.XP_PER_FISH
        if not clock then why = "Game clock unavailable. Passes wait until it returns"
        elseif s.claim ~= "idle" then why = "Finish the wallet claim in ViceMenu first"
        elseif s.level >= 1 then why = "Your pass expired. Renew it at the counter"
        elseif st.xpShort > 0 and st.creditShort > 0 then
            why = ("Land %d more fish (%d/%d XP) and earn $%d more credit"):format(
                math.ceil(st.xpShort/shop.XP_PER_FISH), xp, st.xp, st.creditShort)
        elseif st.xpShort > 0 then
            why = ("Land %d more fish (%d/%d XP)"):format(math.ceil(st.xpShort/shop.XP_PER_FISH), xp, st.xp)
        elseif st.creditShort > 0 then
            why = ("Earn $%d more Club credit ($%d of $%d)"):format(st.creditShort, s.pending, st.price)
        else why = ("Ready: buy it at the counter for $%d"):format(st.price) end
    end
    out[1] = {id="pass", text="Get a Shore pass at the Club counter", done=passDone, why=why}
    why = nil
    if passDone and not kept then
        if #s.cooler >= s.capacity then
            why = ("Cooler full (%d/%d). Sell or discard a fish first"):format(#s.cooler, s.capacity)
        elseif clock and s.level >= 1 and s.expiry <= minute then why = "Your pass expired. Renew it to keep fish"
        else why = "Land a fish your pass covers and choose Keep" end
    end
    out[2] = {id="keep", text="Keep a legal fish in your cooler", done=kept, why=why}
    why = nil
    if kept and not delivered then
        why = s.claim ~= "idle" and "Finish the wallet claim in ViceMenu first"
            or "Bring it to the Key Lento counter and choose Sell"
    end
    out[3] = {id="deliver", text="Sell it over Dot's counter", done=delivered, why=why}
    return out
end

-- Tide chart: the unlock. Species a Shore pass covers, best price first, from the catalogue.
function Q:chart()
    local rows = {}
    for key, g in pairs(self.cat.guide) do
        if g.tier == 1 and self.cat.fish[key] then
            rows[#rows+1] = {name=self.cat.fish[key], place=g.spot, price=g.price}
        end
    end
    table.sort(rows, function(a, b) return a.price > b.price or (a.price == b.price and a.name < b.name) end)
    return rows
end

-- Saving ----------------------------------------------------------------------------------
-- Each stage change is one save effect. Nothing else happens until the host acknowledges it.
function Q:save(rec, after)
    self.token = self.token+1
    self.pending = {token=self.token, rec=rec, after=after}
    self.effects[#self.effects+1] = {kind="save", token=self.token, record=Q.encode(rec)}
end

-- ok=true only after the record was written and read back. Returns the effects the saved
-- change releases (a phone message or notice), to handle like step effects.
function Q:saved(token, ok)
    local p = self.pending
    if not p or token ~= p.token then return {} end
    self.pending = nil
    local out, keep = {}, self.effects
    if ok then
        self.rec = p.rec
        self.effects = out
        if p.after then p.after(self) end
        self.effects = keep
    else
        self.retryAt = (self.lastTick or 0)+Q.RETRY_MS
        if self.talk and self.talk.node == "saving" and self.talk.source == "reply" then
            self.talk = nil
            out[#out+1] = {kind="notify", text="Couldn't save your reply. Try again"}
        elseif self.talk and self.talk.node == "saving" then
            self.talk = {node="offer", line=1, source=self.talk.source, shownAt=self.lastTick, failed=true}
        end
    end
    return out
end

local function copy(r) local n = {}; for k, v in pairs(r) do n[k] = v end; return n end

function Q:say(text, tick)
    self.notice, self.noticeUntil = text, tick+Q.NOTICE_MS
end

-- Conversation ----------------------------------------------------------------------------
function Q:lines(node)
    if node == "intro" then
        return self.rec and self.rec.reason == "member" and Q.SCRIPT.member or Q.SCRIPT.intro
    end
    return {Q.SCRIPT[node]}
end

function Q:open(source, tick)
    local st = self:stage()
    if st == "invited" or st == "declined" or st == "new" then
        local r = self.resume
        self.resume = nil
        if r then
            self.talk = {node=r.node, line=r.line, source=source, shownAt=tick, resumed=true}
        elseif st == "declined" then
            self.talk = {node="offer", line=1, source=source, shownAt=tick}
        else
            self.talk = {node="intro", line=1, source=source, shownAt=tick}
        end
    elseif st == "active" then
        self.talk = {node="status", line=1, source=source, shownAt=tick}
    elseif st == "done" then
        self.talk = {node="done", line=1, source=source, shownAt=tick}
    end
    if self.talk then self.talk.focus = "accept" end
end

function Q:close(notice, tick, keep)
    local t = self.talk
    if t and keep and (t.node == "intro" or t.node == "offer") then self.resume = {node=t.node, line=t.line} end
    self.talk = nil
    if notice then self:say(notice, tick) end
end

-- A choice was taken. Accept needs a trusted ledger to fix the baseline serial.
function Q:choose(id, state, tick)
    local t = self.talk
    if id == "accept" then
        if not state then return end
        local rec = copy(self.rec)
        rec.stage, rec.base = "active", state.serial
        t.node = "saving"
        self:save(rec, function(q)
            -- A phone reply has no window to answer in; the notice says it instead.
            q.talk = t.source ~= "reply" and {node="accepted", line=1, source=t.source, shownAt=q.lastTick} or nil
            q.effects[#q.effects+1] = {kind="notify", text="New Club quest: "..Q.TITLE}
        end)
    elseif id == "decline" then
        local rec = copy(self.rec)
        rec.stage = "declined"
        t.node = "saving"
        self:save(rec, function(q)
            q.talk = t.source ~= "reply" and {node="declined", line=1, source=t.source, shownAt=q.lastTick} or nil
            if not q.talk then q.effects[#q.effects+1] = {kind="notify", text=Q.CONTACT.short..": "..Q.SCRIPT.declined} end
        end)
    end
end

-- Edge detection: a key still down is a repeat. Picks have no hold state.
function Q:edge(input)
    if type(input) ~= "table" then return nil end
    local key = rawget(input, "key")
    if key == "pick" then
        local id = rawget(input, "id")
        return type(id) == "string" and #id <= 32 and {key="pick", id=id} or nil
    end
    if key ~= "up" and key ~= "down" and key ~= "accept" and key ~= "back" and key ~= "use" then return nil end
    local down = rawget(input, "down") == true
    local was = self.held[key]
    self.held[key] = down
    if down and not was then return {key=key} end
end

function Q:talkInput(input, state, tick)
    local t = self.talk
    if t.node == "saving" then return end
    local key, id = input.key, input.id
    if key == "pick" then
        if id == "next" or id == "choice" then key = "accept"
        elseif id == "back" or id == "skip" or id == "close" then key = "back"
        elseif id == "accept" or id == "decline" then
            if t.node ~= "offer" then return end
            t.focus, key = id, "accept"
        else return end
    end
    local lines = self:lines(t.node)
    if t.node == "intro" then
        if key == "accept" then
            if t.line < #lines then t.line, t.resumed = t.line+1, nil
            else self.talk = {node="offer", line=1, source=t.source, shownAt=tick, focus="accept"} end
        elseif key == "back" then  -- skip the introduction
            self.talk = {node="offer", line=1, source=t.source, shownAt=tick, focus="accept"}
        end
    elseif t.node == "offer" then
        if key == "up" or key == "down" then
            t.focus = t.focus == "accept" and "decline" or "accept"
        elseif key == "accept" then
            if tick-(t.shownAt or tick) < Q.CONFIRM_DELAY_MS then return end
            self:choose(t.focus, state, tick)
        elseif key == "back" then
            self:close("Talk to Dot when you're ready", tick, true)
        end
    else
        if key == "accept" or key == "back" then self:close(nil, tick) end
    end
end

-- Signals ---------------------------------------------------------------------------------
-- {session=, seq=, kind="magazine"|"landing", outcome=} from the bridge. Only strictly increasing
-- sequences of the current game session count (P01). Replays and other sessions are dropped.
function Q:signal(sig, session)
    if type(sig) ~= "table" or rawget(sig, "session") ~= session or not word(session) then return nil end
    local seq = rawget(sig, "seq")
    if not int(seq, 1) then return nil end
    if self.signalSession ~= session then self.signalSession, self.signalSeq = session, 0 end
    if seq <= self.signalSeq then return nil end
    self.signalSeq = seq
    local kind = rawget(sig, "kind")
    if kind == "landing" and rawget(sig, "outcome") == "landed" and rawget(sig, "mission") == false then
        return "first_catch"
    end
    if kind == "magazine" and rawget(sig, "closed") == true and self.magazine then return "magazine" end
end

-- Frame -----------------------------------------------------------------------------------
-- env = {tick=, minute=, owner=, session=, ledger=<ledger view>, mission=false|true|nil,
--        at_dock=true|false, phone_open=, signals={...}}. inputs: edge events or picks.
-- Returns view, effects. Effects: {kind="save", token, record} | {kind="phone", title, text}
-- | {kind="notify", text}.
function Q:step(env, inputs)
    self.effects = {}
    if type(env) ~= "table" then env = {} end
    local tick = env.tick
    if not int(tick) or (self.lastTick and tick < self.lastTick) then
        if self.talk then self:close(nil, self.lastTick or 0, true) end
        return self:view(nil, nil, env, "Game clock fault. Quest paused"), self.effects
    end
    if self.lastTick and tick-self.lastTick > Q.TICK_GAP_MS and self.talk then
        self:close("Conversation paused", tick, true)
    end
    self.lastTick = tick
    if self.rec and self.rec.stage == "hold" then
        return self:view(nil, nil, env, "Quest record needs review"), self.effects
    end

    local state, why = self:trust(env)
    local calm = env.mission == false
    -- Missions (or an unknown mission state) and walking away interrupt; the line is kept.
    if self.talk and self.talk.node ~= "saving" then
        if not calm then self:close("Dot will pick this up after your mission", tick, true)
        elseif self.talk.source == "dock" and env.at_dock ~= true then
            self:close("You walked away. Talk to Dot to carry on", tick, true)
        elseif not state then
            self:close(nil, tick, true)
        end
    end

    -- Invitation triggers. Each saves before anything is shown.
    local signals = type(env.signals) == "table" and env.signals or {}
    local trigger
    for i = 1, math.min(#signals, Q.MAX_SIGNALS) do
        trigger = self:signal(signals[i], env.session) or trigger
    end
    if not self.pending and state and not self.rec and (not self.retryAt or tick >= self.retryAt) then
        local reason = member(state) and "member" or trigger
        if not reason and env.at_dock == true and calm then reason = "dock" end
        if reason then
            self:save({stage="invited", owner=env.owner, reason=reason, base=state.serial,
                announced=reason == "dock"}, nil)
        end
    end
    -- The phone message, once, after it is recorded as announced and nothing blocks it.
    if not self.pending and self.rec and self.rec.stage == "invited" and not self.rec.announced
        and calm and env.phone_open == false and state and (not self.retryAt or tick >= self.retryAt) then
        local rec = copy(self.rec)
        rec.announced = true
        self:save(rec, function(q)
            q.effects[#q.effects+1] = {kind="phone", title=Q.CONTACT.name,
                text=q.rec.reason == "member" and Q.SCRIPT.phone_member or Q.SCRIPT.phone}
        end)
    end

    -- Completion: only from a ledger receipt. Saved before the unlock is shown.
    if not self.pending and state and self.rec and self.rec.stage == "active"
        and (not self.retryAt or tick >= self.retryAt) then
        local r = self:delivery(state, self.rec.base)
        if r then
            local rec = copy(self.rec)
            rec.stage, rec.receipt = "done", r.id
            self:save(rec, function(q)
                q.effects[#q.effects+1] = {kind="notify",
                    text="Quest complete: "..Q.TITLE..". Unlocked: "..Q.UNLOCK.name}
            end)
        end
    end

    -- Objective progress notices (in memory; a reload starts quiet).
    if state and self.rec and self.rec.stage == "active" then
        local obj = self:objectives(state, env.minute)
        local at = 4
        for i, o in ipairs(obj) do if not o.done then at = i; break end end
        if self.reached and at > self.reached and at <= 3 and calm then
            self.effects[#self.effects+1] = {kind="notify", text="Next: "..obj[at].text}
        end
        self.reached = at
    end

    -- Inputs.
    if type(inputs) == "table" then
        for i = 1, math.min(#inputs, Q.MAX_INPUTS) do
            local e = self:edge(inputs[i])
            if e then
                if self.talk then
                    self:talkInput(e, state, tick)
                elseif not state then
                    -- Nothing opens on an untrusted ledger or for another save.
                elseif e.key == "use" and env.at_dock == true and calm and not self.pending then
                    self:open("dock", tick)
                elseif e.key == "pick" and e.id == "phone" and calm and not self.pending then
                    self:open("phone", tick)
                elseif e.key == "pick" and (e.id == "reply:accept" or e.id == "reply:decline") and calm
                    and not self.pending and (self:stage() == "invited" or self:stage() == "declined") then
                    -- A phone button is one deliberate press: answer the offer directly.
                    self.talk = {node="offer", line=1, source="reply", shownAt=tick}
                    self:choose(e.id:sub(7), state, tick)
                    if self.talk and self.talk.node ~= "saving" then self.talk = nil end
                end
            end
        end
    end
    return self:view(state, why, env), self.effects
end

-- View ------------------------------------------------------------------------------------
function Q:view(state, why, env, fault)
    local v = {stage=self:stage(), paused=fault or why, contact=Q.CONTACT}
    if fault then state = nil end
    local tick = self.lastTick or 0
    if self.notice and tick < self.noticeUntil then v.notice = self.notice end
    local calm = env.mission == false
    local t = self.talk
    if t then
        local d = {speaker=Q.CONTACT.short, source=t.source, rows={}, saving=t.node == "saving"}
        if t.node == "saving" then
            d.text = "..."
            d.hint = "Saving"
        elseif t.node == "offer" then
            d.text = (t.resumed and Q.SCRIPT.resume.." " or "")..(t.failed and "Couldn't save that. " or "")..Q.SCRIPT.offer
            local ok = state ~= nil
            d.rows = {{id="accept", label="I'm in", enabled=ok, reason=not ok and why or nil},
                      {id="decline", label="Not now", enabled=true}}
            d.focus = t.focus
            d.hint = "Up/Down choose · A select · B later"
        else
            local lines = self:lines(t.node)
            d.text = (t.resumed and Q.SCRIPT.resume.." " or "")..lines[t.line]
            if t.node == "intro" then
                d.step = t.line.."/"..#lines
                d.rows = {{id="next", label="Next", enabled=true}}
                d.hint = "A next · B skip"
            else
                d.rows = {{id="close", label="OK", enabled=true}}
                d.hint = "A or B close"
                if t.node == "status" and state then d.objectives = self:objectives(state, env.minute) end
            end
        end
        v.dialogue = d
    elseif env.at_dock == true and calm and state then
        v.prompt = "Talk to "..Q.CONTACT.short
    end
    if state and (v.stage == "active" or v.stage == "done") then
        v.objectives = self:objectives(state, env.minute)
    end
    if v.stage == "active" and calm and not v.dialogue then v.tracker = v.objectives end
    if v.stage == "done" and state then v.unlock = {name=Q.UNLOCK.name, text=Q.UNLOCK.text, rows=self:chart()} end
    -- Phone card: contact, message and reply.
    -- Only for a trusted ledger: another save never sees this one's contact, offer or unlock.
    if state and v.stage ~= "new" and v.stage ~= "hold" then
        local p = {contact=Q.CONTACT.name, role=Q.CONTACT.role}
        if v.stage == "invited" or v.stage == "declined" then
            p.message = self.rec.reason == "member" and Q.SCRIPT.phone_member or Q.SCRIPT.phone
            p.rows = {{id="phone", label="Reply", enabled=calm and not self.pending}}
        elseif v.stage == "active" then
            p.message = "First delivery: sell a legal fish over Dot's counter"
        else
            p.message = "Delivered. "..Q.UNLOCK.name.." unlocked"
        end
        v.phone = p
    end
    v.saving = self.pending ~= nil
    return v
end

-- Plain text, for the demo, tests and a fallback overlay.
function Q.text(v)
    local out = {}
    local function add(s) out[#out+1] = s end
    add("[quest "..v.stage..(v.saving and ", saving" or "").."]")
    if v.paused then add("! "..v.paused) end
    if v.notice then add("* "..v.notice) end
    if v.prompt then add("> "..v.prompt.." (use)") end
    local d = v.dialogue
    if d then
        add(d.speaker..(d.step and " ("..d.step..")" or "")..": "..d.text)
        for _, o in ipairs(d.objectives or {}) do add("   "..(o.done and "[x] " or "[ ] ")..o.text..(o.why and " - "..o.why or "")) end
        for _, r in ipairs(d.rows) do
            add("  "..(d.focus == r.id and "> " or "  ")..r.label..(r.enabled and "" or " (unavailable: "..tostring(r.reason)..")"))
        end
        add("  "..d.hint)
    end
    for _, o in ipairs(v.tracker or {}) do
        add((o.done and "[x] " or "[ ] ")..o.text..(o.why and " - "..o.why or ""))
    end
    if v.unlock then
        add("Unlocked: "..v.unlock.name)
        for _, r in ipairs(v.unlock.rows) do add(("  %-26s $%-3d %s"):format(r.name, r.price, r.place)) end
    end
    if v.phone then add("phone: "..v.phone.contact.." - "..v.phone.message) end
    return table.concat(out, "\n")
end

return Q
