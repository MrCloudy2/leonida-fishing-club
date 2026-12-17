-- N03 tests. lua5.4 capabilities/locations/test.lua from the repository root.
local W = dofile("capabilities/locations/world.lua")
local R, M, F, EX = W.R, W.M, W.F, W.EX

local passed = 0
local function case(name, fn) fn(); passed = passed+1; io.write("ok  ", name, "\n") end
local function eq(a, b, msg) if a ~= b then error((msg or "")..": expected "..tostring(b)..", got "..tostring(a), 2) end end
local function copy(t) if type(t) ~= "table" then return t end local n = {} for k, v in pairs(t) do n[k] = copy(v) end return n end

-- Registry over examples, with a position feeder.
local function reg(sites, opts)
    local r = R.new(sites or EX.SITES, opts or {allow_synthetic=true})
    local t = 1000
    local function feed(x, y, z, ms, session)
        t = t+(ms or 100)
        return r:update({position={x=x, y=y, z=z, verified=true}, tick=t, session=session or "s"})
    end
    local function at(id, dx, dz, ms)
        local p = r.sites[id].position
        return feed(p.x+(dx or 0), p.y, p.z+(dz or 0), ms)
    end
    return r, feed, at
end

-- Catalogue --------------------------------------------------------------------------------
case("shipped catalogue: stable ids, all disabled and unmeasured, nothing activates", function()
    local r = R.new(W.CATALOGUE, {allow_synthetic=true})
    eq(#r.errors, 0, "errors")
    eq(r.order[1] ~= nil, true)
    local others = 0
    for _, id in ipairs(r.order) do
        local s = r.sites[id]
        eq(s.enabled, false, id.." enabled"); eq(s.position, nil, id.." position")
        eq(type(s.source), "string", id.." source")
        if id ~= "key_lento" then others = others+1 end
        eq(id == "key_lento" or s.services.talk == nil, true, "only Key Lento talks")
    end
    eq(others >= 2, true, "two more sites")
    eq(#r:eligible(), 0, "eligible")
    eq(r.sites.key_lento.services.talk, true)
end)

case("synthetic example coordinates never activate without allow_synthetic", function()
    local r, _, at = reg(EX.SITES, {})
    at("key_lento"); at("key_lento"); at("key_lento")
    eq(r:current(), nil)
    eq(r:blocked("key_lento"), "synthetic example")
    eq(r:blocked("vice_beach"), "disabled")
end)

case("site validation refuses bad ids, ranges, services and contradictions", function()
    for _, def in ipairs({
        {id="Key", name="x"}, {id="a b", name="x"}, {id=("a"):rep(33), name="x"}, {id="ok", name=""},
        {id="ok", name="x", radius=0.5}, {id="ok", name="x", radius=13}, {id="ok", name="x", vertical=0.1},
        {id="ok", name="x", services={tackle=true}}, {id="ok", name="x", position={x=0/0, y=0, z=0}},
        {id="ok", name="x", synthetic=true, measured=true}}) do
        eq(R.site(def), nil, tostring(def.id))
    end
    local s = assert(R.site({id="ok", name="x", services={sell=true}}))
    eq(s.services.shop, true, "sell implies shop"); eq(s.radius, 4.0); eq(s.enabled, false)
    local r = R.new({{id="a", name="A"}, {id="a", name="B"}})
    eq(#r.errors, 1)
end)

case("private overrides: header, syntax, known ids only, invalidates the active site", function()
    local list, errs = R.parse_overrides("locations v1\r\n# measured 2026-12-17\nsite key_lento 1.5 -2 3 enable radius=3\n"
        .."site lake_leonida 1 2\nsite port_gellhorn 1 2 3 maybe\nsite vice_beach 1 2 3 disable vertical=4\n")
    eq(#list, 2); eq(#errs, 2)
    eq(list[1].enabled, true); eq(list[1].radius, 3); eq(list[1].position.y, -2.0)
    local _, e2 = R.parse_overrides("site key_lento 1 2 3\n"); eq(e2[1], "line 1: expected header")
    local r = R.new(W.CATALOGUE)
    eq(r:apply({{id="nowhere", position={x=1, y=2, z=3}}}), 0); eq(#r.errors, 1)
    eq(r:apply(list), 2)
    eq(r:blocked("key_lento"), nil); eq(r.sites.key_lento.measured, true); eq(r.sites.key_lento.radius, 3.0)
    eq(r:blocked("vice_beach"), "disabled")
    local bad = R.parse_overrides("locations v1\nsite key_lento 1 2 3 enable radius=99\n")
    eq(r:apply(bad), 0, "radius out of range stays unapplied")
    -- an override on the active site invalidates it
    local feed = function(t) return r:update({position={x=1.5, y=-2, z=3, verified=true}, tick=t, session="s"}) end
    feed(10); feed(20); eq(r:current().id, "key_lento")
    local g = r.generation
    r:apply({{id="key_lento", position={x=1.5, y=-2, z=3}}})
    eq(r:current(), nil); eq(r.generation > g, true)
end)

case("existing E02h host coordinate enables Key Lento only", function()
    local r = R.new(W.CATALOGUE)
    eq(r:adopt_host("key_lento", {x=10, y=20, z=1}), true)
    eq(r:adopt_host("key_lento", {x=0/0, y=0, z=0}), false)
    eq(table.concat(r:eligible(), ","), "key_lento")
    eq(table.concat(r:eligible("talk"), ","), "key_lento")
end)

-- Selection --------------------------------------------------------------------------------
case("first sample only baselines; entry needs horizontal and vertical fit", function()
    local r, _, at = reg()
    at("key_lento", 1); eq(r:current(), nil, "baseline")
    at("key_lento", 1); eq(r:current().id, "key_lento")
    local r2, _, at2 = reg()
    at2("key_lento", 0, 3.0); at2("key_lento", 0, 3.0); eq(r2:current(), nil, "deck above")
    at2("key_lento", 0, -2.4); eq(r2:current().id, "key_lento", "within vertical")
end)

case("hysteresis: horizontal and vertical exit margins, no flicker at the edge", function()
    local r, _, at = reg()
    at("key_lento", 3.9); at("key_lento", 3.9); eq(r:current().id, "key_lento")
    local g = r.generation
    for i = 1, 40 do at("key_lento", 3.6+((i % 2 == 0) and 1.8 or 0)) end   -- 3.6 <-> 5.4
    eq(r:current().id, "key_lento"); eq(r.generation, g, "no generation churn")
    at("key_lento", 5.6); eq(r:current(), nil, "past radius+exit")
    at("key_lento", 4.2); eq(r:current(), nil, "re-entry needs the radius")
    at("key_lento", 3.9); eq(r:current().id, "key_lento")
    at("key_lento", 0, 2.9); eq(r:current().id, "key_lento", "vertical margin")
    at("key_lento", 0, 3.1); eq(r:current(), nil, "vertical exit")
end)

case("overlap is deterministic: nearest wins, ties go to the smaller id, active is sticky", function()
    local sites = {
        {id="zeta", name="Z", enabled=true, synthetic=true, position={x=4, y=0, z=0}},
        {id="alpha", name="A", enabled=true, synthetic=true, position={x=-4, y=0, z=0}},
    }
    for _, order in ipairs({sites, {sites[2], sites[1]}}) do
        local r, feed = reg(order)
        feed(0, 0, 0); feed(0, 0, 0); eq(r:current().id, "alpha", "tie")
        feed(1, 0, 0); eq(r:current().id, "alpha", "sticky though zeta is nearer")
        feed(1.4, 0, 0); eq(r:current().id, "alpha", "alpha until 5.5 m from it")
        feed(1.6, 0, 0); eq(r:current().id, "zeta", "5.6 m from alpha")
        feed(-1.4, 0, 0); eq(r:current().id, "zeta", "zeta is sticky too")
    end
    local r, feed = reg(sites)
    feed(0.5, 0, 0); feed(0.5, 0, 0); eq(r:current().id, "zeta", "nearest")
end)

case("travel, gaps, session change, clock and unknown positions invalidate", function()
    local r, feed, at = reg()
    local function enter() at("key_lento"); at("key_lento"); eq(r:current().id, "key_lento") end
    enter()
    local g = r.generation
    local p = r.sites.key_lento.position
    feed(p.x+60, p.y, p.z, 200); eq(r:current(), nil, "jump"); eq(r.generation, g+1)
    at("key_lento", 0, 0, 100); at("key_lento", 0, 0, 100); eq(r:current().id, "key_lento", "back after baseline")
    g = r.generation
    feed(p.x+30, p.y, p.z, 100); eq(r:current(), nil, "300 m/s"); eq(r.generation, g+1)
    enter(); g = r.generation
    at("key_lento", 0, 0, 1500); eq(r:current(), nil, "gap")
    enter()
    r:update({position={x=p.x, y=p.y, z=p.z, verified=true}, tick=r.last.tick+100, session="other"})
    eq(r:current(), nil, "session")
    enter()
    r:update({position={x=p.x, y=p.y, z=p.z, verified=true}, tick=r.last.tick-1, session="s"})
    eq(r:current(), nil, "clock backwards")
    enter()
    r:update({position={x=p.x, y=p.y, z=p.z}, tick=r.last.tick+100, session="s"})
    eq(r:current(), nil, "unverified")
    g = r.generation
    r:update({position={x=p.x, y=p.y, z=p.z}, tick=r.last and r.last.tick or 5000, session="s"})
    eq(r.generation, g, "repeated unknown does not churn")
    enter(); r:update({position={x=p.x, y=p.y, z=p.z, verified=true}, tick=1.5, session="s"})
    eq(r:current(), nil, "non-integer tick")
end)

case("at most one active site on a long walk, always eligible and within exit bounds", function()
    local r, feed = reg()
    local seed = 12345
    local function rnd() seed = (seed*1103515245+12345) % 2^31; return seed/2^31 end
    local x, y, z = 895.0, 1200.0, 31.0
    local switches, last = 0, nil
    for _ = 1, 5000 do
        x = math.max(880, math.min(925, x+(rnd()-0.5)*1.6))
        y = 1200.0+(rnd()-0.5)*6
        z = 31.0+(rnd()-0.5)*4
        local a = feed(x, y, z, 50)
        if a then
            eq(r:blocked(a.id), nil)
            local s = r.sites[a.id]
            local dx, dy = x-s.position.x, y-s.position.y
            eq(math.sqrt(dx*dx+dy*dy) <= s.radius+R.EXIT, true, "within exit")
            eq(math.abs(z-s.position.z) <= s.vertical+R.EXIT_VERTICAL, true, "within vertical exit")
        end
        local id = a and a.id
        if id ~= last then switches = switches+1; last = id end
    end
    eq(switches > 2 and switches < 400, true, "switches "..switches)
    eq(r.sites.vice_beach.enabled, false)
end)

case("stamps and proximity bind a quote to its site and generation", function()
    local r, _, at = reg()
    at("key_lento"); at("key_lento", 1)
    local st = assert(r:stamp("shop"))
    eq(r:check(st), true)
    local p = r.sites.key_lento.position
    local prox = assert(r:proximity(st, {x=p.x+1, y=p.y, z=p.z, verified=true}, "supplier-1", "777", 5))
    eq(prox.supplier, "supplier-1"); eq(prox.site, "key_lento"); eq(math.abs(prox.metres-1) < 1e-9, true)
    eq(select(2, r:proximity(st, {x=p.x+1, y=p.y, z=p.z}, "supplier-1", "777", 5)), "position unknown")
    eq(select(2, r:proximity(st, {x=p.x+1, y=p.y, z=p.z+2.7, verified=true}, "s", "777", 5)), "too far from Key Lento landing")
    eq(select(2, r:check({site="lake_leonida", generation=r.generation})), "quote from another site")
    eq(select(2, r:check({site="key_lento", generation=r.generation-1})), "site generation changed")
    eq(select(2, r:check(nil)), "unstamped")
    r:enable("key_lento", false)
    eq(select(2, r:check(st)), "no active site")
    local r2, _, at2 = reg(); at2("lake_leonida"); at2("lake_leonida")
    eq(select(2, r2:stamp("talk")), "not offered at Lake Leonida jetty")
end)

case("N02 intents: browse and talk need the live site, a stale cancel is a harmless close", function()
    local r, _, at = reg()
    at("lake_leonida"); at("lake_leonida")
    local g = r.generation
    eq(r:intent({kind="browse", shop="lake_leonida", generation=g}).kind, "browse")
    eq(select(2, r:intent({kind="talk", shop="lake_leonida", generation=g})), "not offered here")
    eq(select(2, r:intent({kind="browse", shop="key_lento", generation=g})), "quote from another site")
    eq(select(2, r:intent({kind="browse", shop="lake_leonida", generation=g-1})), "site generation changed")
    eq(select(2, r:intent({kind="browse", shop="lake_leonida", generation="2"})), "unstamped")
    eq(select(2, r:intent({kind="buy", shop="lake_leonida", generation=g})), "unknown intent")
    eq(r:intent({kind="cancel", shop="key_lento", generation=1}).stale, true)
    eq(r:intent({kind="cancel", shop="lake_leonida", generation=g}).stale, nil)
end)

-- Markers ----------------------------------------------------------------------------------
local function markers(opts)
    local game = F.world()
    local mod = game.mod("FishingClub")
    local m = M.new(M.vh(mod.vh), opts or {session=7})
    local r = R.new(EX.SITES, {allow_synthetic=true})
    return m, game, mod, r
end

case("vh adapter: explicit objective style, never the waypoint, nothing without remove", function()
    eq(pcall(M.new, {add=function() end, remove=function() end}, {style="waypoint"}), false)
    eq(M.vh({marker_add=function() end}), nil, "no remove, no adapter")
    local m0 = M.new(nil)
    eq(m0:sync({{id="a", position={x=1, y=2, z=3}}}, 1).unsupported, true)
    local m, game, _, r = markers()
    local st = m:sync(M.wanted(r), 0)
    eq(table.concat(st.shown, ","), "key_lento,lake_leonida,port_gellhorn")
    eq(game.waypoint_adds, 0)
    for _, b in pairs(game.blips) do eq(b.style, F.STYLES.objective) end
    eq(game.route.waypoint, true); eq(game.route.x, 1)
    eq(m.owned.vice_beach, nil, "disabled site never gets a marker")
    m:sync(M.wanted(r), 100); eq(m.calls.add, 3, "idempotent")
end)

case("disabling a site removes only our marker; foreign markers survive everything", function()
    local m, game, _, r = markers()
    local foreign = game.foreign({x=5, y=5, z=5})
    m:sync(M.wanted(r), 0)
    r:enable("lake_leonida", false)
    m:sync(M.wanted(r), 10)
    eq(m.owned.lake_leonida, nil); eq(game.count("FishingClub"), 2)
    eq(m:clear(20), true)
    eq(game.count("FishingClub"), 0); eq(game.blips[foreign] ~= nil, true)
end)

case("failed removal stays pending (the host forgot it) and is retried with backoff", function()
    local m, game, mod, r = markers()
    m:sync(M.wanted(r), 0)
    local id = m.owned.port_gellhorn.id
    game.keep[id] = 2
    r:enable("port_gellhorn", false)
    m:sync(M.wanted(r), 0)
    eq(m:status().pending, 1)
    for _, x in ipairs(mod.mine) do eq(x ~= id, true, "luahost dropped it from the mod list") end
    m:sync(M.wanted(r), 500); eq(m.calls.remove, 1, "backoff")
    m:sync(M.wanted(r), 1000); eq(m.calls.remove, 2)
    eq(m:status().pending, 1)
    m:sync(M.wanted(r), 4000); eq(game.blips[id], nil, "removed on retry"); eq(m:status().pending, 0)
end)

case("a marker the game keeps is stranded after bounded retries, then left to the plugin reload", function()
    local m, game, _, r = markers()
    m:sync(M.wanted(r), 0)
    local id = m.owned.key_lento.id
    game.keep[id] = 99
    m:clear(0)
    for t = 1000, 20000, 1000 do m:sync({}, t) end
    eq(m:status().stranded, 1); eq(m:status().pending, 0)
    local calls = m.calls.remove
    for t = 21000, 30000, 1000 do m:sync({}, t) end
    eq(m.calls.remove, calls, "never touched again")
    game.keep[id] = 0
    game.plugin_reload(); eq(game.blips[id], nil)
end)

case("save load: ids forgotten without calls, settle, recreate; reissued ids stay foreign", function()
    local m, game, mod, r = markers()
    m:sync(M.wanted(r), 0)
    local old = m.owned.key_lento.id
    game.load_save()
    local foreign = game.foreign({x=1, y=1, z=1})
    eq(foreign, old, "the game reissued our old number to someone else")
    local removes = m.calls.remove
    m:reset("load", 100)
    m:sync(M.wanted(r), 1000); eq(m.calls.add, 3, "settling")
    eq(m.calls.remove, removes, "no removal of possibly reissued ids")
    m:sync(M.wanted(r), 2200)
    eq(#m:status().shown, 3)
    m:clear(3000)
    eq(game.blips[foreign] ~= nil, true, "foreign marker with our old number survived")
    -- Upstream hazard, not fixable from Lua: the host still lists our pre-load number, and
    -- Reload Lua mods (dropGameThings) removes whatever now carries it. Pinned so a fix shows.
    mod.reload()
    eq(game.blips[foreign], nil, "known upstream hazard: mod reload after a load removed the reissued number")
end)

case("a pending id reissued to us is never removed as the old marker", function()
    local m, game, _, r = markers()
    m:sync({{id="key_lento", position={x=1, y=1, z=1}}}, 0)
    local id = m.owned.key_lento.id
    game.keep[id] = 1
    m:sync({}, 0)
    eq(m:status().pending, 1)
    -- someone else removed it and the number came back to us for another site
    game.remove(id)
    m:sync({{id="lake_leonida", position={x=2, y=2, z=2}}}, 0)
    eq(m.owned.lake_leonida.id, id)
    eq(m:status().pending, 0, "pending entry dropped")
    m:sync({{id="lake_leonida", position={x=2, y=2, z=2}}}, 5000)
    eq(game.blips[id] ~= nil, true)
end)

case("creation failures back off and give up; the shop still opens without a dot", function()
    local w = W.new()
    w.game.fail_add = 100
    w.at("key_lento")
    for _ = 1, 60 do w.frame() end
    eq(#w.markers:status().shown, 0)
    eq(w.markers.calls.add, 3*M.ADD_RETRIES, "bounded attempts")
    local v = w.frame(nil, w.intent("browse"))
    eq(v.screen, "list")
end)

case("adapter faults are contained; moved sites are recreated; capacity is capped", function()
    local raising = {add=function() error("boom") end, remove=function() error("boom") end}
    local m = M.new(raising)
    m:sync({{id="a", position={x=1, y=1, z=1}}}, 0)
    eq(#m:status().shown, 0)
    local m2, game = markers()
    m2:sync({{id="a", position={x=1, y=1, z=1}}}, 0)
    local id = m2.owned.a.id
    m2:sync({{id="a", position={x=2, y=1, z=1}}}, 10)
    eq(game.blips[id] == nil or game.blips[id].x == 2, true)
    eq(m2.owned.a.at.x, 2)
    local m3 = M.new(M.vh(F.world().mod("x").vh), {max=2})
    local many = {}
    for i = 1, 5 do many[i] = {id="s"..i, position={x=i, y=0, z=0}} end
    eq(#m3:sync(many, 0).shown, 2)
end)

case("Lua reload: carried failed removals are reported, never removed by number", function()
    local m, game, mod, r = markers()
    m:sync(M.wanted(r), 0)
    local id = m.owned.key_lento.id
    game.keep[id] = 1
    r:enable("key_lento", false)
    m:sync(M.wanted(r), 0)
    local kept = copy(m:carry())          -- what vh.keep would hold
    eq(#kept.pending, 1)
    mod.reload()                         -- host removes the listed ones only
    eq(game.blips[id] ~= nil, true, "the failed one survived the reload")
    local fresh = M.new(M.vh(mod.vh), {session=8})
    eq(fresh:adopt(kept), 0, "other session")
    local again = M.new(M.vh(mod.vh), {session=7})
    eq(again:adopt(kept), 1)
    again:sync({}, 5000)
    eq(again.calls.remove, 0, "no call by number")
    eq(game.blips[id] ~= nil, true); eq(again:status().stranded, 1)
end)

case("review 3: a carried number reissued to another owner after reload and load survives", function()
    local game = F.world()
    local mod = game.mod("FishingClub")
    local m = M.new(M.vh(mod.vh), {session=7})
    m:sync({{id="key_lento", position={x=1, y=1, z=1}}}, 0)
    eq(m.owned.key_lento.id, 1)
    game.keep[1] = 1
    m:clear(2)
    local saved = copy(m:carry())
    mod.reload()
    game.load_save()
    local foreign = game.foreign({x=9, y=9, z=9})
    eq(foreign, 1, "number reissued")
    local m2 = M.new(M.vh(mod.vh), {session=7})
    m2:adopt(saved, 3)
    m2:sync({}, 3)
    m2:sync({}, 10000)
    eq(game.blips[foreign] ~= nil, true, "foreign marker survives")
    eq(m2.calls.remove, 0)
end)

-- Counter, ledger and Dot -------------------------------------------------------------------
local function arrive(w, site, dx) w.at(site, dx); w.frame(); w.frame(); eq(w.reg:current().id, site) end
local function openSell(w, label)
    w.frame(nil, w.intent("browse"))
    assert(W.focus(w, label), label); w.frame(W.A)
    assert(W.focus(w, "Sell 1")); return w.frame(W.A)
end

case("site A offer vanishes on travel; nothing is written", function()
    local w = W.new()
    arrive(w, "key_lento")
    local v = openSell(w, "Bluegill"); eq(v.screen, "confirm")
    local rev = w.view.revision
    w.at("lake_leonida"); w.frame()
    eq(w.desk.desk, nil); eq(w.desk.notice, "Left Key Lento landing. Nothing was sold or bought")
    w.frame(); w.frame(W.A); w.frame(W.A)
    eq(w.view.revision, rev); eq(w.commits, 0)
end)

case("a commit confirmed at A is refused when the host answers at B", function()
    local w = W.new()
    arrive(w, "lake_leonida", -1)
    openSell(w, "Bluegill"); w.frame(W.A, nil, true, 400)
    eq(w.held.stamp.site, "lake_leonida")
    w.at("port_gellhorn", 1); w.frame(); w.frame(); w.frame()
    eq(w.reg:current().id, "port_gellhorn")
    eq(w.desk.desk, nil, "no second counter while a commit is unanswered")
    local ok, why = w.release()
    eq(ok, nil); eq(why, "quote from another site")
    w.frame(); w.frame()
    eq(w.desk.notice, W.counter.FAILED)
    eq(w.desk:site(), "port_gellhorn", "port counter only after settling")
    eq(#w.view.state.cooler, 2); eq(w.commits, 0)
end)

case("same site, new generation: leaving and returning voids the commit", function()
    local w = W.new()
    arrive(w, "key_lento")
    openSell(w, "Bluegill"); w.frame(W.A, nil, true, 400)
    local p = w.pos
    w.pos = {x=p.x+100, y=p.y, z=p.z, verified=true}; w.frame()
    w.pos = p; w.frame(); w.frame()
    eq(w.reg:current().id, "key_lento")
    local ok, why = w.release()
    eq(ok, nil); eq(why, "site generation changed")
end)

case("a forged stamp or a far position is refused before the ledger", function()
    local w = W.new()
    arrive(w, "lake_leonida", -1)
    openSell(w, "Bluegill"); w.frame(W.A, nil, true, 400)
    local e = w.held
    e.stamp = {site="lake_leonida", generation=w.reg.generation, service="shop"}
    local save = w.pos
    w.pos = {x=save.x-2, y=save.y+3.5, z=save.z, verified=true}   -- inside exit band, outside radius
    w.frame()
    eq(w.reg:current().id, "lake_leonida")
    e.stamp.generation = w.reg.generation
    local ok, why = w.commit(e)
    eq(ok, "refused"); eq(why, "too far from Lake Leonida jetty")
    w.pos = save
    e.stamp.site = "port_gellhorn"
    eq(select(2, w.commit(e)), "already authorized", "one authorization per commit")
end)

case("one shared ledger across sites; exactly once; reload re-reads the same receipts", function()
    local w = W.new()
    arrive(w, "key_lento")
    openSell(w, "Bluegill"); w.frame(W.A, nil, false, 400)
    w.frame(W.A); w.frame(W.B)
    arrive(w, "lake_leonida", -1)
    openSell(w, "Lake Chubsucker"); w.frame(W.A, nil, true, 400)
    local e = w.held
    eq(w.release() ~= nil, true)
    eq(select(2, w.commit(e)), "already authorized", "replay refused")
    eq(w.commits, 2); eq(#w.view.state.receipts, 2); eq(w.view.state.pending, 420)
    local text = w.store.files["club.txt"]
    eq(select(2, text:gsub("\nshop ", "")) > 0, true)
    local v = assert(W.L.load(w.store, W.cat, {owner=W.OWNER, session=W.SESSION, verified=true}))
    eq(W.shop.encode(v.state), W.shop.encode(w.view.state))
    -- a fresh Lua state: new registry generation, same ledger
    local w2 = W.new(); w2.store, w2.view = w.store, v
    arrive(w2, "port_gellhorn", 1)
    eq(#w2.view.state.receipts, 2)
end)

case("Dot stays at Key Lento: talk only there, only with the counter closed", function()
    local w = W.new()
    arrive(w, "key_lento")
    local _, _, talk = w.frame(nil, w.intent("talk")); eq(talk, true)
    w.frame(nil, w.intent("browse"))
    _, _, talk = w.frame(nil, w.intent("talk")); eq(talk, false, "counter open")
    w.frame(nil, w.intent("cancel")); eq(w.desk.desk.screen, "closed")
    arrive(w, "lake_leonida", -1)
    _, _, talk = w.frame(nil, w.intent("talk")); eq(talk, false)
    _, _, talk = w.frame(nil, w.intent("talk", "key_lento")); eq(talk, false, "stale Key Lento talk")
end)

case("disabled site: no counter, no marker, no intents", function()
    local w = W.new()
    w.at("vice_beach"); w.frame(); w.frame(); w.frame()
    eq(w.reg:current(), nil); eq(w.desk.desk, nil); eq(w.markers.owned.vice_beach, nil)
    local _, why = w.reg:intent({kind="browse", shop="vice_beach", generation=w.reg.generation})
    eq(why, "no active site")
end)

case("ViceHook glue: text-only load, events invalidate, markers survive a Lua reload", function()
    local f = assert(io.open("capabilities/locations/vh.lua")); local src = f:read("a"); f:close()
    local game = F.world()
    local kept, handlers, t = {}, nil, 0
    local function state()
        local mod = game.mod("FishingClub")
        handlers = {}
        local vh = mod.vh
        vh.on = function(name, fn) handlers[name] = fn end
        vh.ticks = function() return t end
        vh.session = function() return 7 end
        vh.keep = function(k, v) kept[k] = copy(v) end
        vh.kept = function(k) return copy(kept[k]) end
        local regx = R.new(EX.SITES, {allow_synthetic=true})
        local mk = M.new(M.vh(vh), {session=vh.session()})
        local g = assert(load(src, "=vh.lua", "t"))()(vh, regx, mk)
        return g, regx, mk, mod
    end
    local g, regx, mk, mod = state()
    local p = regx.sites.key_lento.position
    local here = {x=p.x, y=p.y, z=p.z, verified=true}
    t = 100; g.frame(here); t = 200
    eq(g.frame(here).id, "key_lento")
    eq(#mk:status().shown, 3)
    local gen = regx.generation
    handlers.mission_started("mission_started", {})
    eq(regx:current(), nil); eq(regx.generation, gen+1)
    -- a failed removal is carried through Reload Lua mods
    local id = mk.owned.port_gellhorn.id
    game.keep[id] = 1
    regx:enable("port_gellhorn", false)
    t = 300; g.frame(here)
    eq(#kept.n03_markers.pending, 1)
    mod.reload()
    eq(game.blips[id] ~= nil, true)
    local g2, reg2, mk2 = state()
    reg2:enable("port_gellhorn", false)
    t = 400; g2.frame(here)
    eq(game.blips[id] ~= nil, true, "carried id never removed by number")
    eq(mk2:status().stranded, 1)
    handlers.player_spawned("player_spawned", {})
    eq(next(mk2.owned), nil, "ids forgotten on a new player ped")
    g2.stop()
    eq(#kept.n03_markers.pending, 0)
end)

-- A copy of the example sites with Lake Leonida restricted to sales, as a future site may be.
local function restricted()
    local sites = {}
    for i, s in ipairs(EX.SITES) do
        local c = {}
        for k, v in pairs(s) do c[k] = v end
        if s.id == "lake_leonida" then c.services = {shop=true, sell=true} end
        sites[i] = c
    end
    return sites
end

case("sale-only suppliers refuse pass and upgrade inputs", function()
    local w = W.new({sites=restricted()})
    arrive(w, "lake_leonida", -1)
    w.frame(nil, w.intent("browse"))
    for _, label in ipairs({"Buy", "Cooler to"}) do
        local row = assert(W.focus(w, label))
        eq(row.enabled, false)
        eq(row.reason, "Not offered here")
        eq(w.frame(W.A).screen, "list")
    end
    eq(w.commits, 0)
    openSell(w, "Bluegill"); w.frame(W.A, nil, true, 400)
    eq(w.held.stamp.service, "sell")
    assert(w.release())
end)

case("review 1: a rewritten effect stamp cannot move a site A commit to site B", function()
    local w = W.new()
    arrive(w, "lake_leonida", -1)
    openSell(w, "Bluegill"); w.frame(W.A, nil, true, 400)
    local e = w.held
    arrive(w, "port_gellhorn", 1)
    e.stamp = w.reg:stamp("shop")
    eq(e.stamp.site, "port_gellhorn")
    local ok, why = w.release()
    eq(ok, nil); eq(why, "quote from another site"); eq(w.commits, 0)
    eq(#w.view.state.cooler, 2)
end)

case("review 1: a changed quote or base is refused; the recorded stamp is used once", function()
    local w = W.new()
    arrive(w, "lake_leonida", -1)
    openSell(w, "Bluegill"); w.frame(W.A, nil, true, 400)
    local e = w.held
    local credit = e.quote.credit
    e.quote.credit = credit+90
    eq(select(2, w.desk:authorize(e)), "commit changed")
    e.quote.credit = credit
    local base = e.base
    e.base = base.." "
    eq(select(2, w.desk:authorize(e)), "commit changed")
    e.base = base
    eq(select(2, w.desk:authorize({token=e.token+1, base=e.base, quote=e.quote})), "unknown commit")
    eq(w.desk:authorize(e).site, "lake_leonida")
    eq(select(2, w.desk:authorize(e)), "already authorized")
end)

case("a host refusal immediately retires an unanswered write", function()
    local w = W.new()
    arrive(w, "key_lento")
    openSell(w, "Bluegill"); w.frame(W.A, nil, true, 400)
    eq(w.desk:acknowledge(w.held.token, nil), true)
    eq(select(2, w.commit(w.held)), "already answered")
    eq(w.commits, 0)
end)

case("review 2: commit ids are desk-wide; a stale ack never settles another site's commit", function()
    local w = W.new()
    arrive(w, "key_lento")
    openSell(w, "Bluegill"); w.frame(W.A, nil, true, 400)
    local first = w.held.token
    eq(w.release() ~= nil, true)
    w.frame(W.A); w.frame(W.B)
    arrive(w, "lake_leonida", -1)
    openSell(w, "Lake Chubsucker"); w.frame(W.A, nil, true, 400)
    local second = w.held.token
    eq(second ~= first, true, "unique ids across rebind")
    eq(w.desk:acknowledge(first, nil), false, "stale ack ignored")
    w.frame()
    eq(w.desk.desk.screen, "pending", "second commit still pending")
    eq(w.release() ~= nil, true)
    w.frame()
    eq(w.desk.desk.screen, "result"); eq(w.desk.desk.result.ok, true)
    eq(w.commits, 2); eq(#w.view.state.receipts, 2)
    eq(w.desk:acknowledge(second, nil), false, "repeated ack ignored")
end)

-- N04 ------------------------------------------------------------------------------------
case("N04: every regular supplier offers sales, passes and upgrades; only Key Lento talks", function()
    for _, cat in ipairs({W.CATALOGUE, EX.SITES}) do
        for _, s in ipairs(cat) do
            local site = assert(R.site(s))
            eq(site.services.sell and site.services.pass and site.services.upgrade, true, s.id)
            eq(site.services.talk == true, s.id == "key_lento", s.id.." talk")
        end
    end
    local r = R.new(W.CATALOGUE, {})
    eq(#r:eligible(), 0, "still disabled and unmeasured")
end)

local function tabTo(w, id)
    for _ = 1, 3 do
        if w.view_ and w.view_.tab == id then return end
        w.frame(W.NEXT)
    end
    eq(w.view_.tab, id, "tab")
end

case("N04: three services across three sites on one ledger, tabbed", function()
    local w = W.new({tabs=true})
    -- A pass at the lake, a sale at the pier, an upgrade at Key Lento: one ledger, three receipts.
    arrive(w, "lake_leonida", -1)
    w.frame(nil, w.intent("browse")); eq(w.view_.tab, "sell"); eq(w.view_.title, "Lake Leonida jetty")
    tabTo(w, "licences"); eq(w.view_.focus, "pass:1"); eq(w.view_.rows[1].reason, "Held")
    w.frame(W.DOWN); w.frame(W.A); w.frame(W.A, nil, false, 400)
    eq(w.view_.screen, "result"); eq(w.view_.info[1], "Pass bought   -$200")
    w.frame(W.A); w.frame(W.B)
    arrive(w, "port_gellhorn", 1)
    w.frame(nil, w.intent("browse")); eq(w.view_.title, "Port Gellhorn pier")
    assert(W.focus(w, "Bluegill")); w.frame(W.A)
    assert(W.focus(w, "Sell 1")); w.frame(W.A); w.frame(W.A, nil, false, 400)
    eq(w.view_.info[1], "Sold 1 fish   +$10")
    w.frame(W.A); w.frame(W.B)
    arrive(w, "key_lento")
    w.frame(nil, w.intent("browse"))
    tabTo(w, "cooler"); w.frame(W.A); w.frame(W.A, nil, false, 400)
    eq(w.view_.info[1], "Cooler upgraded   -$100")
    eq(w.commits, 3); eq(#w.view.state.receipts, 3); eq(w.view.state.pending, 400-200+10-100); eq(w.view.state.level, 2)
    eq(w.view.state.capacity, 9); eq(#w.view.state.cooler, 1)
    eq(#w.refusals, 0)
end)

case("N04: a tabbed licence offer from one site never commits at another", function()
    local w = W.new({tabs=true})
    arrive(w, "lake_leonida", -1)
    w.frame(nil, w.intent("browse")); tabTo(w, "licences"); w.frame(W.DOWN)
    w.frame(W.A); eq(w.view_.screen, "confirm")
    arrive(w, "port_gellhorn", 1)
    w.frame(W.A, nil, false, 400)
    eq(w.commits, 0)
    w.frame(nil, w.intent("browse")); eq(w.view_.screen, "list"); eq(w.view_.tab, "sell", "fresh counter")
end)

case("N04: restricted sites keep closed tabs in the tabbed counter", function()
    local w = W.new({sites=restricted(), tabs=true})
    arrive(w, "lake_leonida", -1)
    w.frame(nil, w.intent("browse"))
    local offered = {}
    for _, t in ipairs(w.view_.tabs) do offered[t.id] = t.offered end
    eq(offered.sell, true); eq(offered.licences, false); eq(offered.cooler, false)
    tabTo(w, "licences"); eq(w.view_.empty, "Not offered at this counter")
    w.frame(W.A); eq(w.commits, 0)
end)

-- N05 · natural approach ------------------------------------------------------------------
-- A door counter at the origin facing west (heading 90): customers stand at negative x.
local function door(extra)
    local d = {id="key_lento", name="Door", services={shop=true, sell=true, pass=true, upgrade=true, talk=true},
        radius=3, vertical=1.2, position={x=0, y=0, z=3}, measured=true, enabled=true,
        facing=90, arc=60, look=75, pin=1.9}
    for k, v in pairs(extra or {}) do d[k] = v end
    local r = R.new({d})
    local t = 0
    local function feed(x, y, z, h, blocked)
        t = t+100
        return r:update({position={x=x, y=y, z=z, verified=true}, tick=t, session="s", heading=h, blocked=blocked})
    end
    return r, feed
end

case("N05: heading convention: 0 is +y, 90 is -x, turn is the smaller angle", function()
    eq(R.heading(0, 1), 0); eq(math.floor(R.heading(-1, 0)+0.5), 90); eq(math.floor(R.heading(1, 0)+0.5), 270)
    eq(R.turn(350, 10), 20); eq(R.turn(90, 270), 180)
end)

case("N05: a door counter opens only from its front, turned toward it", function()
    local r, feed = door()
    feed(-1, 0, 3, 270); eq(feed(-1, 0, 3, 270).id, "key_lento", "in front, facing the door")
    eq(r:current().pin, 1.9); eq(r:current().facing, 90)
    r:invalidate("t"); feed(1, 0, 3, 90); eq(feed(1, 0, 3, 90), nil, "behind the door (through the wall)")
    r:invalidate("t"); feed(0, 1.5, 3, 180); eq(feed(0, 1.5, 3, 180), nil, "beside the door, outside the arc")
    r:invalidate("t"); feed(-1, 0, 3, 90); eq(feed(-1, 0, 3, 90), nil, "back to the door")
    r:invalidate("t"); feed(-1, 0, 3, nil); eq(feed(-1, 0, 3, nil), nil, "heading unknown")
    r:invalidate("t"); feed(-1, 0, 4.5, 270); eq(feed(-1, 0, 4.5, 270), nil, "a floor above")
    r:invalidate("t"); feed(-1, 0, 1.5, 270); eq(feed(-1, 0, 1.5, 270), nil, "water or a deck below")
    r:invalidate("t"); feed(-1, 0, 3, 270, "water"); eq(feed(-1, 0, 3, 270, "water"), nil, "swimming in front")
    r:invalidate("t"); feed(-2.9, 0, 3, 270); eq(feed(-2.9, 0, 3, 270).id, "key_lento", "inside 3 m")
    r:invalidate("t"); feed(-3.2, 0, 3, 270); eq(feed(-3.2, 0, 3, 270), nil, "beyond 3 m")
end)

case("N05: once open, turning away keeps it; walking behind, into water or a vehicle drops it", function()
    local r, feed = door()
    feed(-1, 0, 3, 270); feed(-1, 0, 3, 270)
    eq(feed(-1, 0, 3, 90).id, "key_lento", "turned round to look at the menu")
    eq(feed(-1, 1.2, 3, 0).id, "key_lento", "a step aside within arc + margin")
    eq(feed(-1, 0, 3, 270, "water"), nil, "water drops it")
    feed(-1, 0, 3, 270); eq(r:current().id, "key_lento")
    eq(feed(-1, 0, 3, 270, "vehicle"), nil, "a vehicle drops it")
    feed(-1, 0, 3, 270); feed(0.5, 0.2, 3, 270)   -- through the door point to its back
    eq(feed(1.0, 0, 3, 270), nil, "behind the counter")
end)

case("N05: a commit from behind the counter is refused before the ledger", function()
    local r, feed = door()
    feed(-1, 0, 3, 270); feed(-1, 0, 3, 270)
    local stamp = r:stamp("sell")
    eq(r:proximity(stamp, {x=-1, y=0, z=3, verified=true}, "supplier-1", "s", 1).site, "key_lento")
    local _, why = r:proximity(stamp, {x=1.0, y=0.1, z=3, verified=true}, "supplier-1", "s", 1)
    eq(why, "behind Door")
end)

case("N05: overrides carry facing, arc, look, pin and a name; bad values change nothing", function()
    local list, errs = R.parse_overrides("locations v1\nsite key_lento 1 2 3 enable radius=3 vertical=1.2 facing=91.8 arc=60 look=75 pin=1.9 name=Isla_clubhouse\n")
    eq(#errs, 0); eq(list[1].name, "Isla clubhouse"); eq(list[1].facing, 91.8)
    local r = R.new(W.CATALOGUE)
    eq(r:apply(list), 1); local s = r.sites.key_lento
    eq(s.name, "Isla clubhouse"); eq(s.arc, 60.0); eq(s.look, 75.0); eq(s.pin, 1.9); eq(s.facing, 91.8)
    for _, bad in ipairs({"facing=360", "arc=5", "look=10", "pin=9", "name=a/b"}) do
        local l2, e2 = R.parse_overrides("locations v1\nsite lake_leonida 1 2 3 enable "..bad.."\n")
        eq(#e2 + (#l2 > 0 and (r:apply(l2) == 0 and 1 or 0) or 0) >= 1, true, bad)
    end
    eq(r:blocked("lake_leonida"), "disabled", "nothing half applied")
    local l3 = R.parse_overrides("locations v1\nsite lake_leonida 1 2 3 enable arc=60\n")
    eq(r:apply(l3), 0, "arc without facing")
end)

case("N05: a fishing marker is one objective marker with the fishing style added", function()
    local calls = {}
    local vh = {marker_add=function(p, style) calls[#calls+1] = "add "..tostring(style); return 41 end,
        marker_remove=function() return true end, joaat=function(n) return #n end,
        native=function(n, id, h) calls[#calls+1] = n.." "..id.." "..h; return true end}
    local a = M.vh(vh)
    eq(a.add({x=1, y=2, z=3}, "fishing"), 41)
    eq(#calls, 2); eq(calls[1], "add objective"); eq(calls[2], "MAP::_BLIP_ADD_STYLE 41 "..#M.FISHING)
    vh.marker_add = function() return nil end
    eq(a.add({x=1, y=2, z=3}, "fishing"), nil, "no marker, no style call")
end)

print(passed.." N03 location tests passed")
