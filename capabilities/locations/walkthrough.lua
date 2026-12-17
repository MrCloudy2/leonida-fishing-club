-- N03 walkthrough: one Club ledger across three SYNTHETIC supplier sites.
-- lua5.4 capabilities/locations/walkthrough.lua   (from the repository root)
local W = dofile("capabilities/locations/world.lua")
local w = W.new()
local function say(...) print(table.concat({...}, " ")) end
local function where()
    local a = w.reg:current()
    return a and (a.name.." (gen "..a.generation..")") or "no site (gen "..w.reg.generation..")"
end
local function ledger()
    local s = w.view.state
    return ("ledger rev %d   credit $%d   cooler %d/%d   receipts %d"):format(w.view.revision, s.pending,
        #s.cooler, s.capacity, #s.receipts)
end
local function show(v) if v then print(W.counter.text(v)) end end
local function confirm(text)
    w.frame(nil, w.intent("browse"))
    assert(W.focus(w, text), text)
    w.frame(W.A)
    local v = w.frame(W.A, nil, false, 400)
    w.frame(W.A); w.frame(W.B)   -- continue, close
    return v
end

say("== Sites"); for _, id in ipairs(w.reg.order) do say("  ", id, w.reg:blocked(id) or "eligible (synthetic)") end
say(ledger())

say("\n== Arrive at Key Lento")
w.at("key_lento"); w.frame(); w.frame()
say("  at", where(), "  markers:", table.concat(w.markers:status().shown, ", "))
local _, _, talk = w.frame(nil, w.intent("talk"))
say("  Talk intent -> Dot", talk and "talks here" or "unavailable")
show(confirm("Cooler to 9"))
say(ledger())

say("\n== Offer at Key Lento, then fast travel before confirming")
w.frame(nil, w.intent("browse")); W.focus(w, "Coastal"); show(w.frame(W.A))
local stale = w.intent("browse")[1]
w.at("lake_leonida"); w.frame()
say("  travelled:", where(), "  notice:", tostring(w.desk.notice))
w.frame()
say("  at", where())
local _, _, t2 = w.frame(nil, w.intent("talk"))
say("  Talk intent at the lake -> Dot", t2 and "talks here" or "stays at Key Lento")
w.frame(nil, {stale}); say("  stale Key Lento browse intent:", w.desk.log[#w.desk.log])
say(ledger())

say("\n== Sell one fish at Lake Leonida")
w.frame(nil, w.intent("browse")); W.focus(w, "Bluegill"); w.frame(W.A); W.focus(w, "Sell 1"); w.frame(W.A)
show(w.frame(W.A, nil, false, 400))
say(ledger())
w.frame(W.A); w.frame(W.B)

say("\n== Overlap: Port Gellhorn pier is 5 m from the jetty")
for _, dx in ipairs({2.4, 3.6, 4.8, 5.4, 5.6}) do
    w.at("lake_leonida", dx); w.frame()
    say(("  %.1f m east of the jetty: %s"):format(dx, where()))
end

say("\n== Quote at Port Gellhorn, host answers only after the player is back at the jetty")
w.frame(nil, w.intent("browse")); W.focus(w, "Lake Chubsucker"); w.frame(W.A); W.focus(w, "Sell 1"); w.frame(W.A)
w.frame(W.A, nil, true, 400)
say("  commit proposed at", w.held.stamp.site, "gen", w.held.stamp.generation)
w.at("lake_leonida", -1.0); w.frame(); w.frame(); w.frame()
say("  now at", where())
local ok, why = w.release()
say("  late commit:", ok and "stored" or "refused ("..why..")")
for _ = 1, 3 do w.frame() end
say("  counter says:", tostring(w.desk.notice), "  host refused:", w.refusals[#w.refusals])
say(ledger())

say("\n== Save load, then disable Port Gellhorn while its removal fails once")
w.game.load_save()
local foreign = w.game.foreign({x=0, y=0, z=0})
w.reg:invalidate("load"); w.markers:reset("load", w.tick)
for _ = 1, 15 do w.frame() end
say("  markers after settle:", table.concat(w.markers:status().shown, ", "))
local id = w.markers.owned.port_gellhorn.id
w.game.keep[id] = 1
w.reg:enable("port_gellhorn", false)
w.frame(); say("  pending removals:", w.markers:status().pending, " at", where())
for _ = 1, 8 do w.frame() end
say("  after retry:", table.concat(w.markers:status().shown, ", "), "pending", w.markers:status().pending,
    "  foreign kept:", tostring(w.game.blips[foreign] ~= nil), "  route untouched:", tostring(w.game.route.waypoint))
say("  waypoint-style markers created:", w.game.waypoint_adds)

say("\n== Unload")
w.markers:clear(w.tick)
say("  our blips left:", w.game.count("FishingClub"), " foreign kept:", tostring(w.game.blips[foreign] ~= nil))
say(ledger())
say("Receipts:")
for _, r in ipairs(w.view.state.receipts) do say("  ", r.id, r.kind, "+$"..r.credit, "-$"..r.debit) end
