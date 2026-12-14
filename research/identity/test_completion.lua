local now, frame, loading, rows = 0, nil, false, {}
vh = {
    ticks=function() return now end, on_frame=function(f) frame=f end,
    log=function(s) rows[#rows+1]=s end,
    native=function(name, op)
        if name=="DLC::GET_IS_LOADING_SCREEN_ACTIVE" then return loading end
        if name=="MISC::_GET_STATUS_OF_SAVEGAME_OPERATION" then return op end
        return true
    end
}
dofile("completion.lua")
frame()
assert(rows[2]=="S04 playing other busy")
loading=true
now=249; frame(); assert(#rows==2)
now=250; frame(); assert(rows[3]=="S04 loading other busy")
now=1500; frame(); assert(rows[4]=="S04 gap" and rows[5]==rows[3])
print("S04 sampling OK")
