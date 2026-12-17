-- N04 · Every preview scene drawn by Club/shopview.lua inside ViceHook's own offline host:
-- the pinned template-lua fake game (sandbox, natives list, and the same vh.draw argument checks
-- as ViceHook 0.13.0 at 253970c). lua5.4 capabilities/storefront/pinned.lua TOOLS_DIR WORK_DIR
-- TOOLS_DIR is <vicehook>/template-lua/tools. WORK_DIR is a new folder holding views.json.
local tools,work=...
fake=dofile(tools.."/fake-game.lua")
local mod=work.."/ShopPreview"
local function copy(src,dst)
    local i=assert(io.open(src,"rb")); local t=i:read("a"); i:close()
    local o=assert(io.open(dst,"wb")); o:write(t); o:close()
end
copy("Club/shopview.lua",mod.."/shopview.lua")
copy(work.."/views.json",mod.."/views.json")
local o=assert(io.open(mod.."/main.lua","w"))
o:write([[
local V=assert(load(vh.read_file("shopview.lua"),"=shopview.lua","t"))()
local scenes=assert(vh.json.decode(vh.read_file("views.json")))
local i=0
vh.on_frame(function()
    i=i+1
    local s=scenes[i]
    if not s then return end
    s.o.measure=function(t,size,font) return vh.text_width(t,size)*16/9*(V.SCALE[font] or 1) end
    V.paint(V.layout(s.view,s.o),vh.draw,16/9)
    vh.log("scene",s.name,s.input)
end)
]])
o:close()
o=assert(io.open(mod.."/manifest.ini","w")); o:write("name = ShopPreview\nmin_vicehook = 0.12.0\n"); o:close()
local function slurp(f) local i=assert(io.open(f,"rb")); local t=i:read("a"); i:close(); return t end
fake.files["shopview.lua"],fake.files["views.json"]=slurp(mod.."/shopview.lua"),slurp(mod.."/views.json")
fake.load(mod)
local n,most=0,0
while true do
    local before=#fake.logs
    fake.frame(1)
    if #fake.logs==before then break end
    n=n+1
    if fake.logs[#fake.logs]:match("^scene%s+approach%s") then
        -- The compact card has no dismiss row. Check both actions directly.
        local labels={}
        for _,d in ipairs(fake.draws) do if d.text then labels[d.text]=true end end
        assert(labels["Browse Tackle & Supply"] and labels["Talk to Dot"],"missing approach actions")
    else
        assert(#fake.draws>20,"scene drew too little")
    end
    most=math.max(most,#fake.draws)
    for _,d in ipairs(fake.draws) do
        local xs={d.x,d.x1,d.x2,d.x and d.w and d.x+d.w}
        for _,x in ipairs(xs) do assert(x>=-1e-9 and x<=1+1e-9,d.kind.." x "..x) end
        if d.points then for _,p in ipairs(d.points) do assert(p>=-1e-9 and p<=1+1e-9) end end
        if d.kind=="text" then assert(d.size>=0.016,"text "..d.text.." too small") end
    end
end
assert(n>=30,"scenes "..n)
print(("Pinned ViceHook host: %d scenes passed vh.draw checks, at most %d draws a frame"):format(n,most))
