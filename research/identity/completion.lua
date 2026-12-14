-- Optional S04 diagnostic on a disposable profile. No command or mutation natives.
local poll, published, last, previous = 0, 0, nil, nil
local n = vh.native
local function status(op)
    local ok, value = pcall(n, "MISC::_GET_STATUS_OF_SAVEGAME_OPERATION", op)
    if not ok or not value then return "?" end
    return value == 1 and "busy" or "other"
end

local function sample()
    if n("DLC::GET_IS_LOADING_SCREEN_ACTIVE") then return "loading" end
    if not n("CAM::IS_SCREEN_FADED_IN") then return "fade" end
    local player = n("PLAYER::GET_PLAYER_INDEX")
    if not player or not n("PLAYER::IS_PLAYER_PLAYING", player) then return "inactive" end
    local ped = n("PLAYER::PLAYER_PED_ID")
    if not ped then return "inactive" end
    return "playing"
end

vh.log("S04 start")
vh.on_frame(function()
    local now = vh.ticks()
    if now < poll then return end
    poll = now + 250
    if last and now-last > 1000 then
        vh.log("S04 gap")
        previous = nil
    end
    last = now
    local ok, phase = pcall(sample)
    local row = table.concat({ok and phase or "unavailable", status(0), status(1)}, " ")
    if previous ~= row or now-published >= 2000 then
        vh.log("S04 "..row)
        previous, published = row, now
    end
end)
