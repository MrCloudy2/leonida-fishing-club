-- N04 storefront tabs. Run from the repository root: lua5.4 capabilities/counter/test_tabs.lua
-- The real controller with tabs=true over the merged shop.lua and the synthetic harness host.
package.path = "capabilities/counter/?.lua;"..package.path
local H = require("harness")
local shop, counter, cat = H.shop, H.counter, H.cat
local A, B, DOWN, UP, USE = H.A, H.B, H.DOWN, H.UP, H.USE
local LEFT = {{key="talk", down=true}, {key="talk", down=false}}
local RIGHT = USE

local passed = 0
local function case(name, fn) fn(); passed = passed+1; io.write("ok  ", name, "\n") end
local function eq(a, b, m) if a ~= b then error((m or "")..": expected "..tostring(b).." got "..tostring(a), 2) end end

local function session(state, opts)
    opts = opts or {}
    local t = {host=H.host(state or H.state()), tick=100000}
    t.c = counter.new{shop=shop, catalogue=cat, counter=H.COUNTER, tabs=true, services=opts.services}
    function t:frame(inputs, extra, dt)
        self.tick = self.tick+(dt or 500)
        self.env = H.env(self.host, self.tick, extra)
        self.view, self.effects = self.c:step(self.env, inputs or {})
        return self.view, self.effects
    end
    function t:open() self:frame(USE); assert(self.view.screen == "list", counter.text(self.view)) end
    function t:focus(id)
        for _ = 1, 20 do
            if self.view.focus == id then return end
            self:frame(DOWN)
        end
        error("no row "..id.."\n"..counter.text(self.view))
    end
    function t:ids()
        local out = {}
        for _, r in ipairs(self.view.rows) do out[#out+1] = r.id end
        return table.concat(out, ",")
    end
    function t:commit(e)
        local stored = self.host:apply(e)
        assert(self.c:acknowledge(e.token, stored))
        self:frame()
        return stored
    end
    return t
end
local function tab(v, id) for _, t in ipairs(v.tabs) do if t.id == id then return t end end end

case("opens on Sell Fish with three tabs, counts and no Leave row", function()
    local t = session(); t:open()
    local v = t.view
    eq(v.tab, "sell"); eq(#v.tabs, 3)
    eq(v.tabs[1].label, "Sell Fish"); eq(v.tabs[2].label, "Licences"); eq(v.tabs[3].label, "Cooler")
    eq(tab(v, "sell").count, 4, "four fish incl. illicit"); eq(tab(v, "licences").count, 3); eq(tab(v, "cooler").count, 1)
    eq(t:ids(), "all,fish:legacy:111:1,fish:111:12,fish:111:13,fish:111:14,sell")
    eq(v.focus, "all")
    eq(v.status.credit, 180); eq(v.status.xp, 260); eq(v.status.pass.state, "held"); eq(v.status.pass.left, "2d 2h")
    eq(v.status.cooler.used, 4); eq(v.status.cooler.capacity, 6); eq(v.status.cooler.max, 12)
    assert(not counter.text(v):find("Leave counter", 1, true))
    assert(counter.text(v):find("[Sell Fish 4] | Licences 3 | Cooler 1", 1, true), counter.text(v))
    -- Every row of the list carries a price or payout column and a verb for its action glyph.
    for _, r in ipairs(v.rows) do
        assert(r.name and r.detail, r.id)
        if r.enabled then assert(r.verb, r.id) end
        if r.fish and not r.illicit then assert(r.price:match("^%$%d+$"), r.id) end
    end
end)

case("empty cooler opens on Licences; Sell Fish shows an empty state", function()
    local s = H.state(); s.cooler = {}
    local t = session(s); t:open()
    eq(t.view.tab, "licences"); eq(t:ids(), "pass:1,pass:2,pass:3")
    t:frame(LEFT)
    eq(t.view.tab, "sell"); eq(#t.view.rows, 0); eq(t.view.empty, "Your cooler is empty"); eq(t.view.focus, nil)
    t:frame(A); t:frame(DOWN); t:frame(UP)
    eq(t.view.screen, "list", "accept and moves on an empty tab are harmless")
    eq(#t.host.saves, 0)
end)

case("left and right wrap through tabs and each tab remembers its focus", function()
    local t = session(); t:open()
    t:focus("fish:111:13")
    t:frame(RIGHT); eq(t.view.tab, "licences"); eq(t.view.focus, "pass:1")
    t:frame(DOWN); eq(t.view.focus, "pass:2")
    t:frame(RIGHT); eq(t.view.tab, "cooler"); eq(t.view.focus, "upgrade")
    t:frame(RIGHT); eq(t.view.tab, "sell"); eq(t.view.focus, "fish:111:13", "focus kept")
    t:frame(LEFT); eq(t.view.tab, "cooler")
    t:frame(LEFT); eq(t.view.tab, "licences"); eq(t.view.focus, "pass:2")
    t:frame({{key="next", down=true}, {key="next", down=false}}); eq(t.view.tab, "cooler")
    t:frame({{key="prev", down=true}, {key="prev", down=false}}); eq(t.view.tab, "licences")
    t:frame({{key="pick", id="tab:sell"}}); eq(t.view.tab, "sell")
    t:frame({{key="pick", id="tab:bogus"}}); eq(t.view.tab, "sell")
    -- Up and down wrap inside the tab only.
    t:frame({{key="pick", id="tab:cooler"}}); t:frame(DOWN); eq(t.view.focus, "upgrade")
end)

case("a held direction changes one tab, not one per frame", function()
    local t = session(); t:open()
    t:frame({{key="use", down=true}})
    eq(t.view.tab, "licences")
    for _ = 1, 5 do t:frame({{key="use", down=true}}) end
    eq(t.view.tab, "licences", "repeat while held")
    t:frame({{key="use", down=false}}); t:frame(RIGHT)
    eq(t.view.tab, "cooler")
end)

case("multi-select: mark all, running total, clear all, illicit fish stay out", function()
    local t = session(); t:open()
    t:frame(A)
    local v = t.view
    eq(v.status.selected, 3); eq(v.status.total, 34); eq(v.status.legal, 3)
    local sell = v.rows[#v.rows]
    eq(sell.label, "Sell 3 fish   $34"); eq(sell.price, "+$34"); eq(sell.enabled, true)
    eq(v.rows[1].label, "Clear all marks")
    t:frame(A); eq(t.view.status.selected, 0); eq(t.view.rows[#t.view.rows].enabled, false)
    eq(t.view.rows[#t.view.rows].reason, "Select fish to sell")
    t:focus("fish:legacy:111:1"); t:frame(A)
    eq(t.view.notice, "Not bought here"); eq(t.view.status.selected, 0)
    t:focus("fish:111:14"); t:frame(A); eq(t.view.status.total, 14)
    -- Marks follow the fish across tab changes.
    t:frame(RIGHT); t:frame(LEFT); eq(t.view.status.selected, 1)
end)

case("licences show shortfalls, held passes and tier replacement", function()
    local t = session(); t:open(); t:frame(RIGHT)
    local rows = t.view.rows
    eq(rows[1].reason, "Held"); eq(rows[1].detail, "Held   2d 2h left"); eq(rows[1].price, "$75")
    eq(rows[2].reason, "$20 short"); eq(rows[2].detail, "7 game days   250 XP   replaces Shore")
    eq(rows[3].reason, "240 XP short")
    t:frame(DOWN); t:frame(A)
    eq(t.view.screen, "list"); eq(t.view.notice, "$20 short")
end)

case("confirm, receipt and exactly one sale from the Sell Fish tab", function()
    local t = session(); t:open()
    t:focus("fish:111:12"); t:frame(A); t:focus("fish:111:14"); t:frame(A)
    t:focus("sell"); t:frame(A)
    eq(t.view.screen, "confirm"); eq(t.view.tab, "sell")
    eq(t.view.offer.kind, "sell"); eq(t.view.offer.credit, 24); eq(t.view.offer.before, 180); eq(t.view.offer.after, 204)
    t:frame(A, nil, 100)
    eq(t.view.ready, false, "inside the confirm delay"); eq(#t.effects, 0)
    t:frame(RIGHT, nil, 100); eq(t.view.tab, "sell", "tabs are locked while confirming")
    local _, effects = t:frame(A, nil, 400)
    eq(#effects, 1)
    for _ = 1, 3 do t:frame(A); eq(#t.effects, 0, "no second commit while pending") end
    t:commit(effects[1])
    eq(t.view.screen, "result"); eq(t.view.info[1], "Sold 2 fish   +$24")
    eq(#t.host.saves, 1); eq(t.host.state.pending, 204)
    t:frame(A)
    eq(t.view.screen, "list"); eq(t.view.tab, "sell")
    eq(t:ids(), "fish:legacy:111:1,fish:111:13,sell", "only one legal fish left: no mark-all row")
    eq(t.view.status.selected, 0)
end)

case("a stale licence quote is withdrawn without a commit and the tab stays", function()
    local s = H.state(); s.pending = 600; s.total = 60
    local t = session(s); t:open(); t:frame(RIGHT); t:frame(DOWN)
    t:frame(A); eq(t.view.screen, "confirm")
    t.host:app({kind="upgrade"}, t.tick)
    t:frame(nil, nil, 400)
    eq(t.view.screen, "list"); eq(t.view.tab, "licences")
    eq(t.view.notice, counter.explain("quote stale")); eq(#t.effects, 0)
    eq(t.host.commits, 0)
end)

case("full cooler and its largest size", function()
    local s = H.state(); s.capacity = 12; s.pending = 50
    local t = session(s); t:open(); t:frame(LEFT)
    eq(t.view.tab, "cooler"); eq(#t.view.rows, 0); eq(t.view.status.cooler.full, true)
    eq(t.view.empty, "Nothing to buy here")
    local s2 = H.state(); s2.pending = 50
    local t2 = session(s2); t2:open(); t2:frame(LEFT)
    eq(t2.view.rows[1].reason, "$50 short")
end)

case("restricted services keep their tabs visible but closed", function()
    local t = session(nil, {services={shop=true, sell=true}}); t:open()
    eq(t.view.tab, "sell"); eq(tab(t.view, "licences").offered, false); eq(tab(t.view, "cooler").offered, false)
    t:frame(RIGHT)
    eq(t.view.empty, "Not offered at this counter")
    for _, r in ipairs(t.view.rows) do eq(r.enabled, false); eq(r.reason, "Not offered here") end
    t:frame(A); eq(t.view.screen, "list"); eq(#t.host.saves, 0)
    local s = H.state(); s.cooler = {}
    local t2 = session(s, {services={shop=true, pass=true}}); t2:open()
    eq(t2.view.tab, "licences", "first offered tab")
    local t3 = session(H.state(), {services={shop=true, upgrade=true}}); t3:open()
    eq(t3.view.tab, "cooler")
end)

case("walking away closes; reopening starts again on the opening tab", function()
    local t = session(); t:open(); t:frame(RIGHT); t:frame(RIGHT)
    t:frame(A); eq(t.view.screen, "confirm")
    t:frame({}, {metres=30})
    eq(t.view.screen, "closed"); eq(t.view.notice, "You walked away. Nothing was sold or bought")
    t:open(); eq(t.view.tab, "sell"); eq(t.view.focus, "all")
    t:frame(B); eq(t.view.screen, "closed")
end)

print(passed.." tab cases passed")
