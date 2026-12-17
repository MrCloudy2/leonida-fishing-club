-- QUEST01 presentation for ViceHook 0.13.0 (V02). Draws the quest view with vh.ui and vh.draw
-- and turns the window's buttons and the pad into quest inputs. It holds no quest state.
-- Rules from V02: take focus only while the conversation shows, give it back with
-- vh.ui.focus(nil), and ignore A/B/Enter/Escape that were already held when the window appeared.
-- Not tried in game: the use button for "Talk to Dot" is an unmapped choice (default D-pad right).
local A = {}
A.__index = A
A.WINDOW = "Dot Calloway"
A.WRAP = 58

local function wrap(text, n)
    local out, line = {}, ""
    for word in tostring(text):gmatch("%S+") do
        if #line > 0 and #line+1+#word > n then out[#out+1] = line; line = word
        else line = #line > 0 and line.." "..word or word end
    end
    if #line > 0 then out[#out+1] = line end
    return out
end
A.wrap = wrap

-- opts: {use="right"|"left"|..., keyboard="E"}
function A.new(vh, opts)
    opts = opts or {}
    return setmetatable({vh=vh, use=opts.use or "right", key=opts.keyboard, shown=false, armed=false,
        useWas=true}, A)
end

local function down(vh, key)
    local ok, v = pcall(vh.key_down, key)
    return ok and v == true
end

-- Held now: the buttons that could act on a fresh window.
function A:held(pad)
    local vh = self.vh
    return (pad and (pad.a or pad.b)) or (vh.key_down and (down(vh, "RETURN") or down(vh, "ESCAPE")
        or down(vh, "BACK"))) or false
end

-- Call from vh.on_frame with the quest's latest view. Returns inputs for the next quest step.
function A:frame(view)
    local vh, out = self.vh, {}
    local pad = vh.pad and vh.pad() or nil
    local d = type(view) == "table" and view.dialogue or nil
    if d then
        if not self.shown then
            self.shown, self.armed = true, false
            vh.ui.focus(A.WINDOW)
        end
        if not self.armed then self.armed = not self:held(pad) end
        -- The spoken line is a subtitle. The window holds only the buttons first, so the
        -- window's remembered highlight lands on the first choice of every node.
        local lines = wrap(d.speaker..": "..d.text, A.WRAP)
        for i, l in ipairs(lines) do vh.draw.text(l, 0.5, 0.50+(i-1)*0.028, 0.022, 0xF2F2F7FF, 1) end
        local open = vh.ui.window(A.WINDOW, 0.34, 0.62, 0.32, function()
            for _, r in ipairs(d.rows or {}) do
                local label = r.enabled and r.label or r.label.." ("..tostring(r.reason or "unavailable")..")"
                if vh.ui.button(label) and self.armed and r.enabled then out[#out+1] = {key="pick", id=r.id} end
            end
            for _, o in ipairs(d.objectives or {}) do
                vh.ui.label((o.done and "Done  " or "To do  ")..o.text)
                if o.why then vh.ui.label("    "..o.why) end
            end
            if d.hint then vh.ui.label(d.hint) end
        end)
        if open == false and self.armed then out[#out+1] = {key="pick", id="back"} end
    else
        if self.shown then
            self.shown = false
            vh.ui.focus(nil)    -- the pad and keys go back to the game
        end
        -- The prompt and the use button. Only an edge counts, and not one held from before.
        local now = (pad and pad[self.use] == true) or (self.key ~= nil and down(vh, self.key))
        if view and view.prompt then
            vh.draw.text(view.prompt.."  [D-pad right]", 0.5, 0.80, 0.022, 0xF2F2F7FF, 1)
            if now and not self.useWas then out[#out+1] = {key="use", down=true}; out[#out+1] = {key="use", down=false} end
        end
        self.useWas = now
    end
    if type(view) == "table" then
        local y = 0.30
        if view.tracker then
            vh.draw.text("Club quest: First delivery", 0.97, y, 0.020, 0xF2F2F7FF, 2)
            for _, o in ipairs(view.tracker) do
                y = y+0.026
                vh.draw.text((o.done and "Done  " or "")..o.text, 0.97, y, 0.017, o.done and 0x9AA0AAFF or 0xF2F2F7FF, 2)
                if o.why then y = y+0.022; vh.draw.text(o.why, 0.97, y, 0.015, 0xFFD27AFF, 2) end
            end
        end
        if view.notice then vh.draw.text(view.notice, 0.5, 0.85, 0.018, 0xFFD27AFF, 1) end
    end
    return out
end

-- Phone messages and notices go to the corner of the screen.
function A:effects(effects)
    for _, e in ipairs(effects or {}) do
        if e.kind == "phone" then self.vh.notify(e.title..": "..e.text)
        elseif e.kind == "notify" then self.vh.notify(e.text) end
    end
end

-- The quest record on ViceHook files: write, then read back. Returns ok for quest:saved.
function A.save(vh, e)
    local ok = pcall(vh.write_file, "quest.txt", e.record)
    if not ok then return false end
    local r, back = pcall(vh.read_file, "quest.txt")
    return r and back == e.record
end

return A
