-- E02c · Playable supplier counter. Lua 5.4, no I/O, no game calls.
-- The controller turns synthetic or bound inputs into screens and shop requests. It reads
-- the E02a ledger state the host injects each step, asks capabilities/shop for quotes and
-- confirmations on channel "shop", and hands the proposed state and receipt back to the
-- host. It never keeps a balance of its own, never saves and never touches the wallet.
-- Success is shown only after the host acknowledges the commit with its new state.
local M = {}

M.CONFIRM_DELAY_MS = 300   -- a confirm press this soon after the offer appeared is ignored
M.NOTICE_MS = 4000         -- how long a closing notice stays on the prompt line
M.PENDING_MS = 10000       -- after this long without an answer, "Saving..." becomes "not confirmed"

M.FAILED = "Not saved. Nothing changed"
M.UNKNOWN = "Save not confirmed yet. Check your Club receipts before trying again"
M.REVIEW = "Save needs review: the ledger does not match this receipt. Nothing more was sent"
M.WAITING = "Last save not confirmed. Check your Club receipts"

local REASONS = {
    ["proximity unknown"] = "Step up to the counter",
    ["proximity stale"] = "Step up to the counter",
    ["too far from supplier"] = "Step up to the counter",
    ["quote stale"] = "Your Club credit or cooler changed. Check the new offer",
    ["quote expired"] = "The offer expired. Select it again",
    ["wallet claim pending"] = "Finish the wallet claim in ViceMenu first",
    ["game clock unknown"] = "Game clock unavailable. Try again shortly",
    ["unknown context"] = "Shop unavailable: save owner unknown",
    ["not enough Club credit"] = "Not enough Club credit",
    ["pass already held"] = "You already hold this pass",
    ["cooler at maximum"] = "Cooler is at its largest size",
    ["fish not in cooler"] = "That fish is no longer in your cooler",
    ["not a legal entry"] = "Illicit fish are not bought here",
    ["nothing selected"] = "Select fish to sell first",
    ["credit limit"] = "Club credit is full",
    ["serial exhausted"] = "Ledger full. Report this",
    ["already applied"] = "Already done",
}
-- An actionable sentence for a shop or controller reason.
function M.explain(why)
    if type(why) ~= "string" then return "Not available" end
    if REASONS[why] then return REASONS[why] end
    local xp = why:match("^needs (%d+) XP$")
    if xp then return "Needs "..xp.." XP" end
    return "Not available: "..why
end

local function weight(oz)
    if oz < 16 then return oz.." oz" end
    return (oz//16).." lb "..(oz%16).." oz"
end
-- "catch 12" for this session's landings, otherwise the stored tag. Ids stay the key.
local function tag(id, session)
    local s, n = id:match("^([^:]+):(%d+)$")
    if s == session then return "catch "..n end
    local legacy = id:match("^legacy:[^:]+:(%d+)$")
    if legacy then return "older "..legacy end
    return id
end
local function days(minutes)
    local h = minutes//60
    return (h//24).."d "..(h%24).."h"
end

-- opts: {shop=, catalogue=, counter={x=, y=, z=}}. The counter position is injected by the
-- host and may be synthetic; the controller does not know any real location.
function M.new(opts)
    local shop = assert(opts.shop, "shop module")
    assert(opts.catalogue and type(opts.counter) == "table", "catalogue and counter")
    for _, k in ipairs({"x", "y", "z"}) do assert(type(opts.counter[k]) == "number", "counter "..k) end
    return setmetatable({shop=shop, cat=opts.catalogue, counter=opts.counter, services=opts.services,
        radius=opts.radius or shop.supplier.radius, screen="closed", focus=nil, selected={},
        held={}, lastTick=nil, lastMinute=nil, notice=nil, noticeUntil=0, offer=nil,
        pending=nil, result=nil, token=0, view=nil}, {__index=M})
end

-- A tick or game minute the controller can compare: an integer within the shop's bounds.
function M:count(v)
    return math.type(v) == "integer" and v >= 0 and v <= self.shop.MAX_COUNT
end

-- A shallow copy of the host's frame with malformed optional fields dropped before any
-- comparison or rendering. A bad game minute reads as an unknown one, a bad reason as none.
function M:clean(env)
    if type(env) ~= "table" then return nil end
    local e = {}
    for k, v in pairs(env) do e[k] = v end
    if not self:count(e.minute) then e.minute = nil end
    if type(e.why) ~= "string" or #e.why == 0 or #e.why > 80 then e.why = nil end
    return e
end

local function distance(a, b)
    local dx, dy, dz = a.x-b.x, a.y-b.y, a.z-b.z
    return math.sqrt(dx*dx+dy*dy+dz*dz)
end

-- Everything that must hold for the counter to be usable this frame. Returns a reason or nil.
function M:gate(env)
    if type(env) ~= "table" or not self:count(env.tick) then return "Clock fault" end
    if self.lastTick and env.tick < self.lastTick then return "Clock fault" end
    -- Distance first, so a blocked counter only explains itself to a player standing at it.
    local p = env.position
    if type(p) ~= "table" or p.verified ~= true or type(p.x) ~= "number" or type(p.y) ~= "number"
        or type(p.z) ~= "number" then
        return "Position unknown"
    end
    local d = distance(p, self.counter)
    if not (d <= self.radius) then return "far", d end
    if env.owner == nil or env.session == nil or type(env.state) ~= "table"
        or not self.shop.validate(env.state, self.cat) or env.owner ~= env.state.owner
        or env.session ~= env.state.session then
        return "Shop unavailable: save owner unknown"
    end
    if env.mission == true then return "Not during a mission" end
    if env.mission ~= false then return "Mission state unknown" end
    if env.eligible ~= true then return env.why or "Not available right now" end
    return nil, d
end

-- The shop context for this frame, with proximity measured now.
function M:context(env, metres)
    return {owner=env.owner, session=env.session, tick=env.tick, minute=env.minute, channel="shop",
        proximity={supplier=self.shop.supplier.id, session=env.session, tick=env.tick,
            metres=metres, verified=env.position and env.position.verified == true}}
end

-- Rows of the counter list, rebuilt from the injected state every frame.
function M:rows(env, metres)
    local s, shop, cat = env.state, self.shop, self.cat
    local ctx = self:context(env, metres)
    local rows, info = {}, {}
    info[#info+1] = "Club credit   $"..s.pending
    local held = env.minute and (s.expiry > env.minute and s.level or 0)
    if s.level == 0 then info[#info+1] = "Pass   none"
    elseif not env.minute then info[#info+1] = "Pass   "..shop.licences[s.level].name.."   time unknown"
    elseif held == 0 then info[#info+1] = "Pass   "..shop.licences[s.level].name.." expired"
    else info[#info+1] = "Pass   "..shop.licences[s.level].name.."   "..days(s.expiry-env.minute).." left" end
    info[#info+1] = "Cooler   "..#s.cooler.." of "..s.capacity.."   XP "..(s.total*shop.XP_PER_FISH)
    if s.claim ~= "idle" then info[#info+1] = "Wallet claim pending" end
    for tier, t in ipairs(shop.licences) do
        local q, why = shop.quote(s, cat, ctx, {kind="pass", tier=tier})
        local label = "Buy "..t.name.." pass   $"..t.price.."   7 days"
        local reason
        if not q then
            local st = shop.pass_status(s, tier, env.minute)
            if why == "pass already held" then reason = "Held"
            elseif st and st.xpShort > 0 and why ~= "wallet claim pending" and why ~= "game clock unknown" then
                reason = st.xpShort.." XP short"
            elseif why == "not enough Club credit" and st then reason = "$"..st.creditShort.." short"
            else reason = M.explain(why) end
        end
        rows[#rows+1] = {id="pass:"..tier, label=label, enabled=q ~= nil, reason=reason,
            request={kind="pass", tier=tier}}
    end
    local u = shop.upgrades[s.capacity]
    if u then
        local q, why = shop.quote(s, cat, ctx, {kind="upgrade"})
        local reason = not q and (why == "not enough Club credit" and "$"..(u.cost-s.pending).." short"
            or M.explain(why)) or nil
        rows[#rows+1] = {id="upgrade", label="Cooler to "..u.slots.." slots   $"..u.cost, enabled=q ~= nil,
            reason=reason, request={kind="upgrade"}}
    else
        info[#info+1] = "Cooler at its largest size"
    end
    local present, total, count = {}, 0, 0
    for _, e in ipairs(s.cooler) do
        present[e.id] = true
        local g = cat.guide[e.key]
        local label = (cat.fish[e.key] or e.key).."   "..weight(e.oz).."   "..tag(e.id, s.session)
        if e.legal and g then
            local on = self.selected[e.id] == true
            if on then total, count = total+g.price, count+1 end
            rows[#rows+1] = {id="fish:"..e.id, fish=e.id, label=(on and "[x] " or "[ ] ")..label.."   $"..g.price,
                enabled=true, selected=on}
        else
            rows[#rows+1] = {id="fish:"..e.id, fish=e.id, label="[Illicit] "..label, enabled=false,
                reason="Not bought here"}
        end
    end
    -- Selections follow fish ids. A fish that left the cooler leaves the selection.
    for id in pairs(self.selected) do if not present[id] then self.selected[id] = nil end end
    if #s.cooler > 0 then
        local ids = self:selection(s)
        local reason
        if count == 0 then reason = "Select fish to sell"
        else
            local q, why = shop.quote(s, cat, ctx, {kind="sell", ids=ids})
            if not q then reason = M.explain(why) end
        end
        rows[#rows+1] = {id="sell", label="Sell "..count.." fish   $"..total, enabled=reason == nil,
            reason=reason, request={kind="sell", ids=ids}}
    else
        info[#info+1] = "Cooler empty"
    end
    if self.services then
        for _, row in ipairs(rows) do
            local kind = row.fish and "sell" or (row.request and row.request.kind)
            if kind and not self.services[kind] then
                row.enabled, row.reason = false, "Not offered here"
            end
        end
    end
    -- An unresolved commit blocks every new one. The controller never sends a second.
    if self.pending then
        info[#info+1] = M.WAITING
        for _, r in ipairs(rows) do
            if r.request then r.enabled, r.reason = false, M.WAITING end
        end
    end
    rows[#rows+1] = {id="leave", label="Leave counter", enabled=true}
    return rows, info
end

-- Selected ids in cooler order, so the same selection always gives the same request.
function M:selection(s)
    local ids = {}
    for _, e in ipairs(s.cooler) do if self.selected[e.id] then ids[#ids+1] = e.id end end
    return ids
end

local function find(rows, id)
    for i, r in ipairs(rows) do if r.id == id then return i end end
end

-- Edge detection: a key already down is a repeat, never a fresh press.
function M:press(input)
    if type(input) ~= "table" or type(input.key) ~= "string" then return nil end
    if input.down == false then self.held[input.key] = nil; return nil end
    if input.key == "pick" then return input end      -- discrete menu activation, no hold state
    if self.held[input.key] then return nil end
    self.held[input.key] = true
    return input
end

function M:close(notice, tick)
    self.screen, self.offer, self.result, self.focus = "closed", nil, nil, nil
    self.selected = {}
    self.notice, self.noticeUntil = notice, (self:count(tick) and tick or 0)+M.NOTICE_MS
end

-- Leaves the offer and returns to the list. Nothing was asked of the host, so nothing changes.
function M:cancel(notice)
    self.screen, self.offer = "list", nil
    self.notice = notice
end

-- One frame. env = {tick=, minute=, owner=, session=, state=, position={x,y,z,verified=},
-- mission=false|true|nil, eligible=true|false|nil, why=}. inputs = {{key=, down=}, ...}.
-- Returns the view and a list of effects for the host.
function M:step(env, inputs)
    local effects = {}
    env = self:clean(env)
    if type(inputs) ~= "table" then inputs = {} end
    local why, metres = self:gate(env)
    local fault = why == "Clock fault"
    if not fault then self.lastTick = env.tick end
    -- An unanswered commit is settled from the host's ledger, whatever else happens.
    if self.pending then self:reconcile(env, fault) end
    -- A pending commit is the host's business now. Keep waiting whatever else happens.
    if self.screen == "pending" then
        for _, i in ipairs(inputs) do self:press(i) end
        return self:render(env, nil), effects
    end
    if self.screen ~= "closed" and why then
        local text = why == "far" and "You walked away" or why
        if self.offer then text = text..". Nothing was sold or bought"
        elseif self.screen == "result" then text = self.result.text end
        self:close(text, env and env.tick)
    end
    if self.screen ~= "closed" and self.offer then
        -- Stale offer: the ledger changed under it, or the game clock went backwards.
        if self.shop.fingerprint(env.state) ~= self.offer.basis then
            self:cancel(M.explain("quote stale"))
        elseif self.offer.kind == "pass" and (env.minute == nil
            or (self.lastMinute and env.minute < self.lastMinute)) then
            self:cancel("Game clock changed. Check the offer again")
        end
    end
    self.lastMinute = env and env.minute
    local rows, info
    if self.screen ~= "closed" and not why then rows, info = self:rows(env, metres) end
    local done = false
    for _, raw in ipairs(inputs) do
        -- After a commit or a close, later inputs in the frame only update which keys are held.
        local input = self:press(raw)
        if input and not done then
            local key = input.key
            if self.screen == "closed" then
                if key == "use" and not why then
                    self.screen, self.notice, self.selected = "list", nil, {}
                    rows, info = self:rows(env, metres)
                    self.focus = rows[1].id
                end
            elseif self.screen == "list" then
                local at = find(rows, self.focus) or 1
                if key == "pick" then at = find(rows, input.id) or 0; key = at > 0 and "accept" or nil end
                if key == "up" or key == "down" then
                    at = (at-1+(key == "down" and 1 or #rows-1)) % #rows+1
                    self.focus, self.notice = rows[at].id, nil
                elseif key == "back" then
                    self:close("Counter closed", env.tick)
                    done = true
                elseif key == "accept" then
                    local row = rows[at]
                    self.focus, self.notice = row.id, nil
                    if row.id == "leave" then
                        self:close("Counter closed", env.tick)
                        done = true
                    elseif not row.enabled then
                        self.notice = row.reason
                    elseif row.fish then
                        self.selected[row.fish] = not self.selected[row.fish] or nil
                        rows, info = self:rows(env, metres)
                    else
                        local q, qwhy = self.shop.quote(env.state, self.cat, self:context(env, metres), row.request)
                        if q then
                            self.screen, self.offer, self.offerAt = "confirm", q, env.tick
                        else
                            self.notice = M.explain(qwhy)
                        end
                    end
                end
            elseif self.screen == "confirm" then
                if key == "pick" then key = input.id == "confirm" and "accept" or input.id == "cancel" and "back" or nil end
                if key == "back" then
                    self:cancel("Cancelled. Nothing changed")
                elseif key == "accept" and self.pending then
                    self:cancel(M.WAITING)
                elseif key == "accept" and env.tick-self.offerAt >= M.CONFIRM_DELAY_MS then
                    local q = self.offer
                    local new, cwhy = self.shop.confirm(env.state, self.cat, q, self:context(env, metres))
                    if new then
                        self.token = self.token+1
                        self.pending = self:remember(self.token, env.state, new, cwhy, env.tick)
                        self.screen, self.offer = "pending", nil
                        effects[#effects+1] = {kind="commit", token=self.token, state=new, receipt=cwhy,
                            base=self.pending.base, quote=q}
                        done = true
                    else
                        self:cancel(M.explain(cwhy))
                    end
                end
            elseif self.screen == "result" then
                if key == "accept" or key == "back" or key == "pick" then
                    self.screen, self.result = "list", nil
                    rows, info = self:rows(env, metres)
                end
            end
        end
    end
    if self.screen == "list" then
        rows, info = self:rows(env, metres)
        if not find(rows, self.focus) then self.focus = rows[1].id end
    end
    return self:render(env, why, rows, info, metres), effects
end

-- Settling a commit ----------------------------------------------------------------------
-- The controller keeps only immutable text about a commit: the exact ledger it proposed, the
-- exact receipt, and the base it came from. The tables handed to the host are never read back.
local offerLines
local function rtext(r)
    return table.concat({r.id, r.quote, r.kind, r.credit, r.debit, table.concat(r.items, ",")}, " ")
end

function M:remember(token, base, new, receipt, tick)
    local p = {token=token, at=tick, owner=base.owner, session=base.session, serial=base.serial,
        base=self.shop.encode(base), expect=self.shop.encode(new), rid=receipt.id, quote=receipt.quote,
        receipt=rtext(receipt), receipts={}, past={},
        shown={kind=receipt.kind, credit=receipt.credit, debit=receipt.debit, n=#receipt.items, id=receipt.id},
        items={}}
    p.lines=offerLines(self,self.offer,true)
    p.lines[#p.lines+1]="Club credit   $"..new.pending
    for i, id in ipairs(receipt.items) do p.items[i] = id end
    for i, r in ipairs(base.receipts) do p.receipts[i] = rtext(r) end
    for i, s in ipairs(base.past) do p.past[i] = s end
    return p
end

-- What a ledger says about a commit:
--   "committed"  the exact receipt is there, on a history that continues the base
--   "failed"     another change took the receipt number, so this commit can never apply
--   "absent"     not applied (yet): the ledger is still at the base serial
--   "review"     the ledger contradicts the base or carries a different receipt for this quote
--   nil          unverifiable: not a valid ledger of this owner, or the receipt has scrolled out
function M:judge(ledger, p)
    if type(ledger) ~= "table" or not self.shop.validate(ledger, self.cat) or ledger.owner ~= p.owner then
        return nil
    end
    -- History must continue the base: no rewound serial, the same closed sessions, and at most
    -- the base session closed since.
    if ledger.serial < p.serial then return "review" end
    for i, s in ipairs(p.past) do if ledger.past[i] ~= s then return "review" end end
    if ledger.session == p.session then
        if #ledger.past ~= #p.past then return "review" end
    elseif #ledger.past < #p.past+1 or ledger.past[#p.past+1] ~= p.session then
        return "review"
    end
    local at
    for i, r in ipairs(ledger.receipts) do if r.id == p.rid then at = i end end
    if at then
        local r = ledger.receipts[at]
        if rtext(r) ~= p.receipt then
            if r.quote == p.quote then return "review" end
            return "failed"
        end
        -- The receipts before it must be the newest receipts of the base, in order.
        local before = at-1
        local after = #ledger.receipts - at
        if ledger.serial ~= p.serial + 1 + after
            or before ~= math.min(#p.receipts, self.shop.KEEP_RECEIPTS - 1 - after) then
            return "review"
        end
        for k = 1, before do
            if rtext(ledger.receipts[k]) ~= p.receipts[#p.receipts-before+k] then return "review" end
        end
        return "committed"
    end
    if ledger.serial == p.serial then return "absent" end
    return nil
end

-- Every frame while a commit is unsettled. Success needs the receipt in the injected ledger of
-- the verified owner; failure needs the ledger to rule the commit out, or the host's refusal
-- with a ledger that does not hold it. Anything else waits, then says it is not confirmed.
function M:reconcile(env, fault)
    local p = self.pending
    local verdict
    if env and env.owner == p.owner then verdict = self:judge(env.state, p) end
    if verdict == "committed" then return self:settle(p, true, env) end
    if verdict == "failed" or (verdict == "absent" and p.refused) then return self:settle(p, false, env) end
    if verdict == "review" then return self:unsure(p, M.REVIEW) end
    if self.screen == "pending" and not fault and env.tick-p.at >= M.PENDING_MS then
        self:unsure(p, M.UNKNOWN)
    end
end

-- The host reports the outcome of a commit effect. committed is the host's ledger after it
-- saved, or nil if it did not apply the change. Only the exact proposed ledger, receipts and
-- closed sessions included, settles it at once. Anything else is a refusal that the next
-- frame checks against the injected ledger. Returns false for a foreign or repeated token.
function M:acknowledge(token, committed)
    local p = self.pending
    if not p or token ~= p.token or p.answered then return false end
    p.answered = true
    if type(committed) == "table" and self.shop.validate(committed, self.cat)
        and self.shop.encode(committed) == p.expect then
        self:settle(p, true)
    else
        p.refused = true
    end
    return true
end

function M:settle(p, ok, env)
    self.pending = nil
    local text
    if ok then
        for _, id in ipairs(p.items) do self.selected[id] = nil end
        text = M.describe(p.shown)
    else
        text = M.FAILED
    end
    if self.screen == "pending" or self.screen == "result" then
        self.screen = "result"
        self.result = {ok=ok, text=text, lines=ok and p.lines or nil, receipt=ok and p.rid or nil, attempt=p.rid, token=p.token}
    else
        -- The player moved on while it was unconfirmed. Say how it ended.
        self.notice = (ok and "Earlier save confirmed: " or "Earlier save failed. ")..text
        if self.screen == "closed" then
            self.noticeUntil = (env and self:count(env.tick) and env.tick or 0)+M.NOTICE_MS
        end
    end
end

-- Not settled. Show it, keep watching, never resend.
function M:unsure(p, text)
    if self.screen == "pending" or (self.screen == "result" and self.result.ok == nil) then
        self.screen = "result"
        self.result = {ok=nil, text=text, attempt=p.rid, token=p.token}
    end
end

-- r: a receipt, or the summary the controller kept of one ({kind, credit, debit, n}).
function M.describe(r)
    if r.kind == "sell" then return "Sold "..(r.n or #r.items).." fish   +$"..r.credit end
    if r.kind == "pass" then return "Pass bought   -$"..r.debit end
    return "Cooler upgraded   -$"..r.debit
end

offerLines = function(self, q, paid)
    local lines = {}
    if q.kind == "sell" then
        if not paid then lines[#lines+1] = "Sell "..#q.items.." fish for $"..q.credit end
        for _, it in ipairs(q.items) do
            lines[#lines+1] = "  "..(self.cat.fish[it.key] or it.key).."   "..weight(it.oz).."   $"..it.price
        end
    elseif q.kind == "pass" then
        local name=self.shop.licences[q.tier].name
        lines[#lines+1] = paid and name.." pass   7 game days" or "Buy "..name.." pass for $"..q.debit.."   7 game days"
    else
        lines[#lines+1] = paid and "Cooler   "..q.slots.." slots" or "Upgrade cooler to "..q.slots.." slots for $"..q.debit
    end
    return lines
end

-- A plain view model: title, info lines, focusable rows, focus id, notice and hint.
function M:render(env, why, rows, info, metres)
    local v = {screen=self.screen, title="Club tackle counter", info=info or {}, rows=rows or {},
        focus=self.focus}
    if self.screen == "closed" then
        v.rows, v.info = {}, {}
        if why == nil then v.prompt = "Use the Club counter"
        elseif why ~= "far" and why ~= "Position unknown" and why ~= "Clock fault" then v.prompt = why end
        if self.notice and env and math.type(env.tick) == "integer" and env.tick < self.noticeUntil then
            v.notice = self.notice
        end
        v.hint = v.prompt and not why and "Use   Open" or nil
    elseif self.screen == "confirm" then
        v.info = offerLines(self, self.offer)
        v.info[#v.info+1] = "Club credit   $"..env.state.pending.." -> $"
            ..(env.state.pending+self.offer.credit-self.offer.debit)
        v.rows = {{id="confirm", label="Confirm", enabled=true}, {id="cancel", label="Cancel", enabled=true}}
        v.focus = "confirm"
        v.hint = "A   Confirm      B   Cancel"
    elseif self.screen == "pending" then
        v.info, v.rows = {"Saving..."}, {}
        v.hint = nil
    elseif self.screen == "result" then
        v.info = {self.result.text}
        v.receiptLines=self.result.lines
        if self.result.receipt then v.info[#v.info+1] = "Receipt "..self.result.receipt
        elseif self.result.ok == nil then v.info[#v.info+1] = "Receipt "..self.result.attempt.." not found yet" end
        v.rows = {}
        v.hint = "A   Continue"
    else
        v.hint = "A   Select      B   Close"
    end
    v.notice = v.notice or (self.screen ~= "closed" and self.notice) or nil
    return v
end

-- Text for the demo and tests.
function M.text(v)
    local out = {"== "..v.title.." · "..v.screen}
    for _, l in ipairs(v.info) do out[#out+1] = "   "..l end
    for _, r in ipairs(v.rows) do
        out[#out+1] = (r.id == v.focus and " > " or "   ")..r.label..(r.enabled and "" or "   ("..(r.reason or "unavailable")..")")
    end
    if v.prompt then out[#out+1] = "   "..v.prompt end
    if v.notice then out[#out+1] = " ! "..v.notice end
    if v.hint then out[#out+1] = "   "..v.hint end
    return table.concat(out, "\n")
end

return M
