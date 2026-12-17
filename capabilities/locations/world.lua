-- N03 offline world: the real shop, the real E02b ledger over in-memory files, the real E02c
-- counter, the registry with SYNTHETIC example sites, the marker lifecycle on the fake
-- ViceHook and a host whose commit step mirrors Club/main.lua's counterCommit with the one
-- N03 change: desk:authorize(effect) gives the recorded stamp and registry:proximity(stamp, ...)
-- measures against it. Run from the repo root.
package.path = "capabilities/locations/?.lua;capabilities/counter/?.lua;"..package.path
local W = {}
W.L = assert(loadfile("capabilities/shop/ledger/ledger.lua"))(dofile("capabilities/shop/shop.lua"))
W.shop = W.L.shop
package.loaded.shop = W.shop          -- counter.lua must see the same shop instance
W.counter = require("counter")
W.R = require("registry")
W.M = require("markers")
W.D = require("desk")
W.F = require("fake_vh")
W.EX = require("examples")
W.CATALOGUE = require("sites")

local function slurp(p) local f = assert(io.open(p, "rb")); local t = f:read("a"); f:close(); return t end
W.cat = assert(W.shop.parse_catalogue(slurp("Club/species.txt"), slurp("Club/guide.txt")))
W.OWNER, W.SESSION = "fixture", "777"
W.BLUEGILL, W.CHUB = "7EFE132328B8A025", "F2ECFE4F3DADC788"

function W.storage()
    local files = {}
    return {files=files, writes=0,
        read=function(n) return files[n] end,
        replace=function(n, t) files[n] = t; return true end}
end

-- A fresh Club: $400 credit, 260 XP, two kept legal fish. Same seed as the E02h fixture.
function W.club()
    local store = W.storage()
    local id = {owner=W.OWNER, session=W.SESSION, verified=true}
    store.replace("club.txt", "v1 777 26 26 400 1 0 - 0\nFixture only\nidle\nserial 0\nmember 1 60 0 0 -\ncapacity 6\n")
    local v = assert(W.L.import(store, W.cat, id))
    for i, key in ipairs({W.BLUEGILL, W.CHUB}) do
        local catch = {session=W.SESSION, landing=i, key=key, oz=8+i, verified=true}
        local ctx = {owner=W.OWNER, session=W.SESSION, minute=1, area={session=W.SESSION, landing=i, permitted=true}}
        v = assert(W.L.keep(store, W.cat, v, catch, ctx, catch))
    end
    return store, v
end

-- Everything one Club Lua state would hold. opts.sites overrides the example catalogue.
function W.new(opts)
    opts = opts or {}
    local w = {tick=100000, minute=10, mission=false, eligible=true, pos=nil, session=W.SESSION, out={}}
    w.store, w.view = W.club()
    w.reg = W.R.new(opts.sites or W.EX.SITES, {allow_synthetic=true})
    w.game = W.F.world()
    w.mod = w.game.mod("FishingClub")
    w.markers = W.M.new(W.M.vh(w.mod.vh), {session=w.session})
    w.desk = W.D.new{registry=w.reg, counter=W.counter, shop=W.shop, catalogue=W.cat, tabs=opts.tabs}
    w.commits, w.refusals = 0, {}

    function w.say(s) w.out[#w.out+1] = s end
    function w.at(site, dx, dz)
        local s = assert(w.reg.sites[site], site)
        w.pos = {x=s.position.x+(dx or 1.5), y=s.position.y, z=s.position.z+(dz or 0), verified=true}
    end
    function w.measured() return w.pos and {x=w.pos.x, y=w.pos.y, z=w.pos.z, verified=w.pos.verified} end

    -- Club/main.lua counterCommit, reduced to the ledger path, with the N03 proximity.
    function w.commit(e)
        if e.kind ~= "commit" then return "refused", "not a commit" end
        local stamp, awhy = w.desk:authorize(e)
        if not stamp then return "refused", awhy end
        local prox, why = w.reg:proximity(stamp, w.measured(), W.shop.supplier.id, w.session, w.tick)
        if not prox then return "refused", why end
        if W.shop.encode(w.view.state) ~= e.base then return "refused", "stale base" end
        local ctx = {owner=w.view.owner, session=w.session, tick=w.tick, minute=w.minute, channel="shop",
            proximity=prox}
        local v, cwhy = W.L.confirm(w.store, W.cat, w.view, e.quote, ctx)
        if not v then return "refused", cwhy end
        w.view = v
        w.commits = w.commits+1
        return v.state
    end

    -- One frame: registry, markers, counter, commits. hold=true keeps commits unanswered.
    function w.frame(inputs, intents, hold, ms)
        w.tick = w.tick+(ms or 200)
        local act = w.reg:update({position=w.measured(), tick=w.tick, session=w.session})
        w.markers:sync(W.M.wanted(w.reg), w.tick)
        local env = {tick=w.tick, minute=w.minute, owner=W.OWNER, session=w.session, state=w.view.state,
            position=w.measured(), mission=w.mission, eligible=w.eligible}
        local view, effects, talk = w.desk:frame(env, inputs, intents)
        for _, e in ipairs(effects) do
            if hold then w.held = e
            else
                local stored, why = w.commit(e)
                if stored == "refused" then w.refusals[#w.refusals+1] = why; w.desk:acknowledge(e.token, nil)
                else w.desk:acknowledge(e.token, stored) end
            end
        end
        if #effects > 0 and not hold then
            env.state = w.view.state
            view = w.desk.desk and w.desk.desk:render(env, nil) or view
            if view and w.desk.bound then view.title = w.desk.bound.name end
        end
        w.view_ = view
        return view, act, talk
    end
    -- Answers a held commit now, as a late host would.
    function w.release()
        local e = w.held
        w.held = nil
        local stored, why = w.commit(e)
        if stored == "refused" then w.refusals[#w.refusals+1] = why; w.desk:acknowledge(e.token, nil); return nil, why end
        w.desk:acknowledge(e.token, stored)
        return stored
    end
    function w.intent(kind, site, gen)
        local a = w.reg:current()
        return {{kind=kind, shop=site or (a and a.id), generation=gen or (a and a.generation)}}
    end
    return w
end

W.A = {{key="accept", down=true}, {key="accept", down=false}}
W.B = {{key="back", down=true}, {key="back", down=false}}
W.DOWN = {{key="down", down=true}, {key="down", down=false}}
W.UP = {{key="up", down=true}, {key="up", down=false}}
W.NEXT = {{key="next", down=true}, {key="next", down=false}}
W.PREV = {{key="prev", down=true}, {key="prev", down=false}}

-- Moves focus to the first row whose label contains text. Returns the row or nil.
function W.focus(w, text)
    for _ = 1, 20 do
        local v = w.view_
        if not v or v.screen ~= "list" then return nil end
        for _, r in ipairs(v.rows) do
            if r.id == v.focus and r.label:find(text, 1, true) then return r end
        end
        w.frame(W.DOWN)
    end
end

return W
