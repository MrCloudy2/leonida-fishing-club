-- E01c test sandbox. A temporary Club folder on disk, the merged modules loaded read-only from
-- the checkout, and injected evidence. Everything injected here is synthetic and labelled so:
-- a made-up owner, area, counter position and stow evidence. No game, save, wallet or service.
local here = (debug.getinfo(1, "S").source:match("^@(.*[/\\])") or "./")
local KS = dofile(here.."keepsale.lua")
local W = {KS=KS}

W.BLUEGILL, W.BASS, W.PICKEREL = "7EFE132328B8A025", "763AEC56FEF02612", "04739EA95782A9C9"
W.OWNER, W.OTHER = "synthetic-slot.jason", "synthetic-slot.lucia"
W.COUNTER = {x=100.0, y=-50.0, z=2.0}   -- made up, not a place in the game
W.MINUTE = 3000000

-- A fresh folder under the caller's temporary base (test.sh makes and removes the base).
local made = 0
function W.tempdir(base)
    assert(base, "temporary base folder")
    made = made+1
    local dir = base.."/club"..made
    assert(os.execute("mkdir '"..dir.."'"))
    return dir
end

local function rawfiles(dir)
    return {
        read=function(name)
            local f = io.open(dir.."/"..name, "rb")
            if not f then return nil end
            local t = f:read("a"); f:close(); return t
        end,
        write=function(name, text)
            local tmp = dir.."/"..name..".tmp"
            local f = assert(io.open(tmp, "wb")); f:write(text); f:close()
            assert(os.rename(tmp, dir.."/"..name))
        end,
        remove=function(name) os.remove(dir.."/"..name) end,
    }
end

-- world = {dir, session, owner, mission, area, stows, ms, minute, fault}
function W.new(opts)
    opts = opts or {}
    local mods, cat = KS.modules(opts.root or ".")
    local w = {dir=opts.dir or W.tempdir(opts.base), mods=mods, cat=cat, session=opts.session or "4242",
        owner=W.OWNER, mission=false, area=true, areas={}, stows={}, ms=0, minute=W.MINUTE, writes=0}
    w.files = rawfiles(w.dir)
    local disk = mods.ledger.files(w.dir)
    -- Storage with injected faults: "fail" before writing, "torn" half a file, "lost" after.
    w.storage = {
        read=disk.read,
        replace=function(name, text)
            w.writes = w.writes+1
            local f = w.fault and w.fault(name, text)
            if f == "fail" then error("injected write failure "..name) end
            if f == "torn" then w.files.write(name, text:sub(1, #text//2)) error("injected torn write") end
            disk.replace(name, text)
            if f == "lost" then error("injected lost acknowledgement") end
            return true
        end,
    }
    w.evidence = {
        identity=function() return w.owner and {owner=w.owner, verified=true} or nil end,
        mission=function() if w.mission == "unknown" then return nil end return w.mission end,
        area=function(seq)
            local a = w.areas[seq]
            if a == nil then a = w.area end
            if a == "unknown" then return nil end
            return {session=w.session, landing=seq, permitted=a}
        end,
        -- Synthetic stow evidence, set only by a test that says so. Never derived from a log.
        stow=function(seq) return w.stows[seq] end,
    }
    return w
end

function W.stowed(w, seq, key, oz)
    w.stows[seq] = {verified=true, synthetic=true, session=w.session, landing=seq, key=key, oz=oz}
end

-- A synthetic club.txt as main.lua writes it, imported once into the ledger.
function W.seed(w, total, pending, extra, claim)
    local text = ("v1 %s 0 %d %d 1 0 - 0\nNone yet\n%s\nserial %d\ncup 0 0 0 0 0\n%s"):format(
        w.session, total, pending, claim or "idle", claim and 1 or 0, extra or "")
    w.files.write("club.txt", text)
    local v, why = w.mods.ledger.import(w.storage, w.cat, {owner=w.owner, session=w.session, verified=true})
    assert(v and not v.locked, "import failed: "..tostring(why or (v and v.locked)))
    return v
end

function W.adapter(w, gen, baseline)
    return KS.new{modules=w.mods, storage=w.storage, catalogue=w.cat, session=w.session, generation=gen or "g1",
        now=function() return w.ms end, minute=function() return w.minute end,
        evidence=w.evidence, counterAt=W.COUNTER, baseline=baseline}
end

-- Counter host frame, standing 1.5 m from the made-up counter.
function W.host(w, extra)
    local h = {tick=w.ms, eligible=true,
        position={x=W.COUNTER.x+1.5, y=W.COUNTER.y, z=W.COUNTER.z, verified=true}}
    for k, v in pairs(extra or {}) do h[k] = v end
    return h
end

-- Opens the counter and activates rows by id, advancing time past the confirm delay.
function W.counter(w, a, ids)
    local view = a:counter(W.host(w), {{key="use", down=true}, {key="use", down=false}})
    if view.screen == "result" then view = a:counter(W.host(w), {{key="pick", id="continue"}}) end
    for _, id in ipairs(ids) do
        w.ms = w.ms+400
        view = a:counter(W.host(w), {{key="pick", id=id}})
    end
    return view
end

-- The ledger's balance and cooler ids read straight from club.txt, for conservation checks.
function W.ledger(w)
    local v = w.mods.ledger.load(w.storage, w.cat, {owner=w.owner, session=w.session, verified=true})
    return v
end

return W
