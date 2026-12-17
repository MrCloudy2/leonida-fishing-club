
-- Optional one-shot visual check on the disposable fixture, separate from the counter.
-- No injected position, button, transaction or writable references.
do
    assert(trial)
    local make=assert(load(vh.read_file("storefront.lua"),"=storefront.lua","t"))()
    local preview=make(vh,"page_check","KEY LENTO    /    DISPLAY CHECK")
    local since,started,finished
    vh.on_frame(function()
        if finished then return end
        local now=vh.ticks()
        if vh.key_pressed("PAGEDOWN") or vh.native("CAM::IS_SCREEN_FADED_IN")~=true
            or vh.native("CAM::IS_GAMEPLAY_CAM_RENDERING")~=true then
            since=nil
            if started or vh.key_pressed("PAGEDOWN") then preview.close(); finished=true end
            return
        end
        since=since or now
        if now-since<6000 then return end
        if not started then
            started=now
            vh.log("Page check started")
        end
        if now-started>=12000 or preview.status()=="lost" then
            vh.log("Page check ended",preview.status())
            preview.close()
            finished=true
        else
            preview.paint{screen="result",info={"Club tackle counter","Read-only fixture",
                now-started<6000 and "Checking native text" or "Page updated","Closes automatically"}}
        end
    end)
end
