-- E01d: replay verdicts into the E01c reservation (keepsale.lua). Pure Lua 5.4.
-- rows: bridge.py lines parsed by integration/evidence.lua, for one log of this process session.
--   release      -> the authority's final CANCEL release for that landing (the fish went back)
--   mission      -> mission evidence for that landing only: native stays vanilla, the phone refuses
--   stow-signal  -> diagnostic only. A mission Keep never grants a free-roam keep and is never stow evidence
--   unknown      -> nothing; the offer lapses as usual
local C = {}

-- Per landing: what the replay saw. Rows from a segment that is not intact are ignored, except a release,
-- which is the vanilla path and only ever makes a landing final.
function C.observations(rows)
    local obs = {}
    for _, r in ipairs(rows) do
        local seq = math.tointeger(tonumber(r.landing))
        if seq then
            local o = obs[seq] or {}
            if r.verdict == "release" then o.release = true end
            if r.intact == "1" and r.mission == "evidence" then o.mission = true end
            if r.verdict == "stow-signal" then o.diagnostic = "mission-keep" end
            obs[seq] = o
        end
    end
    return obs
end

-- Wraps the host's evidence: mission evidence can only add a mission, never remove one; stow comes from the
-- host alone and never from a replay row.
function C.evidence(base, obs)
    return {
        identity = base.identity, area = base.area, stow = base.stow,
        mission = function(seq)
            if seq and obs[seq] and obs[seq].mission then return true end
            return base.mission(seq)
        end,
    }
end

-- Applies releases through the adapter's native transport. Returns the acknowledgements, by landing.
local nonce = 0
function C.apply(a, obs)
    local acks = {}
    for seq, o in pairs(obs) do
        if o.release then
            nonce = nonce + 1
            local line = a.K.encodeRequest("CANCEL", a.session, seq, 1, "0.0", 1000000 + nonce, "release")
            acks[seq] = a:request(line)
        end
    end
    return acks
end

return C
