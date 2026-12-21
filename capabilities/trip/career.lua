-- LOOP2 career: two repeatable order tracks, variety ranks, permits, harvest tags and reserved
-- purchases for the disposable cash trip. Pure Lua 5.4, no I/O. State lives in "career ..." lines
-- of club.txt and only changes inside one ledger commit (ledger.lua apply), so a sale, its order
-- progress, its completion bonus and any reserved purchase it funds land together or not at all.
-- Prices and timings are playtest values (docs/fishing-progression.md, capabilities/trip/balance.py).
local C = {}

-- Variety ranks: distinct species landed (releases count). Dealer bids and dealer access rise
-- with rank. Cooldowns are active play time in ms after a completed order: halved at Regular,
-- removed from Specialist (endless rerolls).
C.RANKS = {
    -- dealerTier: the highest tier the dealer takes off-book. Tier 2 from the start, so the first
    -- black market jobs (endangered Yellowtail) work as soon as the market opens.
    {name="Starter", species=0, dealer=125, dealerTier=2, cool={legal=300000, dealer=180000}},
    {name="Regular", species=3, dealer=160, dealerTier=2, cool={legal=150000, dealer=90000}},
    {name="Specialist", species=8, dealer=200, dealerTier=3, cool={legal=0, dealer=0}},
    {name="Pro", species=15, dealer=250, dealerTier=3, cool={legal=0, dealer=0}},
}
-- Legal list price per guide dollar by species tier, and the permit that unlocks legal keeps.
C.LEGAL = {6, 8, 10}
C.PER_LB = 2
-- Passes are permanent once bought (owner, LOOP2 review): fewer, larger investments.
C.PERMITS = {{name="Basic pass", cost=0}, {name="Coastal permit", cost=4000}, {name="Offshore permit", cost=10000}}
C.PROTECTED_PREMIUM = 150   -- percent of list for a tagged (certified) legal harvest
C.RESTRICTED_PREMIUM = 130  -- percent extra the dealer pays for an endangered species
C.FENCE = 80                -- percent of the club list the dealer pays for an ordinary fish kept without a licence
C.TAG_SHARE = 35            -- tag price, percent of the certified legal list, rounded to $25
-- Club fiction only. Separate from real conservation status and the game's population rules.
C.PROTECTED = {"Hogfish", "Northern Red Snapper", "Black Grouper", "Common Snook", "Permit", "Cobia"}
-- Endangered: never legal to keep. Only these (and fish kept without a licence) are poached.
C.PROHIBITED = {"Yellowtail Snapper", "Spotted Moray Eel", "Atlantic Tarpon"}
-- Challenge weights in ounces: +25% of list above them (LOOP1 trial rule, unchanged).
C.TARGETS = {["Stoplight Parrotfish"]=32, ["Channel Catfish"]=98, ["Atlantic Spadefish"]=96, Permit=322, Cobia=337}
-- Species landed live in LOOP1 (owner play). Starter recipes use only these.
C.KNOWN = {["Stoplight Parrotfish"]=true, ["Littlehead Porgy"]=true, ["Northern Red Snapper"]=true,
    ["Yellowtail Snapper"]=true, Hogfish=true, ["Bluestriped Grunt"]=true, ["Atlantic Spanish Mackerel"]=true}
C.LEGAL_BONUS = {40, 80, 130, 200}         -- fixed completion reward per requested fish, by rank
C.DEALER_BONUS = {40, 50, 60, 75}          -- percent of the order's dealer bids, by rank
C.VARIETY = 25                             -- percent more bonus per extra species in a bundle
C.KEEP_DONE, C.KEEP_BUYS, C.MAX_RESERVE = 6, 6, 3
-- One free skip per order (owner, LOOP2 playtest). A second skip, or abandoning an accepted
-- order, refuses it: the next offer on that track waits this long in active play at every rank,
-- then comes with a free skip again.
C.REFUSE = {legal=300000, dealer=180000}
C.RECIPES = {
    legal = {
        {id="pier", name="Pier Pair", stage=1, fish={{"Stoplight Parrotfish", 2}}},
        {id="porgy", name="Porgy Plate", stage=1, fish={{"Littlehead Porgy", 2}}},
        {id="mackparrot", name="Mackerel & Parrot", stage=1, fish={{"Atlantic Spanish Mackerel", 1}, {"Stoplight Parrotfish", 2}}},
        {id="grunt", name="Grunt Supper", stage=1, fish={{"Bluestriped Grunt", 2}, {"Littlehead Porgy", 1}}},
        {id="basket", name="Freshwater Basket", stage=2, fish={{"Bluegill", 2}, {"Largemouth Bass", 1}}},
        {id="striped", name="Striped Bass Pair", stage=2, fish={{"Striped Bass", 2}}},
        {id="spade", name="Spadefish Feast", stage=2, fish={{"Atlantic Spadefish", 2}, {"Striped Bass", 1}}},
        {id="coastal", name="Coastal Catch", stage=2, fish={{"Rock Sea Bass", 2}, {"Tiger Grouper", 1}}},
        {id="market", name="Market Mix", stage=3, fish={{"Channel Catfish", 1}, {"American Eel", 1}, {"Leonida Gar", 1}}},
        {id="cull", name="Lionfish Cull", stage=3, fish={{"Red Lionfish", 3}}},
        {id="saltfish", name="Salt Fish Special", stage=4, fish={{"Salt Fish", 2}, {"Red Lionfish", 1}}},
    },
    -- Black market jobs. Early jobs want only endangered fish; from stage 3 the dealer also
    -- orders ordinary fish and pays dealer rates for them.
    dealer = {
        {id="snapper", name="Snapper Drop", stage=1, fish={{"Yellowtail Snapper", 2}}},
        {id="yellowtail", name="Yellowtail Run", stage=1, fish={{"Yellowtail Snapper", 3}}},
        {id="moray", name="Moray Contract", stage=2, fish={{"Spotted Moray Eel", 1}, {"Yellowtail Snapper", 1}}},
        {id="reef", name="Reef Secrets", stage=2, fish={{"Yellowtail Snapper", 2}, {"Spotted Moray Eel", 1}}},
        {id="hogbox", name="Hog Box", stage=3, fish={{"Hogfish", 2}, {"Yellowtail Snapper", 1}}},
        {id="chef", name="Chef's Table", stage=3, fish={{"Hogfish", 1}, {"Northern Red Snapper", 1}, {"Yellowtail Snapper", 1},
            {"Spotted Moray Eel", 1}}},
        {id="tarpon", name="Tarpon Trophy", stage=4, fish={{"Atlantic Tarpon", 1}, {"Spotted Moray Eel", 1}}},
        {id="banquet", name="Private Banquet", stage=4, fish={{"Red Lionfish", 2}, {"Spotted Moray Eel", 1}, {"Hogfish", 1},
            {"Northern Red Snapper", 1}}},
    },
}
C.TRACKS = {"legal", "dealer"}
-- Better orders open by grinding: completed orders of that track needed for each stage.
C.STAGES = {legal={0, 2, 5, 9}, dealer={0, 2, 4, 7}}
-- The black market (dealer jobs and poaching) opens after this many completed club orders.
-- After that every black market job needs one more club order first: keep doing both.
-- Order serials only advance on completion, so they double as the counts.
C.MARKET_UNLOCK = 2
C.BUYER = {legal="Clubhouse", dealer="Dealer 9"}

-- Lure class from the guide text. "Small or large saltwater*" bites on the small lure.
local function lureClass(lure)
    if lure:match("^Candy") then return "candy" end
    local size, water = lure:match("^(%a+).-(%a+water)")
    if lure:match("^Small or large") then size = "Small" end
    return size and (size:lower().." "..water:lower()) or lure:lower()
end
C.lureClass = lureClass

local function int(v) return math.tointeger(tonumber(v)) end

function C.new(cat)
    local self = setmetatable({cat=cat, key={}, protected={}, prohibited={}}, {__index=C})
    for key, name in pairs(cat.fish) do self.key[name] = key end
    for _, n in ipairs(C.PROTECTED) do if self.key[n] then self.protected[self.key[n]] = true end end
    for _, n in ipairs(C.PROHIBITED) do if self.key[n] then self.prohibited[self.key[n]] = true end end
    self.recipes = {}
    for _, track in ipairs(C.TRACKS) do
        self.recipes[track] = {}
        for _, r in ipairs(C.RECIPES[track]) do
            local fish, ok = {}, true
            for _, f in ipairs(r.fish) do
                local key = self.key[f[1]]
                if not key or not cat.guide[key] then ok = false break end
                fish[#fish+1] = {key=key, count=f[2]}
            end
            if ok then
                self.recipes[track][#self.recipes[track]+1] = {id=r.id, name=r.name, stage=r.stage, fish=fish}
                self.recipes[r.id] = self.recipes[track][#self.recipes[track]]
            end
        end
    end
    return self
end

-- Ranks and prices ---------------------------------------------------------------------------
function C:rank(distinct)
    local r = 1
    for i, t in ipairs(C.RANKS) do if distinct >= t.species then r = i end end
    return r
end
function C:tier(key) return self.cat.guide[key] and self.cat.guide[key].tier or 3 end
-- Legal list for one fish before weight. Protected species carry the certified premium.
function C:list(key)
    local g = self.cat.guide[key]
    if not g then return 0 end
    local list = g.price*C.LEGAL[g.tier]
    if self.protected[key] then list = list*C.PROTECTED_PREMIUM//100 end
    return list
end
function C:dealerList(key, rank)
    local g = self.cat.guide[key]
    if not g then return 0 end
    local list = g.price*C.LEGAL[g.tier]*C.RANKS[rank].dealer//100
    if self.prohibited[key] then list = list*C.RESTRICTED_PREMIUM//100 end
    return list
end
-- buyer: "club" or "market" (default: club for a legal fish, market for a poached one). The
-- dealer pays dealer rates for endangered fish and for legal fish its job asks for, and a fence
-- rate for an ordinary fish kept without a licence, so licences stay worth buying.
function C:dealerPrice(key, legal, rank)
    if legal or self.prohibited[key] then return self:dealerList(key, rank) end
    -- Fence: the plain list, never the certified premium a tagged legal keep earns.
    local g = self.cat.guide[key]
    return g and g.price*C.LEGAL[g.tier]*C.FENCE//100 or 0
end
function C:price(key, oz, legal, rank, buyer)
    local market = buyer == "market" or (buyer == nil and not legal)
    local base = market and self:dealerPrice(key, legal, rank) or self:list(key)
    if base < 1 then return 0 end
    local t = C.TARGETS[self.cat.fish[key]]
    local extra = (oz//16)*C.PER_LB + ((t and oz > t) and (self:list(key)+2)//4 or 0)
    return base + extra
end
function C:tagCost(key)
    if not self.protected[key] then return nil end
    return math.max(25, (self:list(key)*C.TAG_SHARE//100+12)//25*25)
end

-- State ---------------------------------------------------------------------------------------
-- career clock <ms>                          active play time
-- career rank <n>                            highest rank seen (first appearance is logged once)
-- career order <track> <serial> <skips> <recipe|-> <until> <bonus> <prev|-> <progress|-> <free>
--   free: 1 the free skip is left, 0 it is used, 2 refused (waiting, free again afterwards).
--   Saves without it load with the free skip left.
-- career deliver <track> <serial> <item id> <receipt>
-- career done <track> <serial> <recipe> <receipt> <bonus>
-- career tag <key> <count>
-- career reserve <item> <cost>               item: permit2, permit3 or tag:<key>
-- career buy <item> <cost> <n>
function C:parse(lines)
    local st = {clock=0, rank=1, orders={}, deliver={}, done={}, tags={}, reserve={}, buys={}, distinct=0}
    for _, line in ipairs(lines) do
        if line:match("^fish %x+ ") then st.distinct = st.distinct+1 end
        local w = {}
        for word in line:gmatch("%S+") do w[#w+1] = word end
        if w[1] == "career" then
            local k = w[2]
            if k == "clock" then st.clock = int(w[3]) or 0
            elseif k == "rank" then st.rank = int(w[3]) or 1
            elseif k == "order" and (w[3] == "legal" or w[3] == "dealer") then
                local prog = {}
                if w[10] and w[10] ~= "-" then for n in w[10]:gmatch("%d+") do prog[#prog+1] = int(n) end end
                st.orders[w[3]] = {serial=int(w[4]) or 1, skips=int(w[5]) or 0, recipe=w[6] ~= "-" and w[6] or nil,
                    ["until"]=int(w[7]) or 0, bonus=int(w[8]) or 0, prev=w[9] ~= "-" and w[9] or nil, progress=prog,
                    free=int(w[11]) or 1}
            elseif k == "deliver" then st.deliver[#st.deliver+1] = {track=w[3], serial=int(w[4]), id=w[5], receipt=w[6]}
            elseif k == "done" then st.done[#st.done+1] = {track=w[3], serial=int(w[4]), recipe=w[5], receipt=w[6], bonus=int(w[7])}
            elseif k == "tag" then st.tags[w[3]] = int(w[4]) or 0
            elseif k == "reserve" then st.reserve[#st.reserve+1] = {item=w[3], cost=int(w[4])}
            elseif k == "buy" then st.buys[#st.buys+1] = {item=w[3], cost=int(w[4]), n=int(w[5])} end
        end
    end
    for _, t in ipairs(C.TRACKS) do
        st.orders[t] = st.orders[t] or {serial=1, skips=0, ["until"]=0, bonus=0, progress={}, free=1}
    end
    st.rankNow = self:rank(st.distinct)
    return st
end

function C:lines(st)
    local out = {"career clock "..math.max(0, st.clock), "career rank "..st.rank}
    for _, t in ipairs(C.TRACKS) do
        local o = st.orders[t]
        out[#out+1] = ("career order %s %d %d %s %d %d %s %s %d"):format(t, o.serial, o.skips, o.recipe or "-",
            o["until"], o.bonus, o.prev or "-", #o.progress > 0 and table.concat(o.progress, ",") or "-", o.free)
    end
    for _, d in ipairs(st.deliver) do out[#out+1] = ("career deliver %s %d %s %s"):format(d.track, d.serial, d.id, d.receipt) end
    for _, d in ipairs(st.done) do out[#out+1] = ("career done %s %d %s %s %d"):format(d.track, d.serial, d.recipe, d.receipt, d.bonus) end
    local keys = {}
    for k in pairs(st.tags) do keys[#keys+1] = k end
    table.sort(keys)
    for _, k in ipairs(keys) do if st.tags[k] > 0 then out[#out+1] = "career tag "..k.." "..st.tags[k] end end
    for _, r in ipairs(st.reserve) do out[#out+1] = "career reserve "..r.item.." "..r.cost end
    for _, b in ipairs(st.buys) do out[#out+1] = ("career buy %s %d %d"):format(b.item, b.cost, b.n) end
    return out
end

-- Replace the career lines in a club line array in place. Everything else stays where it is.
function C:write(club, st)
    local keep = {}
    for _, line in ipairs(club) do if not line:match("^career ") then keep[#keep+1] = line end end
    for i = #club, 1, -1 do club[i] = nil end
    for i, line in ipairs(keep) do club[i] = line end
    for _, line in ipairs(self:lines(st)) do club[#club+1] = line end
end

-- Feasibility ---------------------------------------------------------------------------------
function C:clubDone(st) return math.max(0, st.orders.legal.serial-1) end
function C:jobsDone(st) return math.max(0, st.orders.dealer.serial-1) end
function C:marketOpen(st) return self:clubDone(st) >= C.MARKET_UNLOCK end
-- Club orders still needed before the next black market job (0 when one is available).
function C:clubOwed(st) return math.max(0, C.MARKET_UNLOCK+self:jobsDone(st)-self:clubDone(st)) end
-- Highest order stage open on a track, from its completed orders.
function C:stage(st, track)
    local done, s = track == "legal" and self:clubDone(st) or self:jobsDone(st), 1
    for i, n in ipairs(C.STAGES[track]) do if done >= n then s = i end end
    return s
end
-- Orders still needed for the next stage of a track, or nil at the top.
function C:nextStage(st, track)
    local n = C.STAGES[track][self:stage(st, track)+1]
    if not n then return nil end
    return n-(track == "legal" and self:clubDone(st) or self:jobsDone(st))
end
-- Can this fish be kept legally now? (ignores tags) true | nil, why
function C:legalNow(st, key, level)
    local ok, why = self:canLegal(key, level)
    if not ok then return nil, why end
    if self.protected[key] and (st.tags[key] or 0) < 1 then return nil, "Needs a "..self.cat.fish[key].." tag" end
    return true
end
-- ctx: {rank=, level=, lures={["small saltwater"]=true, ...}}
function C:canLegal(key, level)
    if self.prohibited[key] then return nil, "No legal tag exists" end
    local tier = self:tier(key)
    if tier > (level or 1) then return nil, "Needs "..C.PERMITS[tier].name end
    return true
end
function C:canDealer(key, rank)
    local tier = self:tier(key)
    if tier <= C.RANKS[rank].dealerTier then return true end
    for _, r in ipairs(C.RANKS) do
        if r.dealerTier >= tier then return nil, "Dealer buys it at "..r.name.." rank" end
    end
    return nil, "Dealer will not buy it"
end
function C:catchable(key, lures)
    local g = self.cat.guide[key]
    return g and lures[lureClass(g.lure)] == true
end
function C:feasible(track, r, ctx, stage)
    for _, f in ipairs(r.fish) do
        if not self:catchable(f.key, ctx.lures) then return false end
        -- A club order only asks for fish the player may keep with the passes they hold.
        if track == "legal" and (not self:canLegal(f.key, ctx.level) or self.protected[f.key]) then return false end
        -- A job fish must be poachable at this rank, or legal to keep (the dealer takes those too).
        if track == "dealer" and not self:canDealer(f.key, ctx.rank) and not self:canLegal(f.key, ctx.level) then return false end
        if r.stage == 1 and not C.KNOWN[self.cat.fish[f.key]] then return false end
    end
    return r.stage <= stage
end
local function mix(a, b, c)
    local h = 2166136261
    for _, v in ipairs({a, b, c}) do
        for i = 1, #tostring(v) do h = ((h ~ tostring(v):byte(i))*16777619) & 0xFFFFFFFF end
    end
    return h
end
-- The current offer for a track: deterministic from serial, skips, rank and feasibility, so it is
-- never stored and a stale ticket simply no longer matches. Prefers the current stage.
function C:offer(st, track, ctx)
    local o = st.orders[track]
    if o.recipe then return nil, "active" end
    if track == "dealer" and not self:marketOpen(st) then return nil, "locked", C.MARKET_UNLOCK-self:clubDone(st) end
    if track == "dealer" and self:clubOwed(st) > 0 then return nil, "owed", self:clubOwed(st) end
    if o["until"] > st.clock then return nil, "cooldown", o["until"]-st.clock end
    local stage = self:stage(st, track)
    local all, near = {}, {}
    for _, r in ipairs(self.recipes[track]) do
        if self:feasible(track, r, ctx, stage) then
            all[#all+1] = r
            if r.stage >= stage-1 then near[#near+1] = r end
        end
    end
    local list = #near > 0 and near or all
    if #list == 0 then return nil, "none" end
    local i = mix(track, o.serial, o.skips) % #list + 1
    if list[i].id == o.prev and #list > 1 then i = i % #list + 1 end
    return list[i]
end
function C:total(r)
    local n = 0
    for _, f in ipairs(r.fish) do n = n+f.count end
    return n
end
function C:bonus(track, r, rank)
    local variety = 100+C.VARIETY*(#r.fish-1)
    if track == "legal" then return C.LEGAL_BONUS[rank]*self:total(r)*variety//100 end
    local bids = 0
    for _, f in ipairs(r.fish) do bids = bids+f.count*self:dealerPrice(f.key, true, rank) end
    return bids*C.DEALER_BONUS[rank]//100*variety//100
end
-- What an active order still needs: {{key=, left=}, ...} in recipe order.
function C:missing(st, track)
    local o = st.orders[track]
    local r = o.recipe and self.recipes[o.recipe]
    if not r then return {} end
    local out = {}
    for i, f in ipairs(r.fish) do
        local left = f.count-(o.progress[i] or 0)
        if left > 0 then out[#out+1] = {key=f.key, left=left} end
    end
    return out
end

-- Whether the next skip on a track is free (a refusal wait that ran out gives it back).
function C:freeSkip(st, track)
    local o = st.orders[track]
    return o.free == 1 or (o.free == 2 and o["until"] <= st.clock)
end
-- A refused offer or an abandoned order: wait C.REFUSE, keeping any longer cooldown.
function C:refuse(st, track)
    local o = st.orders[track]
    o["until"], o.free = math.max(o["until"], st.clock+C.REFUSE[track]), 2
end

-- Operations (run inside a ledger commit) -----------------------------------------------------
-- Returns st, debit, note | nil, reason. Never touches money except the returned debit.
function C:op(st, op, ctx, pending)
    local track = op.track
    if op.kind == "accept" or op.kind == "skip" then
        local r = self:offer(st, track, ctx)
        if not r or r.id ~= op.recipe then return nil, "Offer changed" end
        local o = st.orders[track]
        if op.kind == "skip" then
            o.skips, o.prev = o.skips+1, r.id
            if self:freeSkip(st, track) then
                o.free = 0
                return st, 0, "skip "..r.id
            end
            self:refuse(st, track)
            return st, 0, "refuse "..r.id
        end
        o.recipe, o.bonus, o.progress = r.id, self:bonus(track, r, ctx.rank), {}
        for i = 1, #r.fish do o.progress[i] = 0 end
        return st, 0, "accept "..r.id.." bonus "..o.bonus
    elseif op.kind == "abandon" then
        local o = st.orders[track]
        if not o.recipe or o.recipe ~= op.recipe then return nil, "No active order" end
        o.prev, o.recipe, o.bonus, o.progress, o.skips = o.recipe, nil, 0, {}, o.skips+1
        self:refuse(st, track)
        local kept = {}
        for _, d in ipairs(st.deliver) do if d.track ~= track then kept[#kept+1] = d end end
        st.deliver = kept
        return st, 0, "abandon "..o.prev
    elseif op.kind == "reserve" then
        local cost, why = self:cost(st, op.item, ctx)
        if not cost then return nil, why end
        for _, r in ipairs(st.reserve) do if r.item == op.item then return nil, "Already saving for it" end end
        -- Covered by the unpaid cash: buy it now, ahead of anything dearer still being saved for.
        local now = pending >= cost
        if not now and #st.reserve >= C.MAX_RESERVE then return nil, "Saving list full" end
        table.insert(st.reserve, now and 1 or #st.reserve+1, {item=op.item, cost=cost})
        local debit = self:fund(st, ctx, pending)
        return st, debit, (now and "bought " or "reserve ")..op.item.." "..cost
    elseif op.kind == "cancel" then
        for i, r in ipairs(st.reserve) do
            if r.item == op.item then table.remove(st.reserve, i) return st, 0, "cancel "..op.item end
        end
        return nil, "Not saving for it"
    end
    return nil, "unknown career action"
end
-- Price of a purchasable item now, or nil and why it cannot be bought.
function C:cost(st, item, ctx)
    local tier = int(item:match("^permit(%d)$"))
    if tier then
        if not C.PERMITS[tier] or tier < 2 then return nil, "Unknown permit" end
        if ctx.level >= tier then return nil, "Already held" end
        if tier == 3 and ctx.level < 2 then return nil, "Needs Coastal permit first" end
        return C.PERMITS[tier].cost
    end
    local key = item:match("^tag:(%x+)$")
    if key and self.protected[key] then return self:tagCost(key) end
    return nil, key and self.prohibited[key] and "No legal tag exists" or "Unknown item"
end
-- Pay reserved purchases in order while the unsettled proceeds cover them. Grants apply to st
-- and ctx.grant(level). Returns the total debit. Never goes below zero, never partial.
function C:fund(st, ctx, pending)
    local debit = 0
    while st.reserve[1] do
        local r = st.reserve[1]
        if pending-debit < r.cost then break end
        local tier = int(r.item:match("^permit(%d)$"))
        local key = r.item:match("^tag:(%x+)$")
        if tier and ctx.level < tier then ctx.level = tier
        elseif key then st.tags[key] = (st.tags[key] or 0)+1
        elseif tier then table.remove(st.reserve, 1) goto continue end
        debit = debit+r.cost
        local n = (st.buys[#st.buys] and st.buys[#st.buys].n or 0)+1
        st.buys[#st.buys+1] = {item=r.item, cost=r.cost, n=n}
        while #st.buys > C.KEEP_BUYS do table.remove(st.buys, 1) end
        table.remove(st.reserve, 1)
        ::continue::
    end
    return debit
end
function C:itemName(item)
    local tier = int(item:match("^permit(%d)$"))
    if tier then return C.PERMITS[tier] and C.PERMITS[tier].name or item end
    local key = item:match("^tag:(%x+)$")
    return key and ((self.cat.fish[key] or key).." tag") or item
end
function C:reserved(st)
    local n = 0
    for _, r in ipairs(st.reserve) do n = n+r.cost end
    return n
end

-- A legal keep of a protected species spends one tag. Returns st or nil, reason.
function C:keep(st, key, legal, ctx)
    if legal then
        local ok, why = self:canLegal(key, ctx.level)
        if not ok then return nil, why end
        if self.protected[key] then
            if (st.tags[key] or 0) < 1 then return nil, "Needs a "..self.cat.fish[key].." tag" end
            st.tags[key] = st.tags[key]-1
        end
        return st
    end
    -- Poaching: only endangered fish, or a fish the player cannot keep legally right now.
    if self:legalNow(st, key, ctx.level) then return nil, "Licensed: store it for the club" end
    if not self:marketOpen(st) then return nil, "Black market locked" end
    -- Rank still decides which tiers the dealer takes off-book.
    local ok, why = self:canDealer(key, ctx.rank)
    if not ok then return nil, why end
    return st
end

-- A committed sale. items: {{id=, key=, legal=}, ...} in receipt order. Delivers matching fish to
-- the active order of that buyer, once per item id, and pays one bonus per completed order id.
-- Returns st, bonus, notes.
function C:settle(st, items, receipt, ctx)
    local bonus, notes, delivered = 0, {}, 0
    local seen = {}
    for _, d in ipairs(st.deliver) do seen[d.id] = true end
    for _, it in ipairs(items) do
        local track = it.track or (it.legal and "legal" or "dealer")
        local o = st.orders[track]
        local r = o.recipe and self.recipes[o.recipe]
        if r and not seen[it.id] then
            for i, f in ipairs(r.fish) do
                if f.key == it.key and (o.progress[i] or 0) < f.count then
                    o.progress[i] = (o.progress[i] or 0)+1
                    seen[it.id] = true
                    delivered = delivered+1
                    st.deliver[#st.deliver+1] = {track=track, serial=o.serial, id=it.id, receipt=receipt}
                    break
                end
            end
        end
    end
    for _, track in ipairs(C.TRACKS) do
        local o = st.orders[track]
        local r = o.recipe and self.recipes[o.recipe]
        if r and #self:missing(st, track) == 0 then
            bonus = bonus+o.bonus
            st.done[#st.done+1] = {track=track, serial=o.serial, recipe=r.id, receipt=receipt, bonus=o.bonus}
            while #st.done > C.KEEP_DONE do table.remove(st.done, 1) end
            notes[#notes+1] = track.." "..r.id.." complete +"..o.bonus
            local kept = {}
            for _, d in ipairs(st.deliver) do if d.track ~= track then kept[#kept+1] = d end end
            st.deliver = kept
            o.prev, o.recipe, o.progress, o.bonus = r.id, nil, {}, 0
            o.serial, o.skips, o.free = o.serial+1, 0, 1
            o["until"] = st.clock+C.RANKS[ctx.rank].cool[track]
        end
    end
    return st, bonus, notes, delivered
end

-- Preview of a sale before confirmation: how many items count toward an order and the bonus due.
function C:preview(st, items)
    local copy = self:parse(self:lines(st))
    copy.clock = st.clock
    local _, bonus, _, delivered = self:settle(copy, items, "preview", {rank=1})
    return delivered, bonus
end

return C
