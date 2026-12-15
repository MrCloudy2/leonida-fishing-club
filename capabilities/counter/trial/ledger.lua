-- E02d SYNTHETIC trial ledger. In memory only: it is never written to a file, the Club, the game
-- wallet or real inventory. Owner and session are fixed test names, not a verified save identity.
-- The fish are example entries, not catches. Credit, XP and the pass are example values.
local L = {}
L.OWNER, L.SESSION = "SYNTHETIC-TRIAL", "e02d"
L.BLUEGILL, L.BASS, L.PICKEREL = "7EFE132328B8A025", "763AEC56FEF02612", "04739EA95782A9C9"

-- 260 XP, $400 credit, Shore pass for 3,000 game minutes from `minute`, six slots. Two identical
-- Bluegill, a Bass and one illicit Pickerel from an earlier session.
function L.state(shop, cat, minute)
    local s = shop.new(L.OWNER, L.SESSION)
    s.total, s.pending, s.level, s.guard = 26, 400, 1, 14
    s.expiry = (math.type(minute) == "integer" and minute or 0)+3000
    s.cooler = {
        {id="legacy:old:1", key=L.PICKEREL, oz=20, legal=false},
        {id="e02d:12", key=L.BLUEGILL, oz=12, legal=true},
        {id="e02d:13", key=L.BLUEGILL, oz=12, legal=true},
        {id="e02d:14", key=L.BASS, oz=40, legal=true},
    }
    assert(shop.validate(s, cat))
    return s
end

-- One in-memory ledger with compare-and-swap commits, as in the E02c harness.
function L.host(shop, state)
    local host = {state=state, commits=0}
    function host:apply(effect)
        if type(effect) ~= "table" or effect.kind ~= "commit" then return nil end
        if shop.encode(self.state) ~= effect.base then return nil end
        self.state, self.commits = effect.state, self.commits+1
        return self.state
    end
    return host
end

-- Short summary for receipts checks: credit, XP, pass, capacity and cooler ids.
function L.summary(shop, s)
    local ids = {}
    for _, e in ipairs(s.cooler) do ids[#ids+1] = e.id end
    return string.format("credit=%d xp=%d level=%d capacity=%d serial=%d cooler=%s receipts=%d",
        s.pending, s.total*shop.XP_PER_FISH, s.level, s.capacity, s.serial, table.concat(ids, ","), #s.receipts)
end

return L
