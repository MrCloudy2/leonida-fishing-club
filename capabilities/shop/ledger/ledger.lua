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
local here = (debug.getinfo(1, "S").source:match("^@(.*[/\\])") or "./")
local shop = dofile(here.."../shop.lua")

local L = {CLUB="club.txt", ANCHOR="shop-anchor.txt", shop=shop}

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

-- Applies one shop operation to a base state taken from storage. Rules come from shop.lua.
-- op = {kind="keep", catch=, ctx=, stow=} | {kind="confirm", quote=, ctx=} | {kind="rollover", session=}
local function apply(base, cat, op)
    if type(op) ~= "table" then return nil, "unknown operation" end
    if base.claim ~= "idle" then return nil, "wallet claim pending" end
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
    if view.readonly then return nil, view.readonly end
    local text, rawAnchor = storage.read(L.CLUB), storage.read(L.ANCHOR)
    if text ~= view.text or rawAnchor ~= view.anchorText then return nil, "stale snapshot" end
    local cur, why = inspect(text, rawAnchor, cat, {owner=view.owner})
    if not cur then return nil, why end
    if cur.locked then return nil, cur.locked end
    local n, result, prior = apply(cur.state, cat, op)
    if not n then return nil, result, prior end
    -- Never let club.txt run two revisions ahead of the anchor: repair a lagging anchor first.
    if cur.anchorLag and not write(storage, L.ANCHOR, anchorText(cur.owner, cur.revision, text)) then
        view.locked = "ambiguous write"
        return nil, "anchor write failed"
    end
    local out = render(cur.club, n, cur.revision+1, cur.state, digest(text))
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
    local v, err = L.load(storage, cat, {owner=view.owner, session=n.session, verified=true})
    if not v or v.locked then return nil, "uncertain: "..tostring(v and v.locked or err) end
    return v, result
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
