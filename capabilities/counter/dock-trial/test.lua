-- Run from repository root with Lua 5.4. Exercise the same entry point as the ASI.
local function read(path)
    local f = assert(io.open(path))
    local text = f:read("a")
    f:close()
    return text
end

local here = {x=10, y=12, z=2, verified=true}
local far = {x=10, y=12, z=6.01, verified=true}
local at, tick, commits = here, 0, {}
local function log(s)
    if s:match("^synthetic") then commits[#commits+1] = s end
end
local frame = assert(loadfile("capabilities/counter/dock-trial/dock.lua"))(
    dofile("capabilities/shop/shop.lua"), dofile("capabilities/counter/counter.lua"),
    dofile("capabilities/counter/trial/ledger.lua"), read("Club/species.txt"), read("Club/guide.txt"), log)
local function step(mask, command, dt)
    tick = tick + (dt or 50)
    return frame(tick, at, mask, command or "")
end
local function press(mask)
    local block, lines, v = step(mask)
    assert(block and lines)
    step(0)
    return v
end
local use, up, down, a, b = 8, 1, 2, 4096, 8192
assert(not step(0))
assert(not step(use, "place"))
assert(not step(use, "", 700))
local function ready(command)
    step(0,command)
    local block, lines = step(0,"",200)
    assert(block and lines[1]:find("Use supplier"))
end
ready()
assert(press(use).screen == "list")
assert(press(down).focus == "pass:2")
local _,_,v = step(a)
assert(v.screen == "confirm")
for _=1,20 do
    local _,_,held = step(a)
    assert(held.screen == "confirm")
end
step(0)
assert(press(a | b).screen == "confirm")
assert(press(b).screen == "list")
assert(press(a).screen == "confirm")
step(0,"",400)
at = far
local block, lines, closed = step(a)
assert(block and not lines and closed.screen == "closed")
assert(step(a))
assert(not step(0))
assert(not step(use))
at = here
ready()
press(use); press(down); press(a)
step(0,"",400)
assert(not step(0,"suspend"))
assert(not step(a))
ready("resume")
assert(step(0x208)) -- ViceMenu gets its chord, the game stays blocked until release
assert(not step(0))
ready("resume")
assert(not step(nil))
assert(not step(0))
ready("resume")
at = nil
assert(not step(0))
at = here
ready()
assert(#commits == 0)
press(use); press(down)
local function buy(credit)
    assert(press(a).screen == "confirm")
    step(0,"",400)
    assert(press(a).screen == "pending")
    assert(commits[#commits]:find("applied=true credit="..credit.." "))
    assert(press(a).screen == "list")
end
buy(200)
press(down); press(down)
buy(100)
press(down); assert(press(down).focus == "fish:e02d:12")
press(a); press(down); press(down); assert(press(down).focus == "sell")
buy(110)
assert(#commits == 3 and commits[3]:find("level=2 capacity=9") and commits[3]:find("receipts=3"))
assert(press(b).screen == "closed")
assert(press(b).screen == "closed")
assert(not step(use))
ready("resume")
at = far
assert(not step(0))
assert(not step(up))
at = here
assert(not step(0))
assert(not step(use))
print("Dock trial passed, three synthetic receipts")
