-- E02c shared test and demo harness. A synthetic host around the counter controller:
-- it owns the one E02a ledger, applies a commit only against the state it was quoted from,
-- and acknowledges with what it stored. Synthetic position, clock and ledger only.
package.path = "capabilities/shop/?.lua;capabilities/counter/?.lua;"..package.path
local H = {}
H.shop = require("shop")
H.counter = require("counter")

local function read(path)
    local f = assert(io.open(path)); local t = f:read("a"); f:close(); return t
end
H.cat = assert(H.shop.parse_catalogue(read("Club/species.txt"), read("Club/guide.txt")))

-- A made-up counter position. It is not a place in the game.
H.COUNTER = {x=100.0, y=-50.0, z=2.0}
H.OWNER, H.SESSION, H.MINUTE = "slot-test", "111", 3000000
H.BLUEGILL, H.BASS, H.PICKEREL = "7EFE132328B8A025", "763AEC56FEF02612", "04739EA95782A9C9"

-- 260 XP, $180 credit, Shore until 3,000 game minutes from now, six slots. Two identical
-- Bluegill, a Bass and one illicit older Pickerel.
function H.state()
    local s = H.shop.new(H.OWNER, H.SESSION)
    s.total, s.pending, s.level, s.expiry, s.guard = 26, 180, 1, H.MINUTE+3000, 14
    s.cooler = {
        {id="legacy:111:1", key=H.PICKEREL, oz=20, legal=false},
        {id="111:12", key=H.BLUEGILL, oz=12, legal=true},
        {id="111:13", key=H.BLUEGILL, oz=12, legal=true},
        {id="111:14", key=H.BASS, oz=40, legal=true},
    }
    assert(H.shop.validate(s, H.cat))
    return s
end

-- The host: one ledger, compare-and-swap commits, optional failure injection. A commit
-- applies only to the exact ledger it was proposed from, receipts and closed sessions included.
function H.host(state)
    local host = {state=state, commits=0, saves={}}
    function host:apply(effect, fail)
        if effect.kind ~= "commit" then return nil end
        if fail or H.shop.encode(self.state) ~= effect.base then return nil end
        self.state, self.commits = effect.state, self.commits+1
        self.saves[#self.saves+1] = H.shop.encode(effect.state)
        return self.state
    end
    -- A purchase through the phone app on the same ledger, as main.lua would make it.
    function host:app(request, tick)
        local ctx = {owner=H.OWNER, session=H.SESSION, tick=tick, minute=H.MINUTE, channel="app"}
        local q = assert(H.shop.quote(self.state, H.cat, ctx, request))
        self.state = assert(H.shop.confirm(self.state, H.cat, q, ctx))
    end
    return host
end

-- Marks a field as absent in H.env overrides (a Lua table cannot hold nil).
H.NIL = setmetatable({}, {__name="nil"})

-- One frame of injected game state, standing `metres` east of the counter.
function H.env(host, tick, extra)
    local e = {tick=tick, minute=H.MINUTE, owner=H.OWNER, session=H.SESSION, state=host.state,
        position={x=H.COUNTER.x+1.5, y=H.COUNTER.y, z=H.COUNTER.z, verified=true},
        mission=false, eligible=true}
    for k, v in pairs(extra or {}) do
        if v == H.NIL then e[k] = nil else e[k] = v end
    end
    if e.metres then e.position = {x=H.COUNTER.x+e.metres, y=H.COUNTER.y, z=H.COUNTER.z, verified=true} end
    return e
end

H.A = {{key="accept", down=true}, {key="accept", down=false}}
H.B = {{key="back", down=true}, {key="back", down=false}}
H.UP = {{key="up", down=true}, {key="up", down=false}}
H.DOWN = {{key="down", down=true}, {key="down", down=false}}
H.USE = {{key="use", down=true}, {key="use", down=false}}

return H
