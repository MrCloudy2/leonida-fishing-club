-- S02, standalone ViceMenu diagnostic. Never infer a slot from an entity.
local seed = assert(math.tointeger(tonumber(vh.read_file("seed.txt"))))
local function alias(value)
    if not value or value == 0 then return "?" end
    -- Local equality labels only. Never print the source value or seed.
    local h = seed
    for i=1,8 do
        h = (h ~ (value & 255)) * 1099511628211
        value = value >> 8
    end
    return string.format("%08x", (h ~ (h >> 32)) & 0xffffffff)
end

local n = vh.native
local function sample()
    if n("DLC::GET_IS_LOADING_SCREEN_ACTIVE") then return "unknown loading" end
    if n("STREAMING::IS_PLAYER_SWITCH_IN_PROGRESS") then return "unknown switching" end
    if not n("CAM::IS_SCREEN_FADED_IN") then return "unknown fade" end
    local index = n("PLAYER::GET_PLAYER_INDEX")
    if not index or not n("PLAYER::IS_PLAYER_PLAYING", index) then return "unknown inactive" end
    local ped = n("PLAYER::PLAYER_PED_ID")
    if not ped then return "unknown ped" end
    local lead = n("PLAYER::VI_GET_PLAYER_CHARACTER_HASH", index)
    local persistent = n("PERSCHAR::VI_GET_PERSCHAR_CHARACTER_HASH", ped)
    local inventory = n("INVENTORY::_INVENTORY_GET_INVENTORY_ID_FROM_PED", ped)
    local model = vh.model_key(ped)
    local owners = {[0xc0000003]="J", [0xc0000002]="L"}
    local fileMatch = inventory and owners[inventory & 0xffffffff] or "-"
    return table.concat({"candidate",alias(lead),alias(persistent),alias(inventory),alias(model),fileMatch}," ")
end

local nextPoll, last, published, previous = 0, nil, 0, nil
vh.log("S02 start")
vh.on_frame(function()
    local now = vh.ticks()
    if now < nextPoll then return end
    nextPoll = now + 250
    if last and now-last > 1000 then
        vh.log("S02 unknown gap")
        previous = nil
    end
    last = now
    local ok, state = pcall(sample)
    if not ok then state = "unknown unavailable" end
    if state ~= previous or now-published >= 2000 then
        vh.log("S02 "..state)
        previous, published = state, now
    end
end)
