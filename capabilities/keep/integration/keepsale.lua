-- E01c · Licensed Keep through sale. Lua 5.4, no file, game or wallet access of its own.
--
-- One adapter per process session that joins the merged modules without changing them:
--   authority.lua (E01a)  one reservation per landing, native messages and the phone ticket
--   shop.lua (E02a)       pass, area, capacity and sale rules
--   ledger.lua (E02b/e)   the durable cooler, credit and receipts in club.txt
--   counter.lua (E02c)    the counter controller, committed through the same ledger view
-- The native catch screen and the phone decide through the same reservation. A fish enters the
-- cooler only through ledger.keep with stow evidence for that exact landing, so the phone, the
-- counter and a reload all read one ledger. Every refusal leaves club.txt byte-identical.
--
-- config = {
--   modules  = {authority=, shop=, ledger=, counter=}   (see KS.modules for a checkout)
--   storage  = ledger storage {read(name), replace(name, text)}
--   catalogue= shop.parse_catalogue(species, guide)
--   session  = process session (digits), also the ledger session
--   generation = alphanumeric token, new for every Lua load
--   now()    = real milliseconds          minute() = game minute or nil when unknown
--   evidence = {identity() -> {owner=, verified=true} | nil,
--               mission(landing|nil) -> false | true | nil,
--               area(landing) -> {session=, landing=, permitted=bool} | nil,
--               stow(landing) -> {verified=true, session=, landing=, key=, oz=} | nil}
--   counterAt = {x=, y=, z=}               the configured counter position (host supplied)
--   baseline = keep-request.txt text present when this generation started
-- }
-- Nothing in this file decides that evidence is genuine. The host provides it; tests label
-- their own as synthetic.
local KS = {}

-- Player-facing reasons added by this adapter. Tokens stay within the KEEP1 reason shape.
KS.text = {
    ["pass-expired"] = "Pass expired. Renew it at the counter",
    ["area-unknown"] = "Fishing area unknown",
    ["area-closed"] = "Keeping not allowed here",
    ["stow-unverified"] = "Stow not verified",
    ["ledger-review"] = "Club needs review",
    ["claim-pending"] = "Finish the wallet claim first",
    ["write-failed"] = "Not saved. Try again",
}

local function call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, v = pcall(fn, ...)
    if ok then return v end
end

local A = {}
A.__index = A

function KS.new(c)
    local m = assert(c.modules, "modules")
    local self = setmetatable({c=c, K=m.authority, shop=m.shop, L=m.ledger, C=m.counter,
        st=c.storage, cat=c.catalogue, session=assert(c.session), log={}, review={}, tickets=0}, A)
    self:reload()
    self:makeAuthority(c.generation, c.baseline)
    if m.counter and c.counterAt then
        self.desk = m.counter.new{shop=m.shop, catalogue=c.catalogue, counter=c.counterAt}
    end
    return self
end

function A:note(...)
    self.log[#self.log+1] = table.concat({...}, " ")
    if #self.log > 128 then table.remove(self.log, 1) end
end

-- Ledger ---------------------------------------------------------------------------------
function A:identity()
    local id = call(self.c.evidence.identity)
    if type(id) == "table" and id.verified == true and type(id.owner) == "string" then return id.owner end
end

-- Loads the ledger for the verified owner. A new session rolls over inside ledger.load.
function A:reload()
    local owner = self:identity()
    self.view, self.why = nil, nil
    if not owner then self.why = "owner unknown" return end
    local v, why = self.L.load(self.st, self.cat, {owner=owner, session=self.session, verified=true})
    if v and not v.locked then self.view = v
    else self.why = v and v.locked or why end
end

-- A usable view: present, not locked or superseded, and for the current owner and session.
function A:ledger()
    if self.view and self.view.locked then self:reload() end
    local v = self.view
    if not v or v.readonly or v.state.session ~= self.session then return nil end
    return v
end
function A:state() local v = self:ledger() return v and v.state end

-- The verified owner, only while it is the loaded ledger's owner. A foreign or missing owner is
-- unknown to the authority, which then answers vanilla and quarantines a confirmed keep. With no
-- usable ledger the rules lock every keep with "ledger-review" instead.
function A:owner()
    local o, v = self:identity(), self.view
    if o and (not v or v.owner == o) then return o end
end

function A:mission(seq)
    local m = call(self.c.evidence.mission, seq)
    if m == false then return "free" elseif m == true then return "mission" end
end

function A:area(seq)
    local a = call(self.c.evidence.area, seq)
    if type(a) == "table" and a.session == self.session and a.landing == seq and type(a.permitted) == "boolean" then
        return {session=a.session, landing=a.landing, permitted=a.permitted}
    end
end

function A:stow(seq, key, oz)
    local s = call(self.c.evidence.stow, seq)
    if type(s) == "table" and s.verified == true and s.session == self.session and s.landing == seq
        and s.key == key and s.oz == oz then
        return {verified=true, session=s.session, landing=s.landing, key=s.key, oz=s.oz}
    end
end

local function holds(s, id)
    for _, e in ipairs(s and s.cooler or {}) do if e.id == id then return e end end
end

-- The one write path for a granted keep. Idempotent per landing. Returns true only when the
-- reloaded ledger holds the entry; false makes the authority leave its record untouched.
function A:commitKeep(seq, key, oz, by)
    local id = self.session..":"..seq
    if holds(self:state(), id) then return true end
    local v = self:ledger()
    if not v then return false end
    local catch = {session=self.session, landing=seq, key=key, oz=oz}
    local ctx = {owner=v.owner, session=self.session, minute=self.c.minute(), area=self:area(seq)}
    local n, why = self.L.keep(self.st, self.cat, v, catch, ctx, self:stow(seq, key, oz))
    if n then
        self.view = n
        self:note("kept", id, by, "revision", n.revision)
        return true
    end
    self.failure = why
    self:note("keep refused", id, by, tostring(why))
    self:reload()
    if holds(self:state(), id) then return true end   -- the write landed, the answer was lost
    return false
end

-- Authority ------------------------------------------------------------------------------
function A:makeAuthority(gen, baseline)
    local K, me = self.K, self
    -- Declared first so the mission callback sees the authority's latest landing (not a global).
    local auth
    auth = K.new({session=self.session, generation=gen, baseline=baseline,
        now=self.c.now,
        tierOf=function(key) local g = me.cat.fish[key] and me.cat.guide[key] return g and g.tier end,
        licenceTier=function()
            local s, minute = me:state(), me.c.minute()
            if not s or minute == nil then return nil end
            return s.expiry > minute and s.level or 0
        end,
        capacity=function() local s = me:state() return s and s.capacity or 0 end,
        stored=function() local s = me:state() return s and #s.cooler or 0 end,
        store=function(e)
            return me:commitKeep(math.tointeger(tonumber(e.landing:match(":(%d+)$"))), e.key, e.oz, e.by)
        end,
        owner=function() return me:owner() end,
        mission=function() return me:mission(auth and auth.latest) end})
    -- The shop's own gates, as reason tokens both the native prompt and the phone show.
    -- Only this instance is changed; authority.lua is used as merged.
    function auth:rules(r)
        local g = me.cat.fish[r.key] and me.cat.guide[r.key]
        if not g then return "no-species" end
        local v = me.view
        if not v or v.locked then return "ledger-review" end
        if v.readonly or v.state.claim ~= "idle" then return "claim-pending" end
        local s, minute = v.state, me.c.minute()
        if minute == nil then return "no-clock" end
        if s.level == 0 then return "licence-"..g.tier end
        if s.expiry <= minute then return "pass-expired" end
        if s.level < g.tier then return "licence-"..g.tier end
        local a = me:area(r.seq)
        if not a then return "area-unknown" end
        if not a.permitted then return "area-closed" end
        if r.seq <= s.guard then return "kept" end
        if #s.cooler + self:held(r.seq) >= s.capacity then return "full" end
    end
    self.auth, self.gen = auth, gen
    return auth:hello()
end

-- A new Lua load in the same process session: reservations are lost on purpose.
function A:restartLua(gen, baseline)
    self:reload()
    return self:makeAuthority(gen, baseline)
end

function KS.describe(K, reason)
    return KS.text[reason] or K.describe(reason)
end
function A:describe(reason) return KS.describe(self.K, reason) end

function A:landed(seq, key, oz)
    return self.auth:landed(seq, key, oz)
end

-- One native request line. Returns the acknowledgement to write, or nil to leave the file.
-- A STOWED whose evidence the ledger would refuse is quarantined here before the authority
-- sees it, so a confirmed reservation never commits without a matching stow.
function A:request(line)
    local m = self.K.parseRequest(line)
    if m and m.session == self.session and m.kind == "STOWED" and m.nonce > self.auth.lastNonce then
        local r = self.auth.landings[m.seq]
        if r and r.state == "confirmed" and not self.auth:mismatch(r, m) and r.owner == self:owner() then
            self.auth:expire()
            if r.state == "confirmed" and not self:stow(r.seq, r.key, r.oz) then
                self.auth:quarantine(r.seq, "stow-unverified", r)
            end
        end
    end
    local ok, ack = pcall(self.auth.handle, self.auth, line)
    if ok then return ack end
    -- store() could not prove the write. No answer: the native side retries the same nonce.
    self:note("request failed", tostring(self.failure or ack))
    return nil
end

function A:tick() self.auth:tick() end

-- Phone ----------------------------------------------------------------------------------
-- The keep decision for the latest landing, with the reason the button shows.
function A:keepOffer()
    local K, auth = self.K, self.auth
    local seq = auth.latest
    if not seq then return {reason="no-offer"} end
    local r = auth.landings[seq]
    local offer = {landing=seq, key=r and r.key, oz=r and r.oz}
    if not self:ledger() then offer.reason = self.view and "claim-pending" or "ledger-review" return offer end
    local m = self:mission(seq)
    if m == "mission" then offer.reason = "mission" return offer end
    if m == nil then offer.reason = "mission-unknown" return offer end
    if not self:owner() then offer.reason = "owner-unknown" return offer end
    self.tickets = self.tickets+1
    local t, why = auth:phoneTicket(self.gen.."-"..self.session.."-"..self.tickets)
    if not t then offer.reason = why return offer end
    if not self:stow(seq, r.key, r.oz) then offer.reason, offer.ticket = "stow-unverified", t return offer end
    offer.ticket, offer.enabled = t, true
    return offer
end

-- The phone's Keep press with the ticket it was shown. Returns true or false, reason.
-- Every phone gate is checked again here; the authority makes the final decision.
function A:phoneKeep(ticket)
    local bound
    for _, r in pairs(self.auth.landings) do if ticket ~= nil and r.ticket == ticket then bound = r end end
    if not bound then return false, "no-ticket" end
    local offer = self:keepOffer()
    if bound.seq ~= offer.landing then
        local ok, done, why = pcall(self.auth.phoneKeep, self.auth, ticket)
        if ok and done then return true end   -- unreachable: the authority keeps only the latest
        return false, ok and why or "write-failed"
    end
    if offer.reason then return false, offer.reason end
    local ok, done, why = pcall(self.auth.phoneKeep, self.auth, ticket)
    if not ok then return false, "write-failed" end
    return done, why
end

local function weight(oz)
    if oz < 16 then return oz.." oz" end
    return (oz//16).." lb "..(oz%16).." oz"
end

-- What the phone shows, from the same ledger the counter uses.
function A:phone()
    local p = {offer=self:keepOffer(), review=#self.auth.review}
    local s = self.view and not self.view.locked and self.view.state
    if not s then p.blocked = self.why or "ledger unavailable" return p end
    p.balance, p.capacity, p.cooler, p.level, p.expiry = s.pending, s.capacity, {}, s.level, s.expiry
    for _, e in ipairs(s.cooler) do
        p.cooler[#p.cooler+1] = {id=e.id, key=e.key, oz=e.oz, legal=e.legal,
            label=(self.cat.fish[e.key] or e.key).."  "..weight(e.oz)..(e.legal and "" or "  (not sellable)")}
    end
    p.receipts = {}
    for _, r in ipairs(s.receipts) do p.receipts[#p.receipts+1] = r.id.." "..r.kind.." +"..r.credit.." -"..r.debit end
    return p
end

function A:phoneText(p)
    p = p or self:phone()
    local out = {"== Fishing Club · phone"}
    if p.blocked then out[#out+1] = "   Club needs review: "..p.blocked
    else
        local minute = self.c.minute()
        local pass = p.level == 0 and "none" or (minute and p.expiry > minute)
            and self.shop.licences[p.level].name or "expired"
        out[#out+1] = ("   Club credit $%d   pass %s   cooler %d/%d"):format(p.balance, pass, #p.cooler, p.capacity)
        for _, e in ipairs(p.cooler) do out[#out+1] = "   ["..e.id.."] "..e.label end
    end
    local o = p.offer
    if o.landing then
        local fish = o.key and (self.cat.fish[o.key] or o.key).." "..weight(o.oz) or "catch"
        out[#out+1] = "   Keep "..fish.." (landing "..o.landing.."): "
            ..(o.enabled and "available" or ("locked · "..self:describe(o.reason)))
    end
    if p.review > 0 then out[#out+1] = "   "..p.review.." keep(s) under review" end
    return table.concat(out, "\n")
end

-- Counter --------------------------------------------------------------------------------
-- host = {tick=, position={x,y,z,verified=true}, eligible=true|false, why=}. The adapter adds
-- the ledger, owner, session, clock and mission, and commits through the same ledger view.
function A:counterEnv(host)
    local v = self.view and not self.view.locked and self.view
    return {tick=host.tick, minute=self.c.minute(), owner=self:owner(), session=self.session,
        state=v and v.state, position=host.position, mission=call(self.c.evidence.mission),
        eligible=host.eligible, why=host.why}
end

function A:counter(host, inputs)
    if self.view and self.view.locked then self:reload() end
    local view, effects = self.desk:step(self:counterEnv(host), inputs)
    for _, e in ipairs(effects) do
        local stored, final = self:counterCommit(e, host)
        if final then self.desk:acknowledge(e.token, stored) end
    end
    if #effects > 0 then view = self.desk:step(self:counterEnv(host), {}) end
    return view, effects
end

-- Returns stored, final. final=false leaves the controller to settle from the ledger.
function A:counterCommit(e, host)
    local v = self:ledger()
    if not v or e.kind ~= "commit" or self.shop.encode(v.state) ~= e.base then return nil, true end
    if self:owner() ~= v.owner or call(self.c.evidence.mission) ~= false or host.eligible ~= true then
        return nil, true
    end
    local p, at = host.position, self.c.counterAt
    if type(p) ~= "table" or p.verified ~= true or math.type(host.tick) ~= "integer" then return nil, true end
    local dx, dy, dz = p.x-at.x, p.y-at.y, p.z-at.z
    local ctx = {owner=v.owner, session=self.session, tick=host.tick, minute=self.c.minute(), channel="shop",
        proximity={supplier=self.shop.supplier.id, session=self.session, tick=host.tick,
            metres=math.sqrt(dx*dx+dy*dy+dz*dz), verified=true}}
    local n, why = self.L.confirm(self.st, self.cat, v, e.quote, ctx)
    if n then
        self.view = n
        self:note("counter", e.receipt and e.receipt.id or "?", "revision", n.revision)
        if self.shop.encode(n.state) == self.shop.encode(e.state) then return n.state, true end
        return nil, false
    end
    self:note("counter refused", tostring(why))
    if tostring(why):match("^uncertain") or why == "ambiguous write" then
        self:reload()
        return nil, false
    end
    return nil, true
end

function A:counterText(view) return self.C.text(view) end

-- Loading from a checkout -----------------------------------------------------------------
-- Tests and the walkthrough load the merged modules read-only from the repository.
function KS.modules(root)
    root = root or "."
    local K = dofile(root.."/capabilities/keep/authority.lua")
    local shop = dofile(root.."/capabilities/shop/shop.lua")
    local L = assert(loadfile(root.."/capabilities/shop/ledger/ledger.lua"))(shop)
    local C = dofile(root.."/capabilities/counter/counter.lua")
    local function read(p) local f = assert(io.open(root.."/"..p, "rb")) local t = f:read("a") f:close() return t end
    local cat = assert(shop.parse_catalogue(read("Club/species.txt"), read("Club/guide.txt")))
    return {authority=K, shop=shop, ledger=L, counter=C}, cat
end

KS.weight = weight
return KS
