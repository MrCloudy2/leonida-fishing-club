-- A stand-in for the parts of ViceHook 0.13.0 the quest adapter uses: vh.ui windows with
-- buttons and labels, vh.pad, vh.key_down, vh.draw.text, vh.notify and two files. Written here
-- from the documented behaviour. Like the real widgets, each window remembers the pad from its
-- last frame, so a button already held when a window first appears reads as a press.
local F = {}

function F.new()
    local vh = {padState={}, keys={}, drawn={}, notes={}, files={}, focusTitle=nil, windows={}, now=0}
    vh.ui = {}
    local w
    function vh.pad() local p = {}; for k, v in pairs(vh.padState) do p[k] = v end; return p end
    function vh.key_down(k) return vh.keys[k] == true end
    function vh.ticks() return vh.now end
    function vh.notify(t) vh.notes[#vh.notes+1] = t end
    function vh.block_input() end
    function vh.read_file(n) return vh.files[n] end
    function vh.write_file(n, t)
        if vh.failWrite then error("could not write "..n) end
        vh.files[n] = t
    end
    vh.draw = {text=function(t) vh.drawn[#vh.drawn+1] = t end, rect=function() end}
    function vh.ui.focus(title) vh.focusTitle = title end
    function vh.ui.window(title, _, _, _, fn)
        local s = vh.windows[title]
        if not s then s = {hot=1, pad={}, n=0, items={}}; vh.windows[title] = s end
        vh.focusTitle = vh.focusTitle or title
        local p = vh.pad()
        local function edge(b) local e = p[b] and not s.pad[b]; s.pad[b] = p[b]; return e end
        local up, dn, a, b = edge("up"), edge("down"), edge("a"), edge("b")
        local focused = vh.focusTitle == title
        local function step(dir)
            for k = 1, s.n do
                local i = (s.hot-1+dir*k) % s.n+1
                if s.items[i] then s.hot = i; return end
            end
        end
        if focused and up then step(-1) end
        if focused and dn then step(1) end
        vh.drawn[#vh.drawn+1] = "["..title..(focused and "*" or "").."]"
        w = {s=s, i=0, items={}, enter=focused and a}
        fn()
        s.n, s.items = w.i, w.items
        if s.n > 0 and not s.items[s.hot] then step(1) end
        w = nil
        local back = focused and b
        if back then vh.focusTitle = nil end
        return not back
    end
    function vh.ui.label(t)
        w.i = w.i+1; w.items[w.i] = false
        vh.drawn[#vh.drawn+1] = "  "..t
    end
    function vh.ui.button(t)
        w.i = w.i+1; w.items[w.i] = true
        local hot = w.s.hot == w.i
        vh.drawn[#vh.drawn+1] = (hot and "  > " or "    ")..t
        return hot and w.enter or false
    end
    -- One frame: clear what was drawn and advance the clock.
    function vh.frame(ms) vh.drawn = {}; vh.now = vh.now+(ms or 100) end
    return vh
end

return F
