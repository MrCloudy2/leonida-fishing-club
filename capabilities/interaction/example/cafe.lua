-- N02 example · a second, non-fishing shop on contract interaction/1 (ViceHook 0.13 Lua mod).
-- "Harbor Cafe" is original and display-only: Browse shows a menu board, Talk shows one line.
-- No prices are charged and no money or ledger is touched. Copy interaction.lua, bindings.lua and
-- vicehook.lua beside this main.lua (or into scripts\lib). Coordinates below are synthetic
-- placeholders; a host must supply a measured, approved spot before enabling it.
return function(vh, opts)
    opts = opts or {}
    local A = opts.adapter or require("vicehook")
    -- The generation changes on every load, so intents from an earlier lifetime never match.
    local generation = (vh.kept and vh.kept("cafe_generation") or 0) + 1
    if vh.keep then vh.keep("cafe_generation", generation) end
    local shop = {id = "harbor_cafe", generation = generation, label = "Harbor Cafe",
        x = opts.x or 0, y = opts.y or 2, z = opts.z or 10, radius = 2.0, front = opts.front,
        services = {browse = true, talk = true}}
    local enabled = opts.enabled == true
    local open -- {token, kind}
    local BOARD = {"Cafe con leche", "Cortadito", "Guava pastry", "Iced tea"}
    local adapter = A.new(vh, {owner = vh.mod and vh.mod.folder or "cafe",
        shops = function() return enabled and {shop} or {} end,
        busy = function() return false end,   -- this mod has no other menus
        on_intent = function(i)
            if i.shop ~= shop.id or i.generation ~= shop.generation then return end
            if i.kind == "cancel" then
                if open and open.token == i.token then open = nil; vh.ui.focus(nil) end
            else
                open = {token = i.token, kind = i.kind}
            end
        end})
    local cafe = {shop = shop, adapter = adapter}
    function cafe.enable(on) enabled = on == true end
    function cafe.open() return open end
    function cafe.frame()
        adapter.frame()
        if not open then return end
        local shown = vh.ui.window(open.kind == "browse" and "HARBOR CAFE  /  MENU" or "HARBOR CAFE", .36, .2, .28, function()
            if open.kind == "browse" then
                for _, item in ipairs(BOARD) do vh.ui.label(item) end
                vh.ui.label("Display only. B to leave.")
            else
                vh.ui.label("Barista: Morning. Board's by the window.")
            end
        end)
        if not shown then
            adapter.closed(open.token)
            open = nil
            vh.ui.focus(nil)
        end
    end
    function cafe.stop() adapter.stop("unloaded"); open = nil end
    return cafe
end
