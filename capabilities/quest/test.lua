-- QUEST01 deterministic playthrough tests. Real shop, ledger and counter on in-memory files.
-- Run from the repository root: lua5.4 capabilities/quest/test.lua
local W = dofile("capabilities/quest/world.lua")
local A = dofile("capabilities/quest/adapter.lua")
local F = dofile("capabilities/quest/fake_vh.lua")
local Q, L, shop = W.Q, W.L, W.shop

local passed = 0
local function case(name, fn) fn(); passed = passed+1; io.write("ok  ", name, "\n") end
local function has(text, part) return text:find(part, 1, true) ~= nil end
local function check(cond, msg, view)
    if not cond then error(msg..(view and ("\n"..Q.text(view)) or ""), 2) end
end
local function count(list, part)
    local n = 0
    for _, t in ipairs(list) do if has(t, part) then n = n+1 end end
    return n
end

-- Frames ------------------------------------------------------------------------------------
local function idle(w, n, ms) local v; for _ = 1, n or 2 do v = w:frame(nil, nil, ms or 100) end; return v end
local function say(w, inputs) w:frame(inputs, nil, 400); return idle(w, 2) end

-- Opens the conversation from the phone (or the dock) and accepts, skipping the introduction.
local function accept(w, from)
    if from == "dock" then w.metres = 1.5; w:frame(W.USE, nil, 400) else w:frame(W.pick("phone"), nil, 400) end
    local v = idle(w, 1)
    if v.dialogue and v.dialogue.step then v = say(w, W.B) end
    check(v.dialogue and v.dialogue.focus == "accept", "offer shown", v)
    w:frame(W.pick("accept"), nil, 400)
    v = idle(w, 2)
    check(v.stage == "active", "accepted", v)
    return say(w, W.A)
end

-- The real counter. Each pick waits out the confirm delay.
local function desk(w, picks)
    w.metres = 1.5
    w:frame(nil, W.USE, 400)
    for _, id in ipairs(picks) do w:frame(nil, W.pick(id), 400) end
    w:frame(nil, nil, 400)
    return w.deskView
end
local function buyPass(w) return desk(w, {"pass:1", "confirm", "leave"}) end
local function legal(w)
    if not (w.view and w.view.state) then return nil end
    for _, e in ipairs(w.view.state.cooler) do if e.legal then return e.id end end
end
local function sell(w, id) return desk(w, {"fish:"..id, "sell", "confirm", "leave"}) end
-- Ten landings bring 100 XP; 9 of them with $10 credit leaves $90 after the first one.
local function grind(w, n, credit) for _ = 1, n do w:land(W.BLUEGILL, 12, {credit=credit or 10}) end end

local function filesUnchangedBy(w, fn)
    local before = w.files[L.CLUB]
    fn()
    return w.files[L.CLUB] == before
end

-- Cases -------------------------------------------------------------------------------------
case("beginner: first catch invites, explains shortfalls, buys pass, keeps and delivers", function()
    local w = W.new()
    w.metres = 60
    local v = idle(w, 3)
    check(v.stage == "new" and #w.phone == 0, "nothing before a trigger", v)
    w:land(W.BLUEGILL, 12)
    v = idle(w, 3)
    check(v.stage == "invited" and #w.phone == 1, "one phone invitation after the first catch", v)
    check(has(w.phone[1], "Key Lento"), "invitation names the dock")
    v = accept(w)
    check(v.tracker and has(v.tracker[1].why, "Land 9 more fish (10/100 XP)")
        and has(v.tracker[1].why, "$65 more credit"), "both shortfalls explained", v)
    grind(w, 9, 0)
    v = idle(w)
    check(has(v.tracker[1].why, "Earn $65 more Club credit ($10 of $75)"), "credit shortfall alone", v)
    grind(w, 1, 70)
    v = idle(w)
    check(has(v.tracker[1].why, "Ready: buy it at the counter for $75"), "ready", v)
    buyPass(w)
    v = idle(w)
    check(v.tracker[1].done and has(v.tracker[2].why, "Land a fish your pass covers"), "pass done, keep next", v)
    check(count(w.notes, "Next: Keep a legal fish") == 1, "next-step notice once")
    w.metres = 60
    w:land(W.BASS, 40, {keep=true})
    v = idle(w)
    check(v.tracker[2].done and has(v.tracker[3].why, "Key Lento counter"), "kept, deliver next", v)
    check(v.stage == "active" and not v.unlock, "no unlock before the sale", v)
    local credit = w.view.state.pending
    sell(w, legal(w))
    check(w.view.state.pending == credit+14, "the real sale paid through the ledger")
    v = idle(w, 3)
    check(v.stage == "done" and v.unlock and v.unlock.rows[1].price >= v.unlock.rows[#v.unlock.rows].price,
        "completed with the tide chart", v)
    check(count(w.notes, "Quest complete") == 1, "completion shown once")
    check(Q.decode(w.files["quest.txt"]).receipt:match("^r:111:%d+$"), "receipt recorded")
    -- Reload: still done, nothing repeats.
    w:reload("222")
    v = idle(w, 4)
    check(v.stage == "done" and count(w.notes, "Quest complete") == 1 and #w.phone == 1, "reload is quiet", v)
end)

case("dock introduction: skippable, decline, return and accept", function()
    local w = W.new()
    w.metres = 1.5
    local v = idle(w, 2)
    check(v.stage == "invited" and #w.phone == 0 and v.prompt == "Talk to Dot", "met at the dock, no text", v)
    w:frame(W.USE, nil, 400)
    v = idle(w, 1)
    check(v.dialogue.step == "1/5" and has(v.dialogue.text, "Dot Calloway"), "intro opens", v)
    v = say(w, W.A)
    check(v.dialogue.step == "2/5", "A advances one line", v)
    v = say(w, W.B)
    check(v.dialogue.focus == "accept" and has(v.dialogue.text, "are you in"), "B skips to the offer", v)
    w:frame(W.DOWN, nil, 400)
    v = say(w, W.A)
    check(v.stage == "declined" and has(v.dialogue.text, "Fair enough"), "declined", v)
    v = say(w, W.A)
    check(not v.dialogue and v.phone.rows[1].id == "phone", "closed, phone reply kept", v)
    w.metres = 80; idle(w, 3)
    w.metres = 1.5
    w:frame(W.USE, nil, 400)
    v = idle(w, 1)
    check(v.dialogue.focus == "accept" and not v.dialogue.step, "returning skips straight to the offer", v)
    w:frame(W.A, nil, 400)
    v = idle(w, 2)
    check(v.stage == "active", "accepted on return", v)
end)

case("existing member: progress counts, earlier sales do not", function()
    local w = W.new{club=W.club(12, 300)}
    buyPass(w)
    w.metres = 60
    w:land(W.BLUEGILL, 12, {keep=true})
    w:land(W.BASS, 30, {keep=true})
    sell(w, legal(w))                 -- a sale before the quest exists
    w.metres = 60
    local v = idle(w, 3)
    check(v.stage == "invited" and Q.decode(w.files["quest.txt"]).reason == "member", "member invitation", v)
    check(has(w.phone[1], "fish for us"), "member text")
    w:frame(W.pick("phone"), nil, 400)
    v = idle(w, 1)
    check(v.dialogue.step == "1/3", "short member introduction", v)
    v = accept(w)
    check(v.tracker[1].done and v.tracker[2].done and not v.tracker[3].done, "pass and cooler count", v)
    check(v.stage == "active", "the earlier sale is not a delivery", v)
    sell(w, legal(w))
    v = idle(w, 3)
    check(v.stage == "done", "delivered", v)
end)

case("controller: held A, confirm delay and pick spam take one step", function()
    local w = W.new()
    w.metres = 1.5
    idle(w, 2)
    w:frame({{key="use", down=true}}, nil, 400)
    local v = idle(w, 1)
    check(v.dialogue.step == "1/5", "opened", v)
    for _ = 1, 5 do v = w:frame({{key="accept", down=true}}, nil, 100) end
    check(v.dialogue.step == "2/5", "a held A advances once", v)
    w:frame({{key="accept", down=false}}, nil, 100)
    v = say(w, W.B)
    check(v.dialogue.focus == "accept", "offer", v)
    w:frame(W.A, nil, 50)                      -- within 300 ms of the offer
    v = idle(w, 1, 50)
    check(v.stage == "invited" and v.dialogue.focus == "accept", "early confirm ignored", v)
    v = w:frame({{key="pick", id="accept"}, {key="pick", id="accept"}, {key="pick", id="decline"}}, nil, 400)
    v = idle(w, 2)
    check(v.stage == "active" and Q.decode(w.files["quest.txt"]).stage == "active", "one choice taken", v)
end)

case("wrong owner: paused, nothing progresses, no sale counts", function()
    local w = W.new()
    w.metres = 60
    w:land(W.BLUEGILL, 12)
    idle(w, 3)
    accept(w)
    -- Another lead or slot: the record belongs to jason.
    local files = {}
    for k, v in pairs(w.files) do files[k] = v end
    local other = W.new{owner="acct1.slotA.l1.lucia", files={["quest.txt"]=w.files["quest.txt"]},
        club=W.club(12, 300)}
    buyPass(other)
    other.metres = 60
    other:land(W.BASS, 30, {keep=true})
    sell(other, legal(other))
    local v = idle(other, 3)
    check(v.paused == "This quest belongs to another save" and v.stage == "active", "paused for lucia", v)
    check(Q.decode(other.files["quest.txt"]).stage == "active", "lucia's sale did not complete it")
    -- Unknown owner and a ledger view for a different owner.
    w.owner = nil
    v = idle(w, 1)
    check(has(v.paused, "Save owner unknown"), "unknown owner", v)
    w.owner = "acct1.slotA.l1.jason"
    w.view = other.view
    v = w:questStep()
    check(v.paused == "This quest belongs to another save", "foreign ledger", v)
end)

case("replays: signals, acknowledgements, old snapshots and pre-quest receipts", function()
    local w = W.new()
    w.metres = 60
    -- A landing from another session, a bite and a mission fish do not invite.
    w.signals = {{session="999", seq=1, kind="landing", outcome="landed", mission=false},
        {session="111", seq=1, kind="landing", outcome="bite", mission=false},
        {session="111", seq=2, kind="landing", outcome="landed", mission=true},
        {session="111", seq=3, kind="magazine", closed=true}}
    local v = idle(w, 2)
    check(v.stage == "new", "no invitation from foreign, bite, mission or unverified magazine signals", v)
    -- A replayed sequence number is dropped even when it says landed.
    w.signals = {{session="111", seq=2, kind="landing", outcome="landed", mission=false}}
    v = idle(w, 2)
    check(v.stage == "new", "replay dropped", v)
    w.signals = {{session="111", seq=4, kind="landing", outcome="landed", mission=false}}
    v = idle(w, 2)
    check(v.stage == "invited", "fresh landing invites", v)
    -- A second acknowledgement of the same save changes nothing.
    check(#Q.decode(w.files["quest.txt"]).reason > 0 and #w.quest:saved(1, true) == 0, "stale ack ignored")
    accept(w)
    -- An older snapshot of the ledger (restored club.txt) pauses without regress.
    w:land(W.BLUEGILL, 12)
    idle(w, 1)
    local old = w.view
    grind(w, 10, 20)
    idle(w, 1)
    w.view = {state=shop.decode(shop.encode(old.state), W.cat), owner=old.owner, revision=old.revision, session=old.session}
    v = w:questStep()
    check(v.stage == "active" and has(v.paused, "went back"), "paused, no regress", v)
    w:refresh()
    v = w:questStep()
    check(not v.paused, "resumes on the current ledger", v)
    -- A view with an earlier shop serial, and a locked view carrying a fabricated sale.
    w.metres = 1.5
    buyPass(w)
    local cur = w.view
    w.view = {state=shop.decode(shop.encode(cur.state), W.cat), owner=cur.owner, revision=cur.revision+1,
        session=cur.session}
    w.view.state.serial, w.view.state.receipts = 0, {}
    v = w:questStep()
    check(has(v.paused, "went back"), "serial went back", v)
    local forged = shop.decode(shop.encode(cur.state), W.cat)
    forged.serial = forged.serial+1
    forged.receipts[#forged.receipts+1] = {id="r:111:"..forged.serial, quote="q:x", kind="sell",
        credit=14, debit=0, items={"111:99"}}
    w.view = {state=forged, owner=cur.owner, locked="competing snapshot", revision=cur.revision+1, session=cur.session}
    v = w:questStep(); v = w:questStep()
    check(v.stage == "active" and has(v.paused, "needs review"), "locked ledger never completes", v)
    w:refresh()
end)

case("expiry: pass runs out before the keep, quotes time out at the counter", function()
    local w = W.new{club=W.club(10, 200)}
    w.metres = 60
    idle(w, 3)
    accept(w)
    buyPass(w)
    w.minute = w.minute+shop.TERM+1
    local v = idle(w, 2)
    check(not v.tracker[1].done and has(v.tracker[1].why, "Your pass expired"), "expired pass explained", v)
    w.metres = 60
    local _, kept, why = w:land(W.BASS, 30, {keep=true})
    check(not kept and why == "pass expired", "the shop refuses the keep")
    buyPass(w)
    w.metres = 60
    w:land(W.BASS, 30, {keep=true})
    v = idle(w, 2)
    check(v.tracker[2].done, "renewed and kept", v)
    -- Leave the offer open past the quote lifetime.
    w.metres = 1.5
    w:frame(nil, W.USE, 400)
    w:frame(nil, W.pick("fish:"..legal(w)), 400)
    w:frame(nil, W.pick("sell"), 400)
    w.tick = w.tick+shop.QUOTE_MS+1000
    w:frame(nil, W.pick("confirm"), 400)
    w:frame(nil, W.pick("leave"), 400)
    v = idle(w, 3)
    check(v.stage == "active" and legal(w), "expired quote sold nothing", v)
end)

case("full cooler: shortfall named, existing legal fish count", function()
    local kept = ""
    for _ = 1, 6 do kept = kept.."kept "..W.PICKEREL.." 20 1\n" end
    local w = W.new{club=W.club(10, 200, kept)}
    w.metres = 60
    idle(w, 3)
    accept(w)
    buyPass(w)
    local v = idle(w, 2)
    check(has(v.tracker[2].why, "Cooler full (6/6)"), "full cooler explained", v)
    w.metres = 60
    local _, ok, why = w:land(W.BASS, 30, {keep=true})
    check(not ok and why == "cooler full", "the shop refuses the keep")
    check(desk(w, {"leave"}).info ~= nil, "imported entries are not sellable")
    v = idle(w, 2)
    check(v.stage == "active" and not v.tracker[2].done, "illicit legacy fish never count", v)
end)

case("cancelled and abandoned sales change nothing", function()
    local w = W.new{club=W.club(10, 200)}
    w.metres = 60
    idle(w, 3)
    accept(w)
    buyPass(w)
    w.metres = 60
    w:land(W.BASS, 30, {keep=true})
    local id = legal(w)
    local same = filesUnchangedBy(w, function()
        desk(w, {"fish:"..id, "sell", "cancel", "leave"})
        w:frame(nil, W.USE, 400)
        w:frame(nil, W.pick("fish:"..id), 400)
        w:frame(nil, W.pick("sell"), 400)
        w.metres = 9                                   -- walks away with the offer open
        w:frame(nil, W.pick("confirm"), 400)
        w.metres = 1.5
        w.mission = true                               -- or a mission starts
        w:frame(nil, W.USE, 400)
        w:frame(nil, W.pick("sell"), 400)
        w.mission = false
    end)
    local v = idle(w, 3)
    check(same and v.stage == "active" and legal(w) == id, "no sale, no progress", v)
end)

case("reload and crash boundaries", function()
    -- Crash before the accept save lands: still invited after reload.
    local w = W.new{club=W.club(10, 200)}
    w.metres = 60
    idle(w, 3)
    w:frame(W.pick("phone"), nil, 400); idle(w, 1); say(w, W.B)
    w.questFault = function(e) if has(e.record, " active ") then return "crash" end end
    check(w:frame(W.pick("accept"), nil, 400) == "crash", "crashed")
    w.questFault = nil
    w:reload("222")
    local v = idle(w, 2)
    check(v.stage == "invited" and #w.phone == 1, "re-offered, not re-announced", v)
    -- Written but the answer lost: active after reload.
    w:frame(W.pick("phone"), nil, 400)
    v = idle(w, 1)
    check(v.dialogue.step == "1/3", "a new process starts the introduction again", v)
    v = say(w, W.B)
    check(v.dialogue.focus == "accept", "skippable to the offer", v)
    w.questFault = function(e) if has(e.record, " active ") then return "lost" end end
    check(w:frame(W.pick("accept"), nil, 400) == "crash", "crashed after write")
    w.questFault = nil
    w:reload("333")
    v = idle(w, 2)
    check(v.stage == "active", "accepted survives", v)
    -- Crash after the ledger sale, before the quest saw it.
    buyPass(w)
    w.metres = 60
    w:land(W.BASS, 30, {keep=true})
    sell(w, legal(w))
    w:reload("444")
    v = idle(w, 3)
    check(v.stage == "done" and count(w.notes, "Quest complete") == 1, "completion from the receipt after reload", v)
end)

case("save failures: retry, no unlock until stored, torn and newer records hold", function()
    local w = W.new{club=W.club(10, 200)}
    w.metres = 60
    idle(w, 3)
    w:frame(W.pick("phone"), nil, 400); idle(w, 1); say(w, W.B)
    w.questFault = function() return "fail" end
    w:frame(W.pick("accept"), nil, 400)
    local v = idle(w, 1)
    check(v.stage == "invited" and has(v.dialogue.text, "Couldn't save"), "failed accept shown", v)
    w.questFault = nil
    w:frame(W.pick("accept"), nil, 400)
    v = idle(w, 2)
    check(v.stage == "active", "retry works", v)
    say(w, W.A)
    buyPass(w)
    w.metres = 60
    w:land(W.BASS, 30, {keep=true})
    w.questFault = function(e) if has(e.record, " done ") then return "hang" end end
    sell(w, legal(w))
    local saves = w.saves
    v = idle(w, 10)
    check(w.saves == saves and v.saving and v.stage == "active", "one unanswered save, nothing resent", v)
    w:reload("555")
    w.questFault = function(e) if has(e.record, " done ") then return "fail" end end
    v = idle(w, 10)
    check(v.stage == "active" and count(w.notes, "Quest complete") == 0, "no unlock while unsaved", v)
    w.questFault = nil
    v = idle(w, 30)
    check(v.stage == "done" and count(w.notes, "Quest complete") == 1, "stored, then shown once", v)
    -- Torn and future records hold the quest with no effects.
    for _, rec in ipairs({w.files["quest.txt"]:sub(1, 20), "quest1 9 done x y 1 r:1:1 1\n", "garbage"}) do
        local h = W.new{files={["quest.txt"]=rec}, club=W.club(10, 200)}
        h.metres = 1.5
        local hv = idle(h, 3)
        check(hv.stage == "hold" and has(hv.paused, "needs review") and h.files["quest.txt"] == rec
            and #h.phone == 0 and not hv.prompt, "held: "..rec, hv)
    end
end)

case("missions interrupt and resume; unknown mission blocks", function()
    local w = W.new()
    w.metres = 1.5
    w.mission = nil                     -- unknown
    local v = idle(w, 2)
    check(v.stage == "new" and not v.prompt, "no dock invite while unknown", v)
    w.mission = false
    idle(w, 1)
    w:frame(W.USE, nil, 400)
    say(w, W.A); v = say(w, W.A)
    check(v.dialogue.step == "3/5", "on line 3", v)
    w.mission = true
    v = idle(w, 1)
    check(not v.dialogue and has(v.notice, "after your mission") and not v.prompt, "mission closes it", v)
    w:frame(W.USE, nil, 400)
    v = idle(w, 1)
    check(not v.dialogue, "cannot reopen during a mission", v)
    w.mission = false
    w:frame(W.USE, nil, 400)
    v = idle(w, 1)
    check(v.dialogue.step == "3/5" and has(v.dialogue.text, "Where was I"), "resumes at line 3", v)
    -- Walk away mid-offer, tick gap and clock fault also keep the place.
    v = say(w, W.B)
    w.metres = 20
    v = idle(w, 1)
    check(has(v.notice, "walked away"), "walk away", v)
    w.metres = 1.5
    w:frame(W.USE, nil, 400)
    v = idle(w, 1)
    check(v.dialogue.focus == "accept", "offer kept", v)
    w.tick = w.tick+60000
    v = idle(w, 1)
    check(not v.dialogue, "tick gap closes", v)
    -- A phone invitation waits for the mission to end.
    local m = W.new()
    m.metres, m.mission = 60, true
    m:land(W.BLUEGILL, 12)
    v = idle(m, 3)
    check(v.stage == "invited" and #m.phone == 0, "recorded, not announced, during a mission", v)
    m.phone_open = true; m.mission = false
    idle(m, 3)
    check(#m.phone == 0, "not while the phone is open")
    m.phone_open = false
    idle(m, 3)
    check(#m.phone == 1, "announced after")
    -- Progress during a mission is recorded from the ledger, the tracker is hidden.
    accept(m)
    m.mission = true
    buyPass(m)                           -- refused by the counter during a mission
    v = idle(m, 2)
    check(not v.tracker and v.objectives and not v.objectives[1].done, "hidden, unchanged", v)
end)

case("V02 adapter on the fake UI: focus, held buttons, back and use edge", function()
    local w = W.new()
    w.metres = 1.5
    idle(w, 2)
    local vh = F.new()
    local ui = A.new(vh)
    local function run(n)
        local out = {}
        for _ = 1, n or 1 do
            vh.frame(100)
            local inputs = ui:frame(w.questView)
            for _, i in ipairs(inputs) do out[#out+1] = i end
            w:frame(inputs, nil, 100)
            ui:effects({})
        end
        return out
    end
    vh.padState.right = true             -- held from before: not a press
    run(2)
    check(not w.questView.dialogue, "held use ignored")
    vh.padState.right = false; run(1)
    vh.padState.a = true                  -- A held while the window appears
    vh.padState.right = true; run(1)
    vh.padState.right = false; run(3)
    check(w.questView.dialogue and vh.focusTitle == A.WINDOW, "use opens, window has focus")
    check(w.questView.dialogue.step == "1/5", "held A not taken")
    vh.padState.a = false; run(1)
    vh.padState.a = true; run(1); vh.padState.a = false; run(4)
    check(w.questView.dialogue.step == "2/5", "A press advances")
    vh.padState.b = true; run(1); vh.padState.b = false; run(4)
    check(w.questView.dialogue.focus == "accept", "B skips")
    local drawn = table.concat(vh.drawn, "\n")
    check(has(drawn, "> I'm in") and has(drawn, "Not now"), "choices drawn")
    vh.padState.down = true; run(1); vh.padState.down = false; run(1)
    vh.padState.a = true; run(1); vh.padState.a = false; run(4)
    check(w.questView.stage == "declined", "D-pad down then A declines")
    vh.padState.a = true; run(1); vh.padState.a = false; run(3)
    check(not w.questView.dialogue and vh.focusTitle == nil, "closed, focus returned to the game")
    -- Tracker drawn when active.
    w.files["quest.txt"] = Q.encode({stage="active", owner=w.owner, reason="dock", base=0})
    w:reload()
    run(3)
    check(has(table.concat(vh.drawn, "\n"), "Get a Shore pass"), "tracker drawn")
    -- Record helper: write then read back.
    check(A.save(vh, {record="quest1 x\n"}) and vh.files["quest.txt"] == "quest1 x\n", "save ok")
    vh.failWrite = true
    check(A.save(vh, {record="quest1 y\n"}) == false, "failed write reported")
    ui:effects({{kind="phone", title="Dot Calloway", text="hi"}})
    check(vh.notes[#vh.notes] == "Dot Calloway: hi", "phone message notified")
end)

case("review #31: ghost receipts, stale owner, forged records, session and eviction", function()
    -- 1. A receipt the shop could not have written never completes the quest.
    local w = W.new()
    w.metres = 1
    idle(w, 3)
    accept(w, "dock")
    local real = w.view
    for _, ghost in ipairs({
        {{id="r:ghost:999", kind="sell", quote="x", items={"bogus"}, credit=1, debit=0}},
        {{id="r:111:1", kind="sell", quote="q:ab", items={"111:1"}, credit=10, debit=0}},     -- serial 0
    }) do
        w.view = {state=shop.decode(shop.encode(real.state), W.cat), owner=real.owner,
            revision=real.revision, session=real.session}
        w.view.state.receipts = ghost
        local v = idle(w, 3)
        check(v.stage == "active" and not v.unlock and v.paused, "ghost refused", v)
    end
    w:refresh()
    -- A plausible-looking sale of an entry above the guard, or with a debit, is no delivery.
    grind(w, 10); buyPass(w)
    w:reload("112")                                         -- landings of 111 are now closed
    idle(w, 2)
    local st = w.view.state
    for _, r in ipairs({
        {id="r:112:"..(st.serial+1), quote="q:ab", kind="sell", credit=10, debit=0, items={"999:1"}},
        {id="r:112:"..(st.serial+1), quote="q:ab", kind="sell", credit=10, debit=5, items={"111:1"}},
        {id="r:112:"..(st.serial+1), quote="q:ab", kind="sell", credit=1, debit=0, items={"111:1"}},
        {id="r:112:"..(st.serial+2), quote="q:ab", kind="sell", credit=10, debit=0, items={"111:1"}},  -- gap
    }) do
        local f = shop.decode(shop.encode(st), W.cat)
        f.serial = f.serial+1
        f.receipts[#f.receipts+1] = r
        w.view = {state=f, owner=w.owner, revision=w.view.revision+1, session=w.session}
        local v = idle(w, 3)
        check(v.stage == "active" and Q.decode(w.files["quest.txt"]).stage == "active", "implausible sale ignored", v)
    end
    local f = shop.decode(shop.encode(st), W.cat)
    f.serial = f.serial+1                                   -- a serial with no receipt
    w.view = {state=f, owner=w.owner, revision=w.view.revision+1, session=w.session}
    check(has(idle(w, 1).paused, "receipts need review"), "receipt gap")
    -- 4. A hung completion save, then a restart under a different session, is not trusted.
    w:refresh()
    w.metres = 60
    w:land(W.BLUEGILL, 12, {keep=true})
    local id = legal(w)
    w.questFault = function() return "hang" end
    sell(w, id)
    w.questFault = nil
    w:reload()
    w.session = "other"
    local v = idle(w, 3)
    check(v.stage == "active" and has(v.paused, "another session") and not v.unlock, "session mismatch", v)
    w:reload("222")
    v = idle(w, 3)
    check(v.stage == "done" and v.unlock, "a matching reload completes from the earlier session's receipt", v)
    -- 2. Another save sees nothing of this one.
    local notes = #w.notes
    w.owner = "acct1.slotA.l1.lucia"
    w.metres = 1
    w:frame(W.USE, nil, 400)
    v = idle(w, 2)
    check(has(v.paused, "another save") and not v.unlock and not v.phone and not v.prompt and not v.dialogue
        and not v.objectives and #w.notes == notes, "stale owner content suppressed", v)
    w.owner = "acct1.slotA.l1.jason"
    w.view = {state=w.view.state, owner=w.owner, revision=w.view.revision, session=w.session, readonly="wallet claim pending"}
    v = w:questStep()
    check(has(v.paused, "read-only") and not v.unlock, "read-only ledger not trusted", v)
    w:refresh()
    -- Receipt eviction: 16 later receipts push the delivery out of the window; still done.
    for _ = 1, shop.KEEP_RECEIPTS do
        w.metres = 60
        w:land(W.BLUEGILL, 12, {keep=true})
        sell(w, legal(w))
    end
    local rid = Q.decode(w.files["quest.txt"]).receipt
    for _, r in ipairs(w.view.state.receipts) do check(r.id ~= rid, "evicted") end
    w:reload("333")
    v = idle(w, 3)
    check(v.stage == "done" and v.unlock and not v.paused, "evicted receipt stays proven", v)

    table.remove(w.view.state.receipts, 1)
    v = idle(w, 1)
    check(v.paused and not v.unlock, "truncated receipt window is not eviction", v)
    local rec = Q.decode(w.files["quest.txt"])
    rec.receipt = rid:gsub("^r:[^:]+:", "r:ghost:")
    w.files["quest.txt"] = Q.encode(rec)
    w:reload()
    v = idle(w, 1)
    check(v.paused and not v.unlock, "evicted receipt must name a known session", v)

    -- 3. Forged and inconsistent completed records.
    local function record(r)
        local f = W.new()
        f.files["quest.txt"] = Q.encode(r)
        f:reload()
        return f, idle(f, 3)
    end
    local f
    f, v = record{stage="done", owner="acct1.slotA.l1.jason", reason="bogus", base=0, receipt="x"}
    check(v.stage == "hold" and not v.unlock, "bad reason and receipt held", v)
    f, v = record{stage="invited", owner="acct1.slotA.l1.jason", reason="bogus", base=0}
    check(v.stage == "hold", "unknown reason held", v)
    f, v = record{stage="done", owner="acct1.slotA.l1.jason", reason="dock", base=3, receipt="r:111:2"}
    check(v.stage == "hold", "receipt before the baseline held", v)
    f, v = record{stage="done", owner="acct1.slotA.l1.jason", reason="dock", base=0, receipt="r:111:4"}
    check(v.stage == "done" and not v.unlock and has(v.paused, "went back"), "receipt ahead of the ledger", v)
    grind(f, 10); buyPass(f)
    f.files["quest.txt"] = Q.encode{stage="done", owner=f.owner, reason="dock", base=0,
        receipt=f.view.state.receipts[1].id}
    f:reload(); v = idle(f, 3)
    check(not v.unlock and has(v.paused, "needs review"), "a pass receipt is not a delivery", v)
    -- Rewind across a restart: restore the files from before the sale.
    local g = W.new()
    g.metres = 60
    idle(g, 1); g:land(W.BLUEGILL, 12); idle(g, 3); accept(g)
    grind(g, 10); buyPass(g)
    g.metres = 60
    g:land(W.BASS, 30, {keep=true})
    local saved = {[L.CLUB]=g.files[L.CLUB], [L.ANCHOR]=g.files[L.ANCHOR]}
    sell(g, legal(g)); v = idle(g, 3)
    check(v.stage == "done", "done before the rewind", v)
    g.files[L.CLUB], g.files[L.ANCHOR] = saved[L.CLUB], saved[L.ANCHOR]
    g:reload("444"); v = idle(g, 3)
    check(v.stage == "done" and not v.unlock and has(v.paused, "went back"), "rewind pauses after restart", v)
end)

case("random play never progresses without a real receipt and never writes the ledger", function()
    local completions, sales = 0, 0
    for seed = 1, 30 do
        math.randomseed(seed)
        local w = W.new{club=W.club(10, 200)}
        local keys = {"up", "down", "accept", "back", "use"}
        local picks = {"accept", "decline", "next", "skip", "phone", "back", "close", "x"}
        local sold = false
        for _ = 1, 250 do
            local r = math.random()
            local inputs = {}
            for _ = 1, math.random(0, 3) do
                if math.random() < 0.3 then inputs[#inputs+1] = {key="pick", id=picks[math.random(#picks)]}
                else inputs[#inputs+1] = {key=keys[math.random(#keys)], down=math.random() < 0.6} end
            end
            if r < 0.05 then w.mission = ({true, false, nil})[math.random(3)]
            elseif r < 0.10 then w.metres = math.random() < 0.5 and 1.5 or 40
            elseif r < 0.12 then w.phone_open = not w.phone_open
            elseif r < 0.14 then w.owner = math.random() < 0.8 and "acct1.slotA.l1.jason" or nil
            elseif r < 0.16 then w.signals = {{session=w.session, seq=math.random(1, 5), kind="landing",
                outcome="landed", mission=false}}
            elseif r < 0.18 then w.tick = w.tick - math.random(0, 500)
            elseif r < 0.20 then w.questFault = ({function() return "fail" end, nil})[math.random(2)]
            elseif r < 0.22 and w.owner then w.mission = false; w.metres = 40; w:land(W.BASS, 30, {keep=math.random() < 0.5})
            elseif r < 0.24 and w.owner and w.mission == false then buyPass(w)
            elseif r < 0.26 and w.owner and w.mission == false and legal(w) then
                local before = #w.view.state.receipts
                sell(w, legal(w))
                if #w.view.state.receipts > before then sold = true; sales = sales+1 end
            elseif r < 0.27 then w:reload(tostring(300+math.random(1, 9999))) end
            local club = w.files[L.CLUB]
            local ok, v = pcall(w.frame, w, inputs, nil, math.random(0, 600))
            check(ok, "no throw: "..tostring(v))
            check(w.files[L.CLUB] == club, "the quest never writes the ledger")
            if v ~= "crash" and v.stage == "done" then
                check(sold, "done only after a real sale receipt", v)
            end
        end
        w.owner, w.mission, w.questFault, w.metres, w.phone_open = "acct1.slotA.l1.jason", false, nil, 40, false
        w:refresh()
        local v = idle(w, 5)
        if v.stage == "done" then completions = completions+1 end
        check(count(w.notes, "Quest complete") <= 1, "unlock shown at most once")
        check(#w.phone <= 1, "invitation at most once")
    end
    io.write(("    30 seeds: %d supplier sales, %d completions\n"):format(sales, completions))
    check(completions > 0, "random play reaches completion")
end)

-- Test outputs stay in memory: no file in the repository or game folder is written.
io.write(passed, " QUEST01 cases passed\n")
