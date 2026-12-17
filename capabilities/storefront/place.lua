
-- Like the dock trial, fix the fixture at one measured spot. Only for explicit
-- keyboard bench tests. The counter sees the same four metre gate afterwards.
do
    assert(trial)
    vh.club_keyboard=true
    vh.club_supplier=nil
    local fixed=false
    vh.on_frame(function()
        if fixed or not vh.key_pressed("PAGEDOWN") or not vh.mouse() then return end
        local ped=vh.native("PLAYER::PLAYER_PED_ID")
        if not ped or vh.native("PED::IS_PED_IN_ANY_VEHICLE",ped,false,false,false)~=false
            or vh.native("PED::IS_PED_RUNNING_MOBILE_PHONE_TASK",ped,false)~=false
            or vh.native("CAM::IS_GAMEPLAY_CAM_RENDERING")~=true then return end
        local p=point(vh.native("ENTITY::GET_ENTITY_COORDS",ped,true))
        if not p or (p.x==0 and p.y==0 and p.z==0) then return end
        fixed,vh.club_supplier=true,p
        vh.log("Fixture placed")
        vh.notify("Keyboard fixture placed. Press Page Down again to start.")
    end)
end
