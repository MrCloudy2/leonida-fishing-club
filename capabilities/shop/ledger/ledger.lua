-- E02b · One ledger for Club and shop. Lua 5.4 adapter between the real club.txt format and
-- the merged E02a transitions in ../shop.lua. All rules come from shop.lua; this file only
-- maps text to state, stores revisions and decides when to lock for review.
--
-- club.txt keeps main.lua's lines in main.lua's order. The first three lines stay where the
-- wallet bridge reads them, and "serial N" stays the wallet serial. A shop block follows:
--   shop rev <revision> <digest of the previous revision's club.txt, zeros for the import>
--   shop <line>            one per line of shop.encode(state): shop serial, guard, ids, receipts
--   shop end <digest>      digest of every byte before this line
-- shop-anchor.txt holds "anchor v1 <owner> <revision> <digest>" for the last revision known
-- to be committed. It survives a legacy writer that drops the shop block.
-- ViceHook's sandbox has no dofile, io or debug: the Club loads shop.lua itself and passes it.
local shop = ...
if type(shop) ~= "table" then
    local here = (debug.getinfo(1, "S").source:match("^@(.*[/\\])") or "./")
    shop = dofile(here.."../shop.lua")
end

local L = {CLUB="club.txt", ANCHOR="shop-anchor.txt", shop=shop}
local copyState, clubStep   -- defined with main.lua's save rules below

-- Two 32-bit FNV-style digests, 16 hex digits. Detects truncation and edits, not attacks.
local function digest(text)
    local a, b = 0x811C9DC5, 0x5AD7E994
    for i = 1, #text do
        local c = text:byte(i)
        a = ((a ~ c)*0x01000193) & 0xFFFFFFFF
        b = ((b ~ c)*0x01000193 ~ (b >> 13)) & 0xFFFFFFFF
    end
    return ("%08x%08x"):format(a, b)
end
L.digest = digest

local function lines(text)
    local out = {}
    for line in text:gmatch("([^\n]*)\n") do out[#out+1] = line end
    return out
end

-- Identity --------------------------------------------------------------------------------
-- identity = {owner=, session=, verified=true}. owner binds account, slot, lineage and lead
-- (S01). Nothing here can prove it; the integration must, and passes verified=true.
local function known(identity)
    return type(identity) == "table" and identity.verified == true
        and type(identity.owner) == "string" and type(identity.session) == "string"
        and shop.validate(shop.new(identity.owner, identity.session)) == true
end

-- Club text <-> state ---------------------------------------------------------------------
-- Split club text into main.lua lines and the shop block. Returns club, block, revision or
-- nil, reason. A text with no shop lines returns block=nil.
local function split(text)
    if type(text) ~= "string" or text:sub(-1) ~= "\n" or text:find("\r", 1, true) then
        return nil, "truncated or malformed file"
    end
    local all = lines(text)
    local first
    for i, line in ipairs(all) do
        if line:sub(1, 5) == "shop " then first = i; break end
    end
    if not first then return {lines=all}, nil end
    local rev, prev = all[first]:match("^shop rev (%d+) (%x+)$")
    local last = all[#all]:match("^shop end (%x+)$")
    if not rev or #rev > 12 or #prev ~= 16 or not last then return nil, "truncated or malformed file" end
    local body = {}
    for i = first+1, #all-1 do
        local line = all[i]:match("^shop (.*)$")
        if not line then return nil, "truncated or malformed file" end
        body[#body+1] = line
    end
    local before = table.concat(all, "\n", 1, #all-1).."\n"
    if digest(before) ~= last then return nil, "truncated or malformed file" end
    local club = {}
    for i = 1, first-1 do club[i] = all[i] end
    return {lines=club}, table.concat(body, "\n").."\n", math.tointeger(tonumber(rev)), prev
end

local HEADER = "^v1 (%d+) (%d+) (%d+) (%d+) ([1-3]) (%d+) (%S+) (%d+)$"

-- Positions of the fields the shop owns in main.lua's lines.
local function locate(club)
    local at = {kept={}}
    if not club[1] or not club[1]:match(HEADER) or not club[3]
        or not (club[4] or ""):match("^serial %d+$") then
        return nil
    end
    for i = 5, #club do
        local line = club[i]
        if line:match("^member") then
            if at.member or not line:match("^member %d+ %d+ %d+ %d+ %S+$") then return nil end
            at.member = i
        elseif line:match("^capacity") then
            if at.capacity or not line:match("^capacity %d+$") then return nil end
            at.capacity = i
        elseif line:match("^kept") then
            local key, oz, flag = line:match("^kept (%x+) (%d+) ([01])$")
            if not key then return nil end
            at.kept[#at.kept+1] = {i=i, key=key, oz=math.tointeger(tonumber(oz)), flag=flag}
        end
    end
    if not at.member or not at.capacity then return nil end
    return at
end

-- Check that main.lua's fields agree with the shop state. Legacy simulated keeps are held in
-- the shop as not legal (never sellable); their kept line keeps its original flag.
local function agree(club, s)
    local at = locate(club)
    if not at then return nil end
    local _, _, total, pending = club[1]:match(HEADER)
    local level, expiry = club[at.member]:match("^member (%d+) (%d+)")
    if tonumber(total) ~= s.total or tonumber(pending) ~= s.pending or club[3] ~= s.claim
        or tonumber(level) ~= s.level or tonumber(expiry) ~= s.expiry
        or club[at.capacity] ~= "capacity "..s.capacity or #at.kept ~= #s.cooler then
        return nil
    end
    for i, k in ipairs(at.kept) do
        local e = s.cooler[i]
        if k.key ~= e.key or k.oz ~= e.oz then return nil end
        if e.id:match("^legacy:") then
            if e.legal then return nil end
        elseif k.flag ~= (e.legal and "1" or "0") then
            return nil
        end
    end
    return at
end

-- Write the shop state into main.lua's lines, changing only the fields the shop owns.
local function render(club, s, revision, base, prev)
    local at = assert(locate(club))
    local out = {}
    for i, line in ipairs(club) do out[i] = line end
    local f = {club[1]:match(HEADER)}
    f[4] = s.pending
    out[1] = ("v1 %s %s %s %d %s %s %s %s"):format(f[1], f[2], f[3], f[4], f[5], f[6], f[7], f[8])
    out[at.member] = club[at.member]:gsub("^member %d+ %d+", ("member %d %d"):format(s.level, s.expiry))
    out[at.capacity] = "capacity "..s.capacity
    -- Original flags of legacy entries, from the previous revision's kept lines.
    local flags = {}
    for i, k in ipairs(at.kept) do
        local e = base and base.cooler[i]
        if e then flags[e.id] = k.flag end
    end
    local kept = {}
    for _, e in ipairs(s.cooler) do
        local flag = e.id:match("^legacy:") and assert(flags[e.id]) or (e.legal and "1" or "0")
        kept[#kept+1] = ("kept %s %d %s"):format(e.key, e.oz, flag)
    end
    -- Replace the old kept lines with the new ones at the first kept position.
    local final, placed = {}, false
    local anchorLine = at.kept[1] and at.kept[1].i or at.capacity
    for i, line in ipairs(out) do
        local isKept = line:match("^kept ")
        if not isKept then final[#final+1] = line end
        if i == anchorLine and not placed then
            for _, k in ipairs(kept) do final[#final+1] = k end
            placed = true
        end
    end
    local text = table.concat(final, "\n").."\n".."shop rev "..revision.." "..prev.."\n"
    for line in shop.encode(s):gmatch("([^\n]*)\n") do text = text.."shop "..line.."\n" end
    return text.."shop end "..digest(text).."\n"
end
L.render = render

-- Views -----------------------------------------------------------------------------------
-- A view is one loaded revision: {state=, club=lines, revision=, text=, anchorText=, owner=}.
-- locked=reason means: stop all shop actions and keep the files for manual review.
-- readonly=reason means: the files are consistent but no shop action may run now.
local function locked(reason) return {locked=reason} end
local ZERO = ("0"):rep(16)

local function parseAnchor(raw)
    if raw == nil then return nil end
    local owner, rev, d = tostring(raw):match("^anchor v1 (%S+) (%d+) (%x+)\n$")
    if not owner or #rev > 12 or #d ~= 16 then return false end
    return {owner=owner, revision=math.tointeger(tonumber(rev)), digest=d}
end
local function anchorText(owner, revision, text)
    return ("anchor v1 %s %d %s\n"):format(owner, revision, digest(text))
end

-- Checks one pair of file texts. Returns a view, a locked view, or nil and a refusal.
local function inspect(text, rawAnchor, cat, identity)
    local anchor = parseAnchor(rawAnchor)
    if anchor == false then return locked("anchor unreadable") end
    if type(text) ~= "string" then
        if anchor then return locked("club file missing") end
        return nil, "no club file"
    end
    local club, block, revision, prev = split(text)
    if not club then return locked(block) end
    if not anchor then
        if block then return locked("anchor missing") end
        return nil, "needs import"
    end
    if anchor.owner ~= identity.owner then return nil, "wrong owner" end
    -- A legacy writer rewrote club.txt without the shop block. Never regenerate it.
    if not block then return locked("shop metadata discarded") end
    if revision < anchor.revision then return locked("older snapshot than anchor") end
    if revision == anchor.revision then
        if digest(text) ~= anchor.digest then return locked("competing snapshot") end
    elseif revision == anchor.revision+1 then
        -- The anchor lags one write. Only the direct successor of the anchored text counts.
        if prev ~= anchor.digest then return locked("not a successor of the anchor") end
    else
        return locked("revision gap")
    end
    local s, why = shop.decode(block, cat)
    if not s then return locked(why) end
    if s.owner ~= identity.owner then return locked("owner mismatch") end
    if not agree(club.lines, s) then return locked("club and shop disagree") end
    return {state=s, club=club.lines, revision=revision, text=text, anchorText=rawAnchor,
        owner=identity.owner, anchorLag=revision == anchor.revision+1}
end

local function write(storage, name, text)
    local done, ok = pcall(storage.replace, name, text)
    return done and ok and true or false
end

-- Import an existing club.txt once. Older v1 files without the claim and serial lines are
-- normalised the way main.lua upgrades them. Never promotes a simulated keep to a sale.
-- Returns a view, or nil and a reason; a write that may have landed reports "uncertain".
function L.import(storage, cat, identity)
    if not known(identity) then return nil, "unknown owner" end
    if parseAnchor(storage.read(L.ANCHOR)) ~= nil then return nil, "already imported" end
    local text = storage.read(L.CLUB)
    if type(text) ~= "string" then return nil, "no club file" end
    local club, block = split(text)
    if not club then return nil, block end
    if block then return nil, "shop block without anchor" end
    local ls = club.lines
    if #ls == 2 then ls[3], ls[4] = "idle", "serial 0" end   -- early v1
    local plain = table.concat(ls, "\n").."\n"
    local s, why = shop.from_club(plain, identity.owner, cat)
    if not s then return nil, why end
    -- Older files may lack membership and capacity lines; add main.lua's defaults after serial
    -- (or the cup line) so every later revision has one place for them.
    local at = 4
    if (ls[5] or ""):match("^cup ") then at = 5 end
    if not plain:find("\nmember ") then table.insert(ls, at+1, "member 0 0 0 0 -"); at = at+1 end
    if not plain:find("\ncapacity ") then table.insert(ls, at+1, "capacity 6") end
    for _, e in ipairs(s.cooler) do e.legal = false end   -- simulated keeps: never sellable
    if s.session ~= identity.session then
        s, why = shop.rollover(s, identity.session)
        if not s then return nil, why end
    end
    local out = render(ls, s, 1, {cooler=s.cooler}, ZERO)
    if storage.read(L.CLUB) ~= text or storage.read(L.ANCHOR) ~= nil then return nil, "stale snapshot" end
    if not write(storage, L.CLUB, out) then return nil, "uncertain: club write failed" end
    if not write(storage, L.ANCHOR, anchorText(identity.owner, 1, out)) then
        return nil, "uncertain: anchor write failed"
    end
    local v, err = L.load(storage, cat, identity)
    if not v or v.locked then return nil, "uncertain: "..tostring(v and v.locked or err) end
    return v
end

-- main.lua's own saves (E02e) ------------------------------------------------------------
-- Once imported, main.lua writes club.txt only through this step. It may change its own lines
-- (cup, fish, order, recent, challenges, last catch, seq) and three shared fields, under rules
-- taken from main.lua: landings never go backwards; credit only grows with landings, by at
-- most the largest contract reward plus a timed challenge per landing; a wallet claim opens
-- for the whole balance with the next wallet serial and settles once, paid (minus its amount)
-- or blocked (unchanged), or moves to review. Pass, expiry, capacity, kept lines, receipts,
-- shop serial and guard stay as stored. Anything else refuses and nothing is written.
L.MAX_REWARD = 150 + 125   -- Heavy Lifter plus a timed challenge, checked against main.lua in tests

copyState = function(s, cat)
    return assert(shop.decode(shop.encode(s), cat))
end

local function claimOf(c)
    if c == "idle" then return "idle" end
    local serial, amount = c:match("^claim %d+ (%d+) (%d+) %d+ %d+$")
    if serial then return "claim", math.tointeger(tonumber(serial)), math.tointeger(tonumber(amount)) end
    if c:match("^review ") then return "review" end
end

clubStep = function(base, cat, old, new, session)
    if type(new) ~= "table" or #new < 4 then return nil, "malformed club save" end
    for i = 1, #new do
        local line = new[i]
        if type(line) ~= "string" or #line > 512 or line:find("[\r\n]") or line:sub(1, 5) == "shop "
            or line:match("^shop$") then
            return nil, "malformed club save"
        end
    end
    for k in pairs(new) do
        if math.type(k) ~= "integer" or k < 1 or k > #new then return nil, "malformed club save" end
    end
    local at, was = locate(new), locate(old)
    if not at or not was then return nil, "malformed club save" end
    -- Kept lines are shop-owned, including the original flags of legacy entries.
    if #at.kept ~= #was.kept then return nil, "club save changes shop fields" end
    for i, k in ipairs(at.kept) do
        if new[k.i] ~= old[was.kept[i].i] then return nil, "club save changes shop fields" end
    end
    local run, seq, total, pending = new[1]:match(HEADER)
    local run0, seq0 = old[1]:match(HEADER)
    total, pending = math.tointeger(tonumber(total)), math.tointeger(tonumber(pending))
    seq, seq0 = math.tointeger(tonumber(seq)), math.tointeger(tonumber(seq0))
    -- Landings are counted from main.lua's journal position. Within one session the position
    -- only moves forward and each landing uses at least one journal entry. The position resets
    -- only for the process session the view was loaded under. So no landing is counted twice.
    if not total or not pending or not seq or not seq0 then return nil, "malformed club save" end
    local steps
    if run == run0 then
        steps = seq - seq0
    elseif type(session) == "string" and run == session then
        steps = seq
    end
    if not steps or steps < 0 or total - base.total > steps then return nil, "club save not allowed" end
    local w0 = math.tointeger(tonumber(old[4]:match("^serial (%d+)$")))
    local w1 = math.tointeger(tonumber(new[4]:match("^serial (%d+)$")))
    if not w0 or not w1 then return nil, "malformed club save" end
    local claim = new[3]
    local k0, s0, a0 = claimOf(base.claim)
    local k1, s1, a1 = claimOf(claim)
    local dt, dp = total - base.total, pending - base.pending
    local ok = false
    if not k0 or not k1 or dt < 0 then
        ok = false
    elseif claim == base.claim then
        ok = w1 == w0 and dp >= 0 and dp <= L.MAX_REWARD*dt
    elseif k0 == "idle" and k1 == "claim" then
        -- The LOOP2 trip may pay part of the balance (wallet cap, proceeds saved for a purchase).
        local part = cat.trip and base.owner == "loop1" and a1 and a1 < base.pending
        ok = dt == 0 and dp == 0 and w1 == w0+1 and s1 == w1 and (a1 == base.pending or part) and a1 > 0
    elseif k0 == "claim" and k1 == "idle" then
        ok = dt == 0 and w1 == w0 and (dp == 0 or dp == -a0)
    elseif k0 == "claim" and claim == "review "..base.claim then
        ok = dt == 0 and dp == 0 and w1 == w0
    end
    if not ok then return nil, "club save not allowed" end
    local n = copyState(base, cat)
    n.total, n.pending, n.claim = total, pending, claim
    if not shop.validate(n, cat) or not agree(new, n) then return nil, "club save changes shop fields" end
    return n, "saved"
end

-- Applies one shop operation to a base state taken from storage. Rules come from shop.lua.
-- op = {kind="keep", catch=, ctx=, stow=} | {kind="confirm", quote=, ctx=} | {kind="rollover", session=}
local function apply(base, cat, op, club)
    if type(op) ~= "table" then return nil, "unknown operation" end
    if op.kind == "club" then return clubStep(base, cat, club, op.lines, op.session) end
    if base.claim ~= "idle" then return nil, "wallet claim pending" end
    -- Only the separately packaged practice catalogue supports simulated retention.
    if cat.trip and base.owner=="loop1" then
        local T=cat.trip
        local career=T.career
        if op.kind=="practice" then
            if type(op.legal)~="boolean" then return nil,"class missing" end
            local st,b=nil,base
            if career then
                -- LOOP2: permits gate legal keeps, rank gates the dealer, a protected legal keep
                -- spends one tag in this same commit. Off-book retention skips the permit check.
                st=career:parse(club)
                local ok,why=career:keep(st,op.catch and op.catch.key,op.legal,T.ctx(base,st))
                if not ok then return nil,why end
                if not op.legal then
                    b=copyState(base,cat)
                    b.level=#shop.licences
                    b.expiry=math.max(b.expiry,(type(op.ctx)=="table" and math.tointeger(op.ctx.minute) or 0)+1)
                end
            end
            local n,id=shop.keep(b,cat,op.catch,op.ctx)
            if not n then return nil,id end
            n.level,n.expiry=base.level,base.expiry
            n.cooler[#n.cooler].legal=op.legal
            if st then career:write(club,st) end
            return n,id
        elseif op.kind=="career" and career then
            local st=career:parse(club)
            st.clock=math.max(st.clock,T.now())
            local ctx=T.ctx(base,st)
            local level=ctx.level
            local done,debit,note=career:op(st,{kind=op.op,track=op.track,recipe=op.recipe,item=op.item},ctx,base.pending)
            if not done then return nil,debit end
            local n=copyState(base,cat)
            n.pending=n.pending-debit
            if ctx.level~=level then n.level=ctx.level end
            if not shop.validate(n,cat) then return nil,"refused" end
            career:write(club,st)
            return n,note
        elseif op.kind=="confirm" and career then
            local n,receipt,prior=shop.confirm(base,cat,op.quote,op.ctx)
            if not n then return nil,receipt,prior end
            if receipt.kind=="sell" then
                -- One sale, its order deliveries, at most one bonus per completed order and any
                -- reserved purchase it funds: all in this revision or none of it.
                local st=career:parse(club)
                st.clock=math.max(st.clock,T.now())
                local ctx=T.ctx(base,st)
                local byId,items={},{}
                for _,e in ipairs(base.cooler) do byId[e.id]=e end
                -- The counter decides the buyer: the dealer takes legal fish only for its job.
                local track=T.saleTrack and T.saleTrack() or nil
                for _,id in ipairs(receipt.items) do
                    local e=byId[id]
                    items[#items+1]={id=id,key=e.key,legal=e.legal,track=track}
                end
                local _,bonus=career:settle(st,items,receipt.id,ctx)
                n.pending=n.pending+bonus
                local level=ctx.level
                n.pending=n.pending-career:fund(st,ctx,n.pending)
                if ctx.level~=level then n.level=ctx.level end
                if not shop.validate(n,cat) then return nil,"refused" end
                career:write(club,st)
            end
            return n,receipt
        elseif op.kind=="lead" then
            if cat.trip.owned(club) or base.pending<cat.trip.cost then return nil,"Lead unavailable" end
            local n=copyState(base,cat)
            n.pending=n.pending-cat.trip.cost
            club[#club+1]="trip lead "..cat.trip.cost
            return n,"lead"
        end
    end
    if op.kind == "rollover" then return shop.rollover(base, op.session) end
    if op.kind == "keep" then
        local stow, catch = op.stow, op.catch
        if type(stow) ~= "table" or stow.verified ~= true or type(catch) ~= "table"
            or stow.session ~= catch.session or stow.landing ~= catch.landing
            or stow.key ~= catch.key or stow.oz ~= catch.oz then
            return nil, "stow unverified"
        end
        return shop.keep(base, cat, catch, op.ctx)
    elseif op.kind == "confirm" then
        return shop.confirm(base, cat, op.quote, op.ctx)
    elseif op.kind == "enrol" then
        -- E04: records the story-money journal epoch once. Nothing else changes.
        if base.pay ~= nil then return nil, "already enrolled" end
        local n = copyState(base, cat)
        n.pay = op.epoch
        if not shop.validate(n, cat) then return nil, "refused" end
        return n, op.epoch
    elseif op.kind == "discard" then
        local n = copyState(base, cat)
        for i, e in ipairs(n.cooler) do
            if e.id == op.id then
                table.remove(n.cooler, i)
                if not shop.validate(n, cat) then return nil, "refused" end
                return n, op.id
            end
        end
        return nil, "unknown entry"
    end
    return nil, "unknown operation"
end

-- Commits one operation as the next revision. The base is re-read and re-checked from storage,
-- so a stale or edited view cannot supply it, and the new state is always a shop.lua
-- transition of that base. Returns true, result, newState or nil, reason[, prior receipt].
-- "ambiguous write" means the new revision may or may not have landed: reload to decide.
function L.commit(storage, cat, view, op)
    if type(view) ~= "table" then return nil, "unknown view" end
    if view.locked then return nil, view.locked end
    -- A new session waiting on an old claim still records landings and settles the claim.
    if view.readonly and not (type(op) == "table" and op.kind == "club"
        and view.readonly == "wallet claim pending") then
        return nil, view.readonly
    end
    local text, rawAnchor = storage.read(L.CLUB), storage.read(L.ANCHOR)
    if text ~= view.text or rawAnchor ~= view.anchorText then return nil, "stale snapshot" end
    local cur, why = inspect(text, rawAnchor, cat, {owner=view.owner})
    if not cur then return nil, why end
    if cur.locked then return nil, cur.locked end
    local n, result, prior = apply(cur.state, cat, op, cur.club)
    if not n then return nil, result, prior end
    -- Never let club.txt run two revisions ahead of the anchor: repair a lagging anchor first.
    if cur.anchorLag and not write(storage, L.ANCHOR, anchorText(cur.owner, cur.revision, text)) then
        view.locked = "ambiguous write"
        return nil, "anchor write failed"
    end
    local out = render(op.kind == "club" and op.lines or cur.club, n, cur.revision+1, cur.state, digest(text))
    if not write(storage, L.CLUB, out) then
        view.locked = "ambiguous write"
        return nil, "ambiguous write"
    end
    -- Never advance an anchor on a successful return alone.
    if storage.read(L.CLUB) ~= out then
        view.locked = "ambiguous write"
        return nil, view.locked
    end
    -- The anchor may lag one revision after a failure here; load accepts exactly that.
    write(storage, L.ANCHOR, anchorText(cur.owner, cur.revision+1, out))
    view.locked = "superseded"   -- reload to continue from the new revision
    return true, result, n
end

-- Load the current revision. Returns a view, a locked view, or nil and a refusal that wrote
-- nothing (unknown or wrong owner, not imported).
function L.load(storage, cat, identity)
    if not known(identity) then return nil, "unknown owner" end
    local view, why = inspect(storage.read(L.CLUB), storage.read(L.ANCHOR), cat, identity)
    if not view or view.locked then return view, why end
    view.session = identity.session   -- the process session this view was loaded under
    if view.state.session ~= identity.session then
        if view.state.claim ~= "idle" then
            view.readonly = "wallet claim pending"   -- settle the claim before a new session
            return view
        end
        -- New game session: close the old one through the shop rules and commit at once.
        local ok, err = L.commit(storage, cat, view, {kind="rollover", session=identity.session})
        if not ok then return locked(err) end
        local v, lerr = L.load(storage, cat, identity)
        if not v or v.locked then return locked("uncertain: "..tostring(v and v.locked or lerr)) end
        return v
    end
    return view
end

-- Shop actions through the ledger. Each returns newView, result or nil, reason[, receipt].
-- A result is only returned when the committed revision reads back cleanly.
local function act(storage, cat, view, op)
    local ok, result, n = L.commit(storage, cat, view, op)
    if not ok then return nil, result, n end
    local v, err = L.load(storage, cat, {owner=view.owner, session=view.session or n.session, verified=true})
    if not v or v.locked then return nil, "uncertain: "..tostring(v and v.locked or err) end
    return v, result
end

function L.practice(storage, cat, view, op)
    -- discard: the trip Cooler's Throw out. Removes one entry by id, no money changes.
    if op.kind=="practice" or op.kind=="lead" or op.kind=="career" or op.kind=="discard" then return act(storage,cat,view,op) end
end

function L.quote(view, cat, ctx, request)
    if view.locked then return nil, view.locked end
    if view.readonly then return nil, view.readonly end
    return shop.quote(view.state, cat, ctx, request)
end

function L.confirm(storage, cat, view, q, ctx)
    return act(storage, cat, view, {kind="confirm", quote=q, ctx=ctx})
end

-- stow = {verified=true, session=, landing=, key=, oz=} from the E01 controller after the
-- game confirmed the fish was stowed. Anything else refuses before the shop is asked.
function L.keep(storage, cat, view, catch, ctx, stow)
    return act(storage, cat, view, {kind="keep", catch=catch, ctx=ctx, stow=stow})
end

-- main.lua's own save: lines is main.lua's club.txt without a shop block, as a list of lines.
function L.save(storage, cat, view, lines)
    return act(storage, cat, view, {kind="club", lines=lines, session=type(view) == "table" and view.session})
end

-- E04: records the payments journal epoch in the ledger, once, before the journal exists.
function L.enrol(storage, cat, view, epoch)
    return act(storage, cat, view, {kind="enrol", epoch=epoch})
end

-- Removes one cooler entry by id (the Club's discard button). No credit changes.
function L.discard(storage, cat, view, id)
    return act(storage, cat, view, {kind="discard", id=id})
end

-- Storage over ViceHook 0.9.0's vh.read_file and vh.write_file (temp file and rename, raises
-- on failure, returns nothing on success).
function L.vh(vh)
    return {
        read=function(name) return vh.read_file(name) end,
        replace=function(name, text) vh.write_file(name, text); return true end,
    }
end

-- Plain storage over a directory (temp file and rename). Tests use an injected one.
function L.files(dir)
    local function path(name) return dir.."/"..name end
    return {
        read=function(name)
            local f = io.open(path(name), "rb")
            if not f then return nil end
            local t = f:read("a"); f:close(); return t
        end,
        replace=function(name, text)
            local tmp = path(name..".tmp")
            local f = assert(io.open(tmp, "wb"))
            assert(f:write(text)); assert(f:close())
            return assert(os.rename(tmp, path(name)))
        end,
    }
end

return L
