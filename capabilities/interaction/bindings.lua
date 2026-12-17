-- N02 · Input profiles. Turns raw pad, key, mouse and game-control readings into the logical
-- focus/browse/talk/cancel sample the core expects. Profiles are data so players can remap them.
-- A remap that could hijack the pause menu, ViceMenu, the phone or the plugin reload key is
-- refused and the default profile is kept.
local B = {}

B.PAD_BUTTONS = {a = true, b = true, x = true, y = true, lb = true, rb = true, up = true, down = true,
    left = true, right = true, ls = true, rs = true, start = true, back = true}
B.PAD_AXES = {lt = true, rt = true}
-- ViceHook 0.13 vh.block_input("pad") masks exactly these (src/input.cpp kPadNav).
B.BLOCKABLE_PAD = {up = true, down = true, left = true, right = true, a = true, b = true}
-- Start pauses, Back opens the map, RB + D-pad Right is ViceMenu's pad chord, RT fires or
-- accelerates and D-pad Up opens the phone. None of them may be bound.
B.RESERVED_PAD = {start = true, back = true, rb = true, rt = true, up = true}
-- ViceMenu (END on this profile, F4 by default), plugin reload, pause, VIctory/larp/VODKA keys,
-- keyboard Up opens the stock phone.
B.RESERVED_KEYS = {END = true, F4 = true, INSERT = true, ESCAPE = true, UP = true, TAB = true}
for i = 1, 12 do B.RESERVED_KEYS["F" .. i] = true end
-- Held anywhere, these mean another menu is taking over.
B.CONFLICT_PAD = {"start", "back", "rb"}
B.CONFLICT_KEYS = {"END", "F4", "ESCAPE", "INSERT", "F10"}

B.GLYPH = {a = "A / Cross", b = "B / Circle", x = "X / Square", y = "Y / Triangle", lb = "LB / L1",
    left = "D-pad Left", right = "D-pad Right", down = "D-pad Down", lt = "LT / L2", ls = "L3", rs = "R3"}

-- Owner hypothesis: hold LT/L2 unarmed facing the clerk. D-pad Right (browse) and Left (talk) are
-- the mappings verified at Key Lento in E02h and QUEST02, and are blocked while options are
-- visible. Y/Triangle to browse is the owner's other hypothesis, but 0.13 cannot block Y, so it
-- reaches the game (vehicle entry and other context actions). It is a trial-only opt-in: B.TRIAL_Y.
B.TRIAL_Y = {browse = {{pad = "right"}, {pad = "y"}}}
B.PROFILES = {
    pad = {name = "pad", device = "pad",
        focus = {pad = "lt", press = 0.6, release = 0.35},
        browse = {{pad = "right"}},
        talk = {{pad = "left"}},
        cancel = {{pad = "b"}}},
    keyboard = {name = "keyboard", device = "keyboard",
        focus = {mouse = "right"},
        browse = {{key = "RIGHT"}},
        talk = {{key = "LEFT"}},
        cancel = {{key = "BACK"}}},
}

local ACTIONS = {"browse", "talk", "cancel"}
-- Key names ViceHook 0.13 accepts (menu/settings.h vkFromName at 253970c).
local NAMED = {
    RETURN=13, ENTER=13, ESCAPE=27, SPACE=32, TAB=9, BACK=8, INSERT=45, DELETE=46,
    HOME=36, END=35, PRIOR=33, PAGEUP=33, NEXT=34, PAGEDOWN=34, UP=38, DOWN=40,
    LEFT=37, RIGHT=39, MULTIPLY=106, ADD=107, SUBTRACT=109, DIVIDE=111, DECIMAL=110,
}
-- Compare virtual keys so aliases cannot bypass reservations or bind two actions.
local function vk(k)
    if type(k) ~= "string" then return end
    if NAMED[k] then return NAMED[k] end
    if k:match("^[A-Z0-9]$") then return k:byte() end
    if k:match("^NUMPAD%d$") then return 96 + tonumber(k:sub(-1)) end
    local f = tonumber(k:match("^F(%d%d?)$"))
    if f and f >= 1 and f <= 24 then return 111 + f end
    local h = tonumber(k:match("^0x(%x%x?)$") or "", 16)
    if h and h > 0 and h < 255 then return h end
end
function B.keyName(k) return vk(k) ~= nil end
local reserved = {[1]=true, [2]=true, [4]=true} -- mouse buttons
for name in pairs(B.RESERVED_KEYS) do reserved[vk(name)] = true end

local function sourceKey(src)
    if src.pad then return "pad:" .. src.pad end
    if src.key then return "key:" .. vk(src.key) end
    if src.mouse then return "mouse:" .. src.mouse end
    if src.control then return ("control:%d:%x"):format(src.index or 0, src.control) end
end

local function checkSource(device, src, focus)
    if type(src) ~= "table" then return "binding is not a table" end
    local n = (src.pad and 1 or 0) + (src.key and 1 or 0) + (src.mouse and 1 or 0) + (src.control and 1 or 0)
    if n ~= 1 then return "binding needs exactly one source" end
    if src.pad ~= nil then
        if device ~= "pad" then return "pad binding in a keyboard profile" end
        if not (B.PAD_BUTTONS[src.pad] or B.PAD_AXES[src.pad]) then return "unknown pad input " .. tostring(src.pad) end
        if B.RESERVED_PAD[src.pad] then return "reserved pad input " .. src.pad end
        if B.PAD_AXES[src.pad] and not focus then return "triggers only hold focus" end
    elseif src.key ~= nil then
        if device ~= "keyboard" then return "key binding in a pad profile" end
        if not B.keyName(src.key) then return "unknown key name " .. tostring(src.key) end
        if reserved[vk(src.key)] then return "reserved key " .. src.key end
    elseif src.mouse ~= nil then
        if device ~= "keyboard" then return "mouse binding in a pad profile" end
        if src.mouse ~= "right" and src.mouse ~= "middle" then return "mouse left is reserved" end
        if not focus then return "mouse only holds focus" end
    else
        -- A game control action read through PAD::IS_CONTROL_PRESSED follows in-game remapping.
        if math.type(src.control) ~= "integer" or src.control <= 0 or src.control > 0xffffffff then
            return "bad control hash"
        end
        if src.index ~= nil and src.index ~= 0 and src.index ~= 2 then return "control index is 0 or 2" end
        if not focus then return "game controls only hold focus" end
    end
    if focus and src.press ~= nil then
        local p, r = src.press, src.release
        if type(p) ~= "number" or type(r) ~= "number" or not (r > 0.05 and r < p and p < 0.95) then
            return "trigger thresholds need 0.05 < release < press < 0.95"
        end
    end
end

function B.validate(profile)
    if type(profile) ~= "table" then return false, "no profile" end
    local device = profile.device
    if device ~= "pad" and device ~= "keyboard" then return false, "device is pad or keyboard" end
    local why = checkSource(device, profile.focus, true)
    if why then return false, "focus: " .. why end
    local seen = {[sourceKey(profile.focus)] = "focus"}
    for _, a in ipairs(ACTIONS) do
        local list = profile[a]
        if type(list) ~= "table" or #list == 0 or #list > 3 then return false, a .. ": one to three bindings" end
        for _, src in ipairs(list) do
            why = checkSource(device, src, false)
            if why then return false, a .. ": " .. why end
            local k = sourceKey(src)
            if seen[k] then return false, a .. ": shares " .. k .. " with " .. seen[k] end
            seen[k] = a
        end
    end
    return true
end

local function copy(t)
    if type(t) ~= "table" then return t end
    local o = {}
    for k, v in pairs(t) do o[k] = copy(v) end
    return o
end

-- Overrides replace whole actions: {talk={{pad="x"}}}. An invalid result falls back to the base.
function B.remap(base, overrides)
    local p = copy(base)
    for k, v in pairs(type(overrides) == "table" and overrides or {}) do
        if k == "focus" or k == "browse" or k == "talk" or k == "cancel" then p[k] = copy(v) end
    end
    p.name = (base.name or "profile") .. "+remap"
    local ok, why = B.validate(p)
    if ok then return p end
    return copy(base), why
end

-- raw = {pad=<vh.pad() or nil>, key=fn(name)->bool, mouse=<vh.mouse() or nil>, control=fn(index,hash)->bool|nil}
function B.reader(profile)
    local r = {profile = profile, focused = false}
    local function read(src, raw)
        if src.pad then
            local v = raw.pad and raw.pad[src.pad]
            if B.PAD_AXES[src.pad] then return type(v) == "number" and v or 0 end
            return v == true
        elseif src.key then return raw.key and raw.key(src.key) == true
        elseif src.mouse then return raw.mouse ~= nil and raw.mouse[src.mouse] == true
        else return raw.control and raw.control(src.index or 0, src.control) == true end
    end
    function r.present(raw)
        if profile.device == "pad" then return type(raw.pad) == "table" end
        return raw.mouse ~= nil or profile.focus.mouse == nil
    end
    function r.read(raw)
        local out = {}
        local f = profile.focus
        local v = read(f, raw)
        if type(v) == "number" then
            -- Trigger hysteresis: press above one threshold, release below a lower one.
            local press, release = f.press or 0.6, f.release or 0.35
            if r.focused then r.focused = v >= release else r.focused = v >= press end
            out.focusValue = v
        else
            r.focused = v
        end
        out.focus = r.focused
        for _, a in ipairs(ACTIONS) do
            for _, src in ipairs(profile[a]) do if read(src, raw) then out[a] = true end end
        end
        if raw.pad then for _, b in ipairs(B.CONFLICT_PAD) do if raw.pad[b] then out.conflict = true end end end
        if raw.key then for _, k in ipairs(B.CONFLICT_KEYS) do if raw.key(k) then out.conflict = true end end end
        return out
    end
    -- What the adapter blocks while options are visible: the whole pad navigation mask, and
    -- every bound key by name. Unblockable pad inputs are listed so the view can warn.
    function r.blocks()
        local keys, leaks = {}, {}
        for _, a in ipairs(ACTIONS) do
            for _, src in ipairs(profile[a]) do
                if src.key then keys[#keys + 1] = src.key end
                if src.pad and not B.BLOCKABLE_PAD[src.pad] then leaks[#leaks + 1] = src.pad end
            end
        end
        return {pad = profile.device == "pad", keys = keys, leaks = leaks}
    end
    function r.label(action)
        if action == "focus" then
            local f = profile.focus
            return f.pad and B.GLYPH[f.pad] or f.key or (f.mouse and "Right mouse") or "Focus"
        end
        local names = {}
        for _, src in ipairs(profile[action] or {}) do
            names[#names + 1] = src.pad and (B.GLYPH[src.pad] or src.pad) or src.key
        end
        return table.concat(names, " or ")
    end
    return r
end

return B
