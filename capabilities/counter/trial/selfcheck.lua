-- E02d scripted checks. They drive the real E02c controller with synthetic positions and a fresh
-- synthetic ledger, so they run the same way offline and inside ViceMenu's Lua at trial start.
-- They show that the bound modules behave; they are not observations of the game.
return function(shop, counter, cat, L, minute, log)
    local results, failed = {}, 0
    local function check(name, ok, detail)
        results[#results+1] = (ok and "PASS " or "FAIL ")..name..(detail and (" · "..detail) or "")
        if not ok then failed = failed+1 end
        if log then log(results[#results]) end
    end
    local origin = {x=0.0, y=0.0, z=0.0}
    local c = counter.new{shop=shop, catalogue=cat, counter=origin}
    local host = L.host(shop, L.state(shop, cat, minute))
    local tick, commits = 1000000, 0
    local function at(m, verified) return {x=m, y=0.0, z=0.0, verified=verified ~= false} end
    local function frame(inputs, pos, dt)
        tick = tick+(dt or 400)
        local view, effects = c:step({tick=tick, minute=minute, owner=L.OWNER, session=L.SESSION, state=host.state,
            position=pos or at(0.0), mission=false, eligible=true}, inputs or {})
        for _, e in ipairs(effects) do
            commits = commits+1
            c:acknowledge(e.token, host:apply(e))
        end
        return view
    end
    local function key(k) return {{key=k, down=true}, {key=k, down=false}} end
    local function pick(id) return {{key="pick", id=id}} end
    local function has(view, id) for _, r in ipairs(view.rows) do if r.id == id then return r end end end

    local v = frame()
    check("initial position at the counter offers Use", v.screen == "closed" and v.prompt == "Use the Club counter")
    v = frame(key("use"), at(0.0, false))
    check("unknown position keeps it closed and silent", v.screen == "closed" and v.prompt == nil)
    v = frame(key("use"), at(12.0))
    check("out of range keeps it closed", v.screen == "closed" and v.prompt == nil)
    v = frame(key("use"), at(3.5))
    check("inside 4 m opens the list", v.screen == "list" and has(v, "leave") ~= nil)
    v = frame(nil, at(6.0))
    check("walking out closes it", v.screen == "closed" and (v.notice or ""):find("walked away") ~= nil, v.notice)
    local before = shop.encode(host.state)
    frame(key("use"))
    frame(pick("fish:e02d:12"))
    v = frame(pick("sell"))
    check("sale offer shows credit before and after", v.screen == "confirm"
        and (v.info[#v.info] or ""):find("Club credit") ~= nil, v.info[#v.info])
    v = frame(pick("cancel"))
    check("Cancel returns to the list and changes nothing", v.screen == "list" and shop.encode(host.state) == before
        and commits == 0)
    v = frame(pick("leave"))
    check("Leave closes and changes nothing", v.screen == "closed" and shop.encode(host.state) == before and commits == 0)

    -- One confirmed sale of one Bluegill, with a held and a too-early confirm on the way.
    frame(key("use"))
    frame(pick("fish:e02d:12"))
    v = frame(pick("sell"))
    local credit0 = host.state.pending
    frame({{key="accept", down=true}}, nil, 100)          -- too early, then held
    v = frame({{key="accept", down=true}}, nil, 600)
    check("early and held confirm are ignored", v.screen == "confirm" and commits == 0)
    frame({{key="accept", down=false}}, nil, 50)
    v = frame(key("accept"), nil, 50)
    local r = host.state.receipts[#host.state.receipts]
    check("one confirmed sale commits once", commits == 1 and r and r.kind == "sell" and #r.items == 1
        and r.items[1] == "e02d:12", r and counter.describe(r))
    check("credit after equals before plus the receipt", r and host.state.pending == credit0+r.credit-r.debit,
        credit0.." -> "..host.state.pending)
    local still = false
    for _, e in ipairs(host.state.cooler) do if e.id == "e02d:12" then still = true end end
    check("sold fish left the cooler", not still)
    v = frame(pick("confirm"))
    check("repeating Confirm after the sale commits nothing", commits == 1)
    v = frame(key("accept"))
    check("result continues to the list", v.screen == "list")

    -- Cooler upgrade and a pass where the example ledger allows it.
    local up = has(v, "upgrade")
    if up and up.enabled then
        local cap = host.state.capacity
        frame(pick("upgrade")); frame(pick("confirm"), nil, 400); v = frame(key("accept"))
        check("cooler upgrade", host.state.capacity > cap and commits == 2, cap.." -> "..host.state.capacity)
    else
        check("cooler upgrade", false, up and up.reason or "no row")
    end
    local bought = false
    for tier = 1, #shop.licences do
        local row = has(v, "pass:"..tier)
        if row and row.enabled and not bought then
            local n = commits
            frame(pick(row.id)); frame(pick("confirm"), nil, 400); v = frame(key("accept"))
            check("pass "..shop.licences[tier].name, commits == n+1 and host.state.level == tier)
            bought = true
        end
    end
    if not bought then check("pass purchase available", minute == nil, "no pass row enabled (minute "..tostring(minute)..")") end
    check("synthetic ledger still valid", shop.validate(host.state, cat) == true)
    return failed, results
end
