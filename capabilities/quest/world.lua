-- QUEST01 synthetic world for tests and the demo. Real shop.lua, ledger.lua (E02b) and
-- counter.lua (E02c), loaded read-only, over in-memory files. Landings go through ledger.save
-- the way main.lua records them, keeps through ledger.keep with stow evidence, and sales through
-- the counter and ledger.confirm, as the E02f commit path does. No game, file or wallet.
-- Positions, owners and sessions are made up.
local root = (debug.getinfo(1, "S").source:match("^@(.*[/\\])") or "./").."../../"
local L = dofile(root.."capabilities/shop/ledger/ledger.lua")
local shop = L.shop
local counter = dofile(root.."capabilities/counter/counter.lua")
local Q = dofile(root.."capabilities/quest/quest.lua")

local W = {L=L, shop=shop, counter=counter, Q=Q}
local function read(path) local f = assert(io.open(root..path)); local t = f:read("a"); f:close(); return t end
W.cat = assert(shop.parse_catalogue(read("Club/species.txt"), read("Club/guide.txt")))
W.BLUEGILL, W.BASS, W.PICKEREL = "7EFE132328B8A025", "763AEC56FEF02612", "04739EA95782A9C9"
W.DOCK = {x=100.0, y=-50.0, z=2.0}   -- not a game position
W.MINUTE = 3000000
W.HEADER = "^v1 (%d+) (%d+) (%d+) (%d+) ([1-3]) (%d+) (%S+) (%d+)$"

-- A fresh v1 club.txt for a new profile (session 111), or with extra lines.
function W.club(total, pending, extra)
    return ("v1 111 %d %d %d 1 0 - 0\n-\nidle\nserial 0\nmember 0 0 0 0 -\ncapacity 6\n%s"):format(
        total or 0, total or 0, pending or 0, extra or "")
end

-- opts: {owner=, club=<club.txt>, files=<existing files table>, fault=fn(name, text)}
function W.new(opts)
    opts = opts or {}
    local w = setmetatable({files=opts.files or {}, owner=opts.owner or "acct1.slotA.l1.jason",
        session=opts.session or "111", tick=100000, minute=W.MINUTE, mission=false, metres=1.5,
        phone_open=false, signals={}, seq=0, notes={}, phone={}, fault=nil, questFault=nil}, {__index=W})
    w.store = {
        read=function(name) return w.files[name] end,
        replace=function(name, text)
            local f = w.fault and w.fault(name, text)
            if f == "fail" then return nil, "io" end
            if f == "torn" then w.files[name] = text:sub(1, #text//2); error("torn") end
            w.files[name] = text
            if f == "lost" then error("lost acknowledgement") end
            return true
        end,
    }
    if not w.files[L.ANCHOR] then
        w.files[L.CLUB] = w.files[L.CLUB] or opts.club or W.club()
        assert(L.import(w.store, W.cat, w:identity()))
    end
    w:reload()
    return w
end

function W:identity() return {owner=self.owner, session=self.session, verified=true} end

-- Reads the ledger as the Club would after any write. A refusal leaves the view nil.
function W:refresh()
    self.view = L.load(self.store, W.cat, self:identity())
    return self.view
end

-- A new process: new session, fresh quest from the stored record, fresh counter.
function W:reload(session)
    if session then self.session = session end
    self:refresh()
    self.quest = Q.new{shop=shop, catalogue=W.cat, record=self.files["quest.txt"]}
    self.desk = counter.new{shop=shop, catalogue=W.cat, counter=W.DOCK}
    self.seq = 0
end

function W:position()
    return {x=W.DOCK.x+self.metres, y=W.DOCK.y, z=W.DOCK.z, verified=true}
end

-- One landing recorded by main.lua: journal position, landings and credit move forward.
-- keep=true then stows it through ledger.keep. Returns the bridge signal and the keep result.
function W:land(key, oz, opts)
    opts = opts or {}
    local v = assert(self:refresh())
    local lines = {}
    for i, l in ipairs(v.club) do lines[i] = l end
    local f = {lines[1]:match(W.HEADER)}
    f[2] = tostring(tonumber(f[2])+1)
    f[3] = tostring(tonumber(f[3])+1)
    f[4] = tostring(tonumber(f[4])+(opts.credit or 10))
    lines[1] = "v1 "..table.concat(f, " ")
    assert(L.save(self.store, W.cat, v, lines))
    local landing = tonumber(f[2])
    self.seq = self.seq+1
    local sig = {session=self.session, seq=self.seq, kind="landing", outcome="landed", mission=false}
    self.signals[#self.signals+1] = sig
    local kept, why
    if opts.keep then
        v = assert(self:refresh())
        local catch = {session=self.session, landing=landing, key=key, oz=oz}
        local ctx = {owner=self.owner, session=self.session, minute=self.minute,
            area={session=self.session, landing=landing, permitted=true}}
        kept, why = L.keep(self.store, W.cat, v, catch, ctx,
            {verified=true, session=self.session, landing=landing, key=key, oz=oz})
    end
    self:refresh()
    return sig, kept, why
end

-- The counter host, after E02f: re-check, then ledger.confirm on the original quote.
function W:commit(e)
    local v = self:refresh()
    if not v or v.locked or v.readonly or shop.encode(v.state) ~= e.base or self.mission ~= false then
        return nil
    end
    local at = self:position()
    local ctx = {owner=self.owner, session=self.session, tick=self.tick, minute=self.minute, channel="shop",
        proximity={supplier=shop.supplier.id, session=self.session, tick=self.tick,
            metres=math.abs(at.x-W.DOCK.x), verified=true}}
    local n, why = L.confirm(self.store, W.cat, v, e.quote, ctx)
    self.lastConfirm = why
    self:refresh()
    if n and shop.encode(n.state) == shop.encode(e.state) then return n.state end
end

function W:counterEnv()
    local v = self.view
    return {tick=self.tick, minute=self.minute, owner=self.owner, session=self.session,
        state=v and not v.locked and v.state or nil, position=self:position(), mission=self.mission,
        eligible=true}
end

-- Steps the real counter once. noAck drops the acknowledgement (a lost answer).
function W:counterStep(inputs, noAck)
    local view, effects = self.desk:step(self:counterEnv(), inputs or {})
    for _, e in ipairs(effects) do
        if e.kind == "commit" then
            local stored = self:commit(e)
            if not noAck then self.desk:acknowledge(e.token, stored) end
        end
    end
    self.deskView = view
    return view
end

function W:questEnv()
    local v = self.view
    return {tick=self.tick, minute=self.minute, owner=self.owner, session=self.session, ledger=v,
        mission=self.mission, at_dock=self.metres <= 4, phone_open=self.phone_open, signals=self.signals}
end

-- Saves the quest record like the host would: write, read back, acknowledge.
function W:questSave(e)
    local f = self.questFault and self.questFault(e)
    self.saves = (self.saves or 0)+1
    if f == "crash" then return "crash" end
    if f == "hang" then return {} end   -- the host never answers
    if f == "fail" then return self.quest:saved(e.token, false) end
    self.files["quest.txt"] = e.record
    if f == "lost" then return "crash" end
    return self.quest:saved(e.token, self.files["quest.txt"] == e.record)
end

function W:questEffects(effects)
    for _, e in ipairs(effects) do
        if e.kind == "save" then
            local r = self:questSave(e)
            if r == "crash" then return "crash" end
            if self:questEffects(r) == "crash" then return "crash" end
        elseif e.kind == "phone" then self.phone[#self.phone+1] = e.text
        elseif e.kind == "notify" then self.notes[#self.notes+1] = e.text end
    end
end

-- One quest frame. Effects are handled at once. Returns the view (or "crash" on an injected crash).
function W:questStep(inputs)
    local view, effects = self.quest:step(self:questEnv(), inputs or {})
    self.signals = {}
    if self:questEffects(effects) == "crash" then return "crash" end
    self.questView = view
    return view
end

-- Advance time and run both controllers once.
function W:frame(questInputs, counterInputs, ms)
    self.tick = self.tick+(ms or 100)
    self:counterStep(counterInputs)
    return self:questStep(questInputs)
end

W.A = {{key="accept", down=true}, {key="accept", down=false}}
W.B = {{key="back", down=true}, {key="back", down=false}}
W.USE = {{key="use", down=true}, {key="use", down=false}}
W.DOWN = {{key="down", down=true}, {key="down", down=false}}
function W.pick(id) return {{key="pick", id=id}} end

return W
