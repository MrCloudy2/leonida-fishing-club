local now,log,frame,values = 0,{}
local function run()
    values = {GET_PLAYER_INDEX=0, IS_PLAYER_PLAYING=true, PLAYER_PED_ID=1,
        VI_GET_PLAYER_CHARACTER_HASH=11, VI_GET_PERSCHAR_CHARACTER_HASH=22,
        _INVENTORY_GET_INVENTORY_ID_FROM_PED=0xc0000003, IS_SCREEN_FADED_IN=true}
    vh = {read_file=function() return "123" end, ticks=function() return now end,
          on_frame=function(fn) frame=fn end, log=function(s) table.insert(log,s) end,
          model_key=function() return 33 end,
          native=function(name) return values[name:match("::(.+)")] end}
    dofile("main.lua")
    frame()
end
local function tick(dt)
    now=now+(dt or 250)
    frame()
    return log[#log]
end
run()
local first=log[#log]
assert(first:match("^S02 candidate .* J$"))
values.IS_PLAYER_SWITCH_IN_PROGRESS=true
assert(tick(249)==first)
assert(tick(1)=="S02 unknown switching")
values.IS_PLAYER_SWITCH_IN_PROGRESS=false
values._INVENTORY_GET_INVENTORY_ID_FROM_PED=-1073741822
assert(tick():match(" L$"))
values.PLAYER_PED_ID=nil
assert(tick()=="S02 unknown ped")
run()
assert(log[#log]==first)
tick(1500)
assert(log[#log-1]=="S02 unknown gap")
values.GET_IS_LOADING_SCREEN_ACTIVE=true
assert(tick()=="S02 unknown loading")
values=setmetatable({}, {__index=function() error("unavailable") end})
assert(tick()=="S02 unknown unavailable")
print("Identity replay OK")
