-- Optional disposable test helper. Never loaded by the shipped Club.
-- Grid and map ID from Kerosene (Kyuhl, MIT, see Kerosene-LICENSE).
-- Returns one bounded step for the caller's free-roam script frame.
return function(native, profile)
    assert(profile=="disposable-map-test")
    local x,y,total,finished=-10500,-8700,0,false
    return function()
        if finished then return total,true end
        for _=1,128 do
            native("HUD::SET_MINIMAP_FOW_REVEAL_COORDINATE",{x=x,y=y,z=0},0x36548962)
            total,x=total+1,x+25
            if x>3800 then x,y=-10500,y+25 end
            if y>9600 then
                finished=true
                native("MAP::_SET_MINIMAP_FOW_SHOULD_UPDATE",true,0x36548962)
                break
            end
        end
        return total,finished
    end
end
