-- E01c: E01b replay rows as stow evidence candidates. Pure Lua 5.4.
-- A row is a candidate only for a stow-signal verdict. No candidate is verified: synthetic rows
-- are test fixtures, and a live row still needs the positive control named by bridge.py
-- ("E01C missing" lines). ledger.keep refuses anything without verified=true.
local B = {}

function B.parse(text)
    local rows = {}
    for line in text:gmatch("[^\n]+") do
        if line:match("^E01C screen ") then
            local r = {}
            for k, v in line:gmatch("(%w+)=(%S+)") do r[k] = v end
            rows[#rows+1] = r
        end
    end
    return rows
end

function B.missing(text)
    local out = {}
    for line in text:gmatch("[^\n]+") do
        local what = line:match("^E01C missing (.+)$")
        if what then out[#out+1] = what end
    end
    return out
end

-- want = {session=, landing=, key=, oz=} for the landing the adapter asks about.
function B.stow(r, want)
    if type(r) ~= "table" or r.verdict ~= "stow-signal" then return nil end
    return {verified=false, candidate=true, origin=r.origin,
        reason=r.origin == "synthetic" and "synthetic fixture" or "no live positive control yet",
        session=want.session, landing=want.landing, key=want.key, oz=want.oz}
end

return B
