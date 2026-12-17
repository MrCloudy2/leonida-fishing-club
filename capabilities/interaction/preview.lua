-- N02 · Interactive offline preview. Runs the real adapter, core and bindings against fake_vh
-- with two synthetic shops: Key Lento (K, browse + talk) and Harbor Cafe (C, browse only).
--   lua5.4 preview.lua            play from stdin (type "help")
--   lua5.4 preview.lua -s "cmds"  run a ;-separated script and print the final screen
--   add -y first to opt in to the trial Y browse (Y also reaches the game)
local dir = (arg and arg[0] or ""):match("^(.*)/[^/]*$") or "."
package.path = dir .. "/?.lua;" .. package.path
local A = require("vicehook")
local F = require("fake_vh")

local trialY = arg[1] == "-y"
if trialY then table.remove(arg, 1) end
local w = F.world()
w.pos = {x = 0, y = -1, z = 10}
local heading = 0
w:face(heading)
local shops = {
    {id = "key_lento", generation = 1, label = "Key Lento Tackle", x = -1, y = 2, z = 10, front = {x = 0, y = -1},
        services = {browse = true, talk = true}},
    {id = "harbor_cafe", generation = 1, label = "Harbor Cafe", x = 1.5, y = 2, z = 10, services = {browse = true}},
}
local m = w:mod("preview")
local log, menu = {}, nil
local ad = A.new(m.vh, {owner = "preview", shops = function() return shops end, busy = function() return false end,
    trial_y = trialY,
    on_intent = function(i)
        log[#log + 1] = ("%s %s gen %d token %d%s"):format(i.kind, i.shop, i.generation, i.token,
            i.reason and (" (" .. i.reason .. ")") or "")
        if i.kind == "cancel" then menu = nil else menu = i end
    end})
m.vh.on_frame(function() ad.frame() end)
local function frames(ms) for _ = 1, math.max(1, ms // 16) do w:step(16) end end
frames(200)

local ARROW = {[0] = "^", [1] = "\\", [2] = "<", [3] = "/", [4] = "v", [5] = "\\", [6] = ">", [7] = "/"}
local function screen()
    local out = {}
    for y = 5, -3, -0.5 do
        local row = {}
        for x = -4, 4, 0.5 do
            local c = "."
            for _, s in ipairs(shops) do
                if math.abs(s.x - x) < 0.25 and math.abs(s.y - y) < 0.25 then c = s.id == "key_lento" and "K" or "C" end
            end
            if math.abs(w.pos.x - x) < 0.25 and math.abs(w.pos.y - y) < 0.25 then
                c = ARROW[math.floor(((heading % 360) + 22.5) / 45) % 8]
            end
            row[#row + 1] = c
        end
        out[#out + 1] = "  " .. table.concat(row, " ")
    end
    local v = ad.view or {}
    out[#out + 1] = ("  t=%dms  pos %.1f,%.1f  facing %d deg  pad %s  LT %.1f  state %s%s"):format(w.now - 1000,
        w.pos.x, w.pos.y, heading % 360, w.pads[1] and "on" or "off", w.pads[1] and w.pads[1].lt or 0,
        v.state or "?", v.why and (" (" .. v.why .. ")") or "")
    for _, d in ipairs(m.draws) do out[#out + 1] = "  | " .. d end
    if menu then out[#out + 1] = ("  [%s menu open for %s, token %d - type close]"):format(menu.kind, menu.shop, menu.token) end
    out[#out + 1] = ("  D-pad/A/B kept from the game: %s   (LT, Y and X always reach it)"):format(w.blocks.pad and "yes" or "no")
    for i = math.max(1, #log - 3), #log do out[#out + 1] = "  > " .. log[i] end
    return table.concat(out, "\n")
end

local HELP = [[
  w/a/s/d move 0.5 m   q/e turn 15 deg   lt toggle LT hold   mouse toggle right mouse
  y right left b x     tap a pad button (one frame down, then up)
  hold <button>        toggle a held pad button      key <NAME> tap a keyboard key
  wait <ms>            let time pass                  pad  connect or disconnect the pad
  armed vehicle phone mission menu   toggle a game condition
  gen <key_lento|harbor_cafe> bump a shop generation  close  the menu closes   unload   stop
  quit]]
local toggles = {armed = "armed", vehicle = "vehicle", phone = "phone"}
local function run(line)
    local cmd, a = line:match("^%s*(%S+)%s*(%S*)")
    if not cmd then return end
    local p = w.pads[1]
    local move = {w = {0, 0.5}, s = {0, -0.5}, a = {-0.5, 0}, d = {0.5, 0}}
    if move[cmd] then w.pos.x, w.pos.y = w.pos.x + move[cmd][1], w.pos.y + move[cmd][2]; frames(16)
    elseif cmd == "q" or cmd == "e" then heading = heading + (cmd == "q" and 15 or -15); w:face(heading); frames(16)
    elseif cmd == "lt" and p then p.lt = (p.lt or 0) > 0.5 and 0 or 1; frames(16)
    elseif cmd == "mouse" then w.mouse.right = not w.mouse.right; frames(16)
    elseif cmd == "hold" and p then p[a] = not p[a]; frames(16)
    elseif ({y = 1, right = 1, left = 1, b = 1, x = 1, a = 1})[cmd] and p then p[cmd] = true; frames(16); p[cmd] = false; frames(16)
    elseif cmd == "key" then w.keys[a] = true; frames(16); w.keys[a] = false; frames(16)
    elseif cmd == "wait" then frames(tonumber(a) or 100)
    elseif cmd == "pad" then w.pads[1] = not w.pads[1] and {} or false; frames(16)
    elseif toggles[cmd] then w[toggles[cmd]] = not w[toggles[cmd]]; frames(16)
    elseif cmd == "mission" then w.flow.ticking = not w.flow.ticking; frames(300)
    elseif cmd == "menu" then w.vhMenu = not w.vhMenu; w:post(w.vhMenu and "menu_opened" or "menu_closed", {}); frames(32)
    elseif cmd == "gen" then for _, s in ipairs(shops) do if s.id == a then s.generation = s.generation + 1 end end; frames(16)
    elseif cmd == "close" then if menu then ad.closed(menu.token); menu = nil end; frames(16)
    elseif cmd == "unload" then ad.stop("unloaded"); frames(16)
    elseif cmd == "help" then print(HELP); return
    else print("  unknown: " .. cmd .. " (help)"); return end
end

if arg[1] == "-s" then
    for line in (arg[2] or ""):gmatch("[^;]+") do run(line) end
    print(screen())
else
    print("N02 interaction preview. Synthetic coordinates. Type help.\n" .. screen())
    for line in io.lines() do
        if line:match("^%s*quit") then break end
        run(line)
        print(screen())
    end
end
