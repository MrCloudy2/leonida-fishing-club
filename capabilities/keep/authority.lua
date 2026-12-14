-- Keep reservation authority (E01a). Pure Lua 5.4, no game or file access.
--
-- One authoritative reservation per landing, shared by the native catch-screen
-- prompt and the phone Keep button. The native side may interfere with the
-- release only after a matching "confirmed" acknowledgement from here. A fish
-- enters the cooler exactly once: on matching stow evidence from the native
-- side, or at once for the phone's simulated keep. Unknown save ownership or
-- mission state answers "vanilla" so the game's own release stays in charge.
--
-- The caller owns the transport (two small files in the Club folder) and the
-- inventory. See README.md for the protocol and the transition table.
local M = {}
M.VERSION = "KEEP1"

local MASK = 0xffffffff
function M.checksum(text)
    local h = 2166136261
    for i = 1, #text do
        h = ((h ~ text:byte(i)) * 16777619) & MASK
    end
    return string.format("%08x", h)
end

local function int(text)
    if not text or #text > 15 or not text:match("^%d+$") then return nil end
    return math.tointeger(tonumber(text))
end

local function words(line)
    if type(line) ~= "string" or #line > 240 then return nil end
    line = line:gsub("\r?\n$", "", 1)
    if line:find("[^%w%.%- ]") then return nil end
    local out = {}
    for w in line:gmatch("[^ ]+") do out[#out + 1] = w end
    -- Exactly one space between fields: anything else is a damaged message.
    if table.concat(out, " ") ~= line then return nil end
    return out, line
end

local function signed(fields, line)
    local body = line:sub(1, #line - #fields[#fields] - 1)
    return M.checksum(body) == fields[#fields]
end

local kinds = {OPEN = true, CONFIRM = true, CANCEL = true, STOWED = true, UNSURE = true}

-- KEEP1 <KIND> <session> <seq> <screen> <player> <nonce> <arg> <sum>
function M.parseRequest(line)
    local f, clean = words(line)
    if not f or #f ~= 9 or f[1] ~= M.VERSION or not kinds[f[2]] or not signed(f, clean) then return nil end
    local m = {kind = f[2], session = f[3], seq = int(f[4]), screen = int(f[5]), player = f[6],
        nonce = int(f[7]), arg = f[8], line = clean}
    if not f[3]:match("^%d+$") or #f[3] > 20 or not m.seq or m.seq < 1 or not m.screen or m.screen < 1
        or not m.player:match("^%x+%.%x+$") or #m.player > 33 or not m.nonce or m.nonce < 1
        or not m.arg:match("^[%l%d%-]+$") then
        return nil
    end
    return m
end

function M.encodeRequest(kind, session, seq, screen, player, nonce, arg)
    local body = table.concat({M.VERSION, kind, session, seq, screen, player, nonce, arg or "-"}, " ")
    return body .. " " .. M.checksum(body)
end

-- KEEP1 <ACK|HELLO> <session> <seq> <screen> <player> <nonce> <gen> <status> <reason> <sum>
function M.encodeAck(kind, session, seq, screen, player, nonce, gen, status, reason)
    local body = table.concat({M.VERSION, kind, session, seq, screen, player, nonce, gen, status, reason or "-"}, " ")
    return body .. " " .. M.checksum(body)
end

function M.parseAck(line)
    local f, clean = words(line)
    if not f or #f ~= 11 or f[1] ~= M.VERSION or (f[2] ~= "ACK" and f[2] ~= "HELLO") or not signed(f, clean) then
        return nil
    end
    return {kind = f[2], session = f[3], seq = int(f[4]), screen = int(f[5]), player = f[6], nonce = int(f[7]),
        gen = f[8], status = f[9], reason = f[10]}
end

-- Player-facing text for reason tokens. Unknown tokens fall back to the token.
M.text = {
    ["no-offer"] = "No recent catch", ["stale-landing"] = "Not the latest catch", expired = "Catch expired",
    ["owner-unknown"] = "Save ownership unknown", mission = "Mission catch",
    ["mission-unknown"] = "Mission status unknown", ["wrong-player"] = "Different player",
    ["no-clock"] = "Checking licence", ["licence-1"] = "Buy Shore licence to keep this fish",
    ["licence-2"] = "Buy Coastal licence to keep this fish", ["licence-3"] = "Buy Offshore licence to keep this fish",
    full = "Cooler full", kept = "Already kept", released = "Released", busy = "Keeping on catch screen",
    quarantined = "Keep under review", ["wrong-screen"] = "Different catch screen", ["no-grant"] = "Keep not confirmed",
    ["no-species"] = "Not a Club species",
}
function M.describe(reason) return M.text[reason] or reason end

local Authority = {}
Authority.__index = Authority

-- config:
--   session      process session token (string of digits), as in landings.txt
--   generation   unique token for this Lua load ([%w]+)
--   now()        milliseconds
--   tierOf(key)  required licence tier, nil if the species cannot be kept
--   licenceTier()  current legal tier, nil while the clock is unknown
--   capacity(), stored()  cooler size and current entries
--   store(entry) adds {key, oz, legal, landing, by} to the inventory, returns true
--   owner()      save/story owner context or nil when unknown
--   mission()    "free", "mission" or nil when unknown
--   player()     optional player token; nil skips the comparison
--   offerMs, graceMs, confirmTtl
--   baseline     request text present when this generation started (ignored)
function M.new(config)
    local self = setmetatable({}, Authority)
    self.c = config
    self.session = assert(config.session)
    self.gen = assert(config.generation)
    assert(self.gen:match("^%w+$"), "generation must be alphanumeric")
    self.offerMs = config.offerMs or 90000
    self.graceMs = config.graceMs or 1000
    self.confirmTtl = config.confirmTtl or 30000
    self.landings = {}   -- seq -> record
    self.order = {}      -- seqs, oldest first, for pruning
    self.latest = nil
    self.lastNonce = 0
    self.review = {}     -- quarantined outcomes for manual review
    self.log = {}
    local base = config.baseline and M.parseRequest(config.baseline)
    if base and base.session == self.session then
        self.baseline = base.line
        self.lastNonce = base.nonce
    end
    return self
end

function Authority:note(...)
    self.log[#self.log + 1] = table.concat({...}, " ")
    if #self.log > 64 then table.remove(self.log, 1) end
end

function Authority:hello()
    return M.encodeAck("HELLO", self.session, 0, 0, "0.0", 0, self.gen, "ready", "-")
end

-- A new landing replaces the offer. Unconfirmed reservations for older
-- landings are released; confirmed ones stay until their outcome arrives.
function Authority:landed(seq, key, oz)
    local now = self.c.now()
    for _, s in ipairs(self.order) do
        local r = self.landings[s]
        if r.state == "reserved" then
            r.state, r.reason = "open", "superseded"
            r.screen, r.player = nil, nil
        end
    end
    local r = {seq = seq, key = key, oz = oz, state = "open", untilTick = now + self.offerMs}
    if not self.c.tierOf(key) then r.state, r.reason = "closed", "no-species" end
    self.landings[seq] = r
    self.order[#self.order + 1] = seq
    self.latest = seq
    while #self.order > 32 do
        local old = table.remove(self.order, 1)
        local o = self.landings[old]
        if o and o.state ~= "confirmed" then self.landings[old] = nil else table.insert(self.order, 1, old) break end
    end
end

local function active(state) return state == "reserved" or state == "confirmed" end

function Authority:held(except)
    local n = 0
    for s, r in pairs(self.landings) do
        if s ~= except and active(r.state) then n = n + 1 end
    end
    return n
end

-- Context gates apply to the native path. Unknown means vanilla.
function Authority:context(m)
    if self.c.owner() == nil then return "owner-unknown" end
    local mission = self.c.mission()
    if mission == "mission" then return "mission" end
    if mission ~= "free" then return "mission-unknown" end
    local p = self.c.player and self.c.player()
    if p ~= nil and m and m.player ~= p then return "wrong-player" end
end

-- Landing gates: latest, unexpired and still undecided.
function Authority:landing(seq)
    local r = self.landings[seq]
    if not r then return nil, "no-offer" end
    if r.state == "committed" then return nil, "kept" end
    if r.state == "released" then return nil, "released" end
    if r.state == "quarantined" then return nil, "quarantined" end
    if r.state == "closed" then return nil, r.reason end
    if seq ~= self.latest then return nil, "stale-landing" end
    if self.c.now() > r.untilTick + self.graceMs then return nil, "expired" end
    return r
end

-- Rule gates: licence tier and capacity including other live reservations.
function Authority:rules(r)
    local tier = self.c.tierOf(r.key)
    if not tier then return "no-species" end
    local legal = self.c.licenceTier()
    if legal == nil then return "no-clock" end
    if legal < tier then return "licence-" .. tier end
    if self.c.stored() + self:held(r.seq) >= self.c.capacity() then return "full" end
end

function Authority:commit(r, by)
    local entry = {key = r.key, oz = r.oz, legal = r.legal, landing = self.session .. ":" .. r.seq, by = by}
    assert(self.c.store(entry), "store refused a granted keep")
    r.state, r.by = "committed", by
    self:note("committed", r.seq, by)
end

function Authority:quarantine(seq, why, r)
    if r then r.state, r.reason = "quarantined", why end
    self.review[#self.review + 1] = {landing = self.session .. ":" .. seq, reason = why}
    self:note("quarantined", seq, why)
end

function Authority:apply(m)
    local r = self.landings[m.seq]
    local bound = r and active(r.state) and r.screen
    if bound and (m.player ~= r.player) then return "denied", "wrong-player" end
    if m.kind == "OPEN" or m.kind == "CONFIRM" then
        if r and r.state == "confirmed" then
            if r.screen ~= m.screen then return "denied", "wrong-screen" end
            return "confirmed", "-"
        end
        local gate = self:context(m)
        if gate then return "vanilla", gate end
        local live, why = self:landing(m.seq)
        if not live then return "denied", why end
        local rule = self:rules(live)
        if rule then
            if live.state == "reserved" then live.state, live.screen, live.player = "open", nil, nil end
            return "locked", rule
        end
        live.screen, live.player = m.screen, m.player
        if m.kind == "OPEN" then
            live.state = "reserved"
            return "ready", "-"
        end
        -- Point of no return for the native side: legality is fixed here.
        live.state, live.legal = "confirmed", true
        live.deadline = self.c.now() + self.confirmTtl
        self:note("confirmed", m.seq, m.screen)
        return "confirmed", "-"
    end
    if m.kind == "CANCEL" then
        if not r or not active(r.state) then
            return r and r.state == "committed" and "committed" or "cancelled", "-"
        end
        if r.screen ~= m.screen then return "denied", "wrong-screen" end
        if m.arg == "release" then
            r.state = "released"
        else
            r.state, r.reason, r.screen, r.player = "open", m.arg, nil, nil
        end
        self:note("cancelled", m.seq, m.arg)
        return "cancelled", "-"
    end
    if m.kind == "STOWED" then
        if r and r.state == "committed" and r.by == "native" and r.screen == m.screen then return "committed", "-" end
        if not r or r.state ~= "confirmed" or r.screen ~= m.screen then
            if r and r.state == "quarantined" then return "quarantined", r.reason end
            self:quarantine(m.seq, "no-grant", r and r.state ~= "committed" and r or nil)
            return "quarantined", "no-grant"
        end
        self:commit(r, "native")
        return "committed", "-"
    end
    -- UNSURE: the native side interfered and cannot show the outcome.
    if r and r.state == "committed" then return "committed", "-" end
    if r and r.state == "quarantined" then return "quarantined", r.reason end
    self:quarantine(m.seq, m.arg, r and r.state == "confirmed" and r or nil)
    return "quarantined", m.arg
end

-- Returns the acknowledgement line to write, or nil to leave the ack file as is.
function Authority:handle(line)
    local m = M.parseRequest(line)
    if not m or m.session ~= self.session then return nil end
    if m.line == self.baseline then return nil end
    if m.nonce < self.lastNonce then return nil end
    if m.nonce == self.lastNonce then
        return m.line == self.lastLine and self.lastAck or nil
    end
    local status, reason = self:apply(m)
    self.lastNonce, self.lastLine = m.nonce, m.line
    self.lastAck = M.encodeAck("ACK", m.session, m.seq, m.screen, m.player, m.nonce, self.gen, status, reason)
    self:note(m.kind, m.seq, m.screen, m.nonce, "->", status, reason)
    return self.lastAck
end

-- Timeouts. Unconfirmed holds lapse with the offer; a confirmed hold without
-- an outcome is uncertain and goes to review, never to the cooler.
function Authority:tick()
    local now = self.c.now()
    for seq, r in pairs(self.landings) do
        if r.state == "reserved" and now > r.untilTick + self.graceMs then
            r.state, r.reason, r.screen, r.player = "open", "expired", nil, nil
        elseif r.state == "confirmed" and now > r.deadline then
            self:quarantine(seq, "no-outcome", r)
        end
    end
end

-- Phone path. The ticket is bound to the landing, not to the view revision,
-- so republishing the view does not invalidate it. Returns ticket or nil, reason.
function Authority:phoneTicket(fresh)
    local seq = self.latest
    if not seq then return nil, "no-offer" end
    local r, why = self:landing(seq)
    if not r then return nil, why end
    if r.state == "confirmed" then return nil, "busy" end
    if self.c.mission() == "mission" then return nil, "mission" end
    local rule = self:rules(r)
    if rule then return nil, rule end
    r.ticket = r.ticket or fresh
    return r.ticket
end

-- The phone's keep is simulated (the game still plays Throw Back) and commits
-- at once. It wins over an unconfirmed native reservation, never over a
-- confirmed one. Returns true or false, reason.
function Authority:phoneKeep(ticket)
    local r
    for _, s in ipairs(self.order) do
        local x = self.landings[s]
        if x.ticket == ticket then r = x end
    end
    if not r then return false, "no-offer" end
    if r.state == "confirmed" then return false, "busy" end
    local live, why = self:landing(r.seq)
    if not live then return false, why end
    if self.c.mission() == "mission" then return false, "mission" end
    local rule = self:rules(live)
    if rule then return false, rule end
    live.legal = true
    self:commit(live, "phone")
    return true
end

-- Read-only view of one landing for the phone and tests.
function Authority:status(seq)
    local r = self.landings[seq or self.latest or -1]
    return r and r.state or "none", r and (r.reason or r.by)
end

M.Authority = Authority
return M
