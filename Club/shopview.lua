-- N04 · Tackle & Supply storefront drawn with ViceHook 0.12+ vh.draw. Lua 5.4, no I/O, no game
-- calls, no money. layout(view, o) turns a counter view (capabilities/counter, tabs=true) into a
-- list of draw commands; paint(list, draw, aspect) issues them. The offline preview rasterises
-- the same list, so what the tests and previews check is what the game is asked to draw.
--
-- Units: y and sizes are fractions of the window height. x is in the same height units, from 0
-- to o.aspect, and is divided by the aspect only when painted, so shapes stay round on 16:9.
-- o = {aspect=16/9, input="pad"|"keyboard", keys={up=,down=,left=,right=,a=,b=} (keyboard),
--      measure=function(text, size, font) -> width in height units or nil, tick=,
--      shop="Tackle & Supply", site="Key Lento landing", fixture=true|nil, marker=true|nil,
--      wide=true when fonts 2-4 may be drawn in a wider fallback (measure then includes it too),
--      theme="Leonida"|"Classic" (UI01, default Classic), dealer=true at the Dealer 9 counter}
local CREDIT = type(rawget(_G, "vh")) == "table" and rawget(vh, "club_trip") and "UNPAID CASH" or "CLUB CREDIT"
local V = {VERSION=1}

-- Palette from the Club phone icon: deep teal night, sunset coral, gold and mint.
local C = {
    panel=0x0a1c28ee, header=0x0c324af8, chip=0x11304af0, row=0x10283ae0, rowFocus=0x1d5070ff,
    tab=0x143a52f0, tabOff=0x0d2230e8, coral=0xff9262ff, coralDeep=0xfa6175ff, gold=0xffc163ff,
    cream=0xfff4ccff, mint=0x37d8bcff, mintSoft=0x8affdaff, white=0xf4fbffff, text=0xdfeaf0ff,
    muted=0x9db4c2ff, dim=0x5f7a8aff, faint=0x2c4a5cff, warn=0xffac59ff, bad=0xfa6175ff,
    ok=0x5fe08aff, navy=0x0a1c28ff, shade=0x02080ccc, keycap=0xe8f0f4ff, keyEdge=0x8fa6b4ff,
    padA=0x4cc779ff, padB=0xf0645aff, padGrey=0x60798aff, outline=0xffffff38,
}
V.C = C
-- UI01 themes. o.theme == "Leonida" swaps these colours into C for the frame; anything else keeps
-- the Classic values above unchanged. o.dealer marks the Dealer 9 counter (black market look).
local CLASSIC = {}
for k, c in pairs(C) do CLASSIC[k] = c end
local LEONIDA = {
    club = {panel=0x0e1022f2, header=0x12152bfa, chip=0x181b33f2, row=0x151830e8, rowFocus=0x262a4cff,
        tab=0x181b33f2, tabOff=0x0e1022e8, coral=0xff8a4cff, coralDeep=0xff3e8aff, gold=0x6fe38aff,
        cream=0xf4f1eaff, mint=0x36e2c4ff, mintSoft=0x36e2c4ff, white=0xf4f1eaff, text=0xe6e3ecff,
        muted=0xa9a7beff, dim=0x6e6c8aff, faint=0x2a2d4aff, warn=0xffb547ff, bad=0xff5c93ff,
        ok=0x36e2c4ff, navy=0x0e1022ff},
    dealer = {panel=0x0b0a10f4, header=0x0f0d16fa, chip=0x17131ff2, row=0x141019e8, rowFocus=0x2a1430ff,
        tab=0x17131ff2, tabOff=0x0b0a10e8, coral=0xff2e88ff, coralDeep=0xff2e88ff, gold=0xffc65cff,
        cream=0xf2eef4ff, mint=0xff5c9eff, mintSoft=0xff5c9eff, white=0xf2eef4ff, text=0xe8e2eaff,
        muted=0xa79fb2ff, dim=0x6c6478ff, faint=0x2c2234ff, warn=0xffc65cff, bad=0xff5c93ff,
        ok=0xffc65cff, navy=0x0b0a10ff},
}
V.SUNSET = {0xff3e8aff, 0xff8a4cff, 0xffc65cff}
local applied
local function theme(o)
    local key = (o and o.theme == "Leonida") and (o.dealer and "dealer" or "club") or "classic"
    if key == applied then return key end
    applied = key
    for k, c in pairs(CLASSIC) do C[k] = c end
    if key ~= "classic" then for k, c in pairs(LEONIDA[key]) do C[k] = c end end
    return key
end
V.theme = theme
local F = {body=0, bold=2, semi=3, light=4}
V.F = F

-- Geometry, height units.
local G = {x=0.09, w=0.86, y=0.055, header=0.088, status=0.068, tabs=0.054, row=0.058, gap=0.006,
    rows=6, footer=0.05, prompts=0.048, pad=0.008}
V.G = G
V.MIN_TEXT = 0.0165   -- 12 px at 720p

-- Width estimate for Segoe UI SemiBold (font 0) and Bahnschrift (2-4), in ems. Deliberately
-- generous; the game measures font 0 itself when it can.
local SCALE = {[0]=1.0, [1]=0.9, [2]=0.84, [3]=0.92, [4]=0.9, [5]=1.05}
-- N04b, measured live under Proton: ViceHook's software text path (GDI, used under Wine) has no
-- Bahnschrift and draws fonts 2-4 in a wider fallback, about 1.13 times font 0. With o.wide the
-- layout never gives them less than this.
local WIDE = 1.15
local function factor(font, wide)
    local f = SCALE[font or 0] or 1
    if wide and font and font >= 2 and font <= 4 then f = math.max(f, WIDE) end
    return f
end
local function estimate(text, size, font, wide)
    local w = 0
    for ch in text:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
        if ch:match("^%u$") then w = w+0.66
        elseif ch:match("^%d$") then w = w+0.6
        elseif ch == " " then w = w+0.27
        elseif ch:match("^[%.,:;'!|il]$") then w = w+0.26
        elseif ch:match("^[%(%)%[%]/%-]$") then w = w+0.36
        elseif ch == "$" or ch == "+" then w = w+0.56
        else w = w+0.56 end
    end
    return w*size*factor(font, wide)
end
V.estimate = estimate
V.SCALE = SCALE
V.WIDE = WIDE

local function circle(cx, cy, r, n)
    local pts = {}
    n = n or 20
    for i = 0, n-1 do
        local a = 2*math.pi*i/n
        pts[#pts+1] = cx+r*math.cos(a); pts[#pts+1] = cy+r*math.sin(a)
    end
    return pts
end

-- A command list with drawing helpers.
local function canvas(o)
    local out = {}
    local self = {out=out}
    local measure = o.measure
    function self.width(text, size, font)
        if o.wide and (font or 0) == 0 then font = F.semi end
        local w = measure and measure(text, size, font or 0)
        if type(w) == "number" and w > 0 and w < 10 then return w end
        return estimate(text, size, font or 0, o.wide)
    end
    function self.rect(x, y, w, h, c) if w > 0 and h > 0 then out[#out+1] = {"rect", x, y, w, h, c} end end
    function self.line(x1, y1, x2, y2, width, c) out[#out+1] = {"line", x1, y1, x2, y2, width, c} end
    function self.poly(pts, c) out[#out+1] = {"poly", pts, c} end
    -- Text with its top at y. align 0 left, 1 centre, 2 right. Trimmed to max width if given.
    function self.text(s, x, y, size, c, align, font, max)
        -- N04b, seen live under Proton: the software path draws font 0 in a substitute that is
        -- wider than GDI measures it, so its last letters were cut off. It draws font 3 cleanly.
        if o.wide and (font or 0) == 0 then font = F.semi end
        s = tostring(s or "")
        if s == "" then return 0 end
        if max and self.width(s, size, font) > max then
            local cut = s
            while #cut > 1 and self.width(cut.."...", size, font) > max do
                cut = cut:sub(1, -2):gsub("[\194-\244][\128-\191]*$", "")
            end
            s = cut:gsub("%s+$", "").."..."
        end
        local total = self.width(s, size, font)
        out[#out+1] = {"text", s, x, y, size, c, align or 0, font or 0}
        return total
    end
    -- Rounded box from a rectangle and four corner fans.
    function self.box(x, y, w, h, r, c)
        r = math.min(r, w/2, h/2)
        self.rect(x+r, y, w-2*r, h, c)
        self.rect(x, y+r, r, h-2*r, c)
        self.rect(x+w-r, y+r, r, h-2*r, c)
        for _, k in ipairs({{x+r, y+r, math.pi}, {x+w-r, y+r, 1.5*math.pi}, {x+w-r, y+h-r, 0}, {x+r, y+h-r, 0.5*math.pi}}) do
            local pts = {k[1], k[2]}
            for i = 0, 4 do
                local a = k[3]+i*math.pi/8
                pts[#pts+1] = k[1]+r*math.cos(a); pts[#pts+1] = k[2]+r*math.sin(a)
            end
            self.poly(pts, c)
        end
    end
    function self.frame(x, y, w, h, c, t)
        t = t or 0.0016
        self.rect(x, y, w, t, c); self.rect(x, y+h-t, w, t, c)
        self.rect(x, y, t, h, c); self.rect(x+w-t, y, t, h, c)
    end
    -- Vertically centred text in a band.
    -- The largest size from size down to least at which s fits in max.
    function self.fit(s, size, font, max, least)
        local w = self.width(s, size, font)
        if w <= max then return size end
        return math.max(least or V.MIN_TEXT, size*max/w)
    end
    function self.mid(s, x, top, h, size, c, align, font, max)
        return self.text(s, x, top+(h-size*1.24)/2, size, c, align, font, max)
    end
    return self
end

-- Input glyphs ---------------------------------------------------------------------------
local function alpha(c, a) return (c & 0xffffff00) | a end

-- A face button (pad) or a keycap (keyboard) centred on cx, cy. Returns its width.
local function button(cv, o, which, cx, cy, h, dim)
    if o.input == "keyboard" then
        local label = (o.keys and o.keys[which]) or ({a="P", b="B"})[which] or "?"
        local size = h*0.62
        local w = math.max(h*0.98, cv.width(label, size, F.bold)+h*0.5)
        local a = dim and 0x70 or 0xff
        cv.box(cx-w/2, cy-h/2, w, h, h*0.18, alpha(C.keycap, a))
        cv.rect(cx-w/2+h*0.18, cy+h/2-h*0.1, w-h*0.36, h*0.1, alpha(C.keyEdge, a))
        cv.text(label, cx, cy-h*0.46+(h*0.92-size*1.24)/2+h*0.02, size, alpha(C.navy, a), 1, F.bold)
        return w
    end
    local r = h/2
    local c = which == "a" and C.padA or which == "b" and C.padB or C.padGrey
    local a = dim and 0x60 or 0xff
    cv.poly(circle(cx, cy, r, 22), alpha(c, a))
    cv.poly(circle(cx, cy-r*0.1, r*0.82, 22), alpha(c, dim and 0x30 or 0x50) | 0)
    local size = h*0.62
    cv.text(which:upper(), cx, cy-size*0.64, size, alpha(C.white, a), 1, F.bold)
    return h
end

-- A d-pad with the given arms lit, or two keycaps for the keyboard. arms: {"left","right"}...
local function dpad(cv, o, arms, cx, cy, h)
    if o.input == "keyboard" then
        local labels = {}
        for _, a in ipairs(arms) do labels[#labels+1] = (o.keys and o.keys[a]) or a:sub(1, 1):upper() end
        local x = cx
        local widths, total = {}, 0
        for i, l in ipairs(labels) do
            widths[i] = math.max(h*0.98, cv.width(l, h*0.62, F.bold)+h*0.5)
            total = total+widths[i]+(i > 1 and h*0.18 or 0)
        end
        x = cx-total/2
        for i, l in ipairs(labels) do
            local w = widths[i]
            local fake = {input="keyboard", keys={k=l}}
            button(cv, fake, "k", x+w/2, cy, h)
            x = x+w+h*0.18
        end
        return total
    end
    local s, t = h/2, h*0.34
    local lit = {}
    for _, a in ipairs(arms) do lit[a] = true end
    cv.rect(cx-t/2, cy-s, t, 2*s, C.padGrey)
    cv.rect(cx-s, cy-t/2, 2*s, t, C.padGrey)
    local arm = {up={cx-t/2, cy-s, t, s-t/2}, down={cx-t/2, cy+t/2, t, s-t/2},
        left={cx-s, cy-t/2, s-t/2, t}, right={cx+t/2, cy-t/2, s-t/2, t}}
    for name, r in pairs(arm) do
        if lit[name] then cv.rect(r[1], r[2], r[3], r[4], C.white) end
    end
    cv.rect(cx-t*0.3, cy-t*0.3, t*0.6, t*0.6, C.navy)
    return h
end
V.button, V.dpad = button, dpad

-- Width of a glyph without drawing it.
local function capWidth(cv, label, h) return math.max(h*0.98, cv.width(label, h*0.62, F.bold)+h*0.5) end
local function glyphWidth(cv, o, glyph, h)
    if o.input ~= "keyboard" then return h end
    local keys = o.keys or {}
    if glyph == "tabs" or glyph == "move" then
        local a, b = table.unpack(glyph == "tabs" and {"left", "right"} or {"up", "down"})
        return capWidth(cv, keys[a] or "?", h)+h*0.18+capWidth(cv, keys[b] or "?", h)
    end
    return capWidth(cv, keys[glyph] or ({a="P", b="B"})[glyph] or "?", h)
end
V.glyphWidth = glyphWidth

-- One glyph with its left edge at x. Returns its width.
local function glyph(cv, o, g, x, cy, h, dim)
    local w = glyphWidth(cv, o, g, h)
    if g == "tabs" then dpad(cv, o, {"left", "right"}, x+w/2, cy, h)
    elseif g == "move" then dpad(cv, o, {"up", "down"}, x+w/2, cy, h)
    elseif g == "left" or g == "right" or g == "up" or g == "down" then
        if o.input == "keyboard" then w = capWidth(cv, (o.keys or {})[g] or "?", h) end
        dpad(cv, o, {g}, x+w/2, cy, h)
    else button(cv, o, g, x+w/2, cy, h, dim) end
    return w
end
V.glyph = glyph

-- A row of prompts: {{glyph="a"|"b"|"tabs"|"move", label=, dim=}}. Returns the end x.
local function prompts(cv, o, items, x, top, h)
    local cy, gh = top+h/2, h*0.6
    for _, it in ipairs(items) do
        x = x+glyph(cv, o, it.glyph, x, cy, gh, it.dim)+h*0.16
        x = x+cv.mid(it.label, x, top, h, h*0.42, it.dim and C.dim or C.text, 0, F.semi)+h*0.55
    end
    return x
end

-- Header, status and tabs ----------------------------------------------------------------
local function sun(cv, cx, horizon, r)
    local pts = {cx-r, horizon}
    for i = 0, 16 do
        local a = math.pi+i*math.pi/16
        pts[#pts+1] = cx+r*math.cos(a); pts[#pts+1] = horizon+r*math.sin(a)
    end
    pts[#pts+1] = cx+r; pts[#pts+1] = horizon
    cv.poly(pts, C.gold)
    cv.rect(cx-r*1.2, horizon, r*2.4, r*0.16, C.coral)
    cv.rect(cx-r*0.9, horizon+r*0.32, r*1.8, r*0.12, C.mint)
    cv.rect(cx-r*0.55, horizon+r*0.6, r*1.1, r*0.1, alpha(C.mint, 0xa0))
end

local function header(cv, o, y)
    local x, w, h = G.x, G.w, G.header
    cv.rect(x, y, w, h, C.header)
    local leonida = o.theme == "Leonida"
    if leonida then
        -- Sunset stripe along the top instead of the coral side bar.
        if o.dealer then cv.rect(x, y, w, 0.005, C.coral)
        else for i, c in ipairs(V.SUNSET) do cv.rect(x+(i-1)*w/3, y, w/3, 0.005, c) end end
    else
        cv.rect(x, y, 0.007, h, C.coral)
    end
    if leonida and o.dealer then
        -- Dealer 9: an outlined "9" badge and a hazard band under the header.
        local s = 0.066
        cv.frame(x+0.02, y+0.011, s, s, C.coral, 0.004)
        cv.mid("9", x+0.02+s/2, y+0.011, s, 0.052, C.coral, 1, F.bold)
        local by, bh, step = y+h, 0.006, 0.024
        local bx = x
        while bx < x+w-step/2 do
            cv.poly({bx, by+bh, bx+step*0.5, by, bx+step*0.5+0.012, by, bx+0.012, by+bh}, C.coralDeep)
            bx = bx+step
        end
    else
        sun(cv, x+0.052, y+0.052, 0.026)
    end
    local title = o.shop or "Tackle & Supply"
    local sub = ((o.site or "Club counter").."  ·  Fishing Club counter"):upper()
    if leonida and o.dealer then title, sub = "Dealer 9", "BLACK MARKET  ·  PORT GELLHORN" end
    cv.text(title:upper(), x+0.095, y+0.009, 0.040, C.white, 0, F.bold, w-0.30)
    cv.text(sub, x+0.096, y+0.058, 0.0185, C.mintSoft, 0, F.semi, w-0.30)
    if leonida and o.dealer then
        local stamp = "OFF THE BOOKS"
        local sw = cv.width(stamp, 0.018, F.bold)+0.024
        cv.frame(x+w-sw-0.02, y+0.048, sw, 0.03, C.coral, 0.002)
        cv.mid(stamp, x+w-sw/2-0.02, y+0.048, 0.03, 0.018, C.coral, 1, F.bold)
    end
    if o.fixture then
        local label = "TEST FIXTURE"
        local tw = cv.width(label, 0.017, F.bold)+0.02
        cv.box(x+w-tw-0.016, y+0.014, tw, 0.028, 0.006, alpha(C.warn, 0x40))
        cv.frame(x+w-tw-0.016, y+0.014, tw, 0.028, C.warn)
        cv.mid(label, x+w-tw/2-0.016, y+0.014, 0.028, 0.017, C.warn, 1, F.bold)
    end
end

local function slots(cv, s, x, y, cell)
    local per = s.max > 6 and math.ceil(s.max/2) or s.max
    for i = 1, s.max do
        local col, row = (i-1) % per, (i-1)//per
        local cx, cy = x+col*(cell*1.28), y+row*(cell*1.28)
        local c = i <= s.used and C.mint or i <= s.capacity and C.faint or alpha(C.faint, 0x50)
        cv.rect(cx, cy, cell, cell, c)
        if i > s.capacity then cv.frame(cx, cy, cell, cell, alpha(C.dim, 0x90), 0.0012) end
    end
    return per*cell*1.28
end

local function status(cv, v, y)
    local st = v.status
    if not st then return end
    local gap = 0.008
    local w = (G.w-2*gap)/3
    local h = G.status
    for i = 0, 2 do cv.rect(G.x+i*(w+gap), y, w, h, C.chip) end
    local function label(i, s) cv.text(s, G.x+i*(w+gap)+0.016, y+0.008, 0.0165, C.muted, 0, F.semi, w-0.03) end
    local vy = y+0.029
    label(0, CREDIT)
    cv.text("$"..st.credit, G.x+0.016, vy, 0.031, C.gold, 0, F.bold, w-0.03)
    if st.claim then cv.text("claim pending", G.x+w-0.014, y+0.008, 0.0165, C.warn, 2, F.semi) end
    label(1, "PASS  ·  "..st.xp.." XP")
    local p = st.pass or {state="none"}
    local px = G.x+(w+gap)+0.016
    local text, color = "None", C.muted
    if p.state == "held" then text, color = p.name.." · "..p.left, C.ok
    elseif p.state == "expired" then text, color = p.name.."  expired", C.warn
    elseif p.state == "unknown" then text, color = p.name.."  ·  time unknown", C.warn end
    if p.state == "held" then cv.poly(circle(px+0.008, vy+0.0175, 0.0065, 12), C.ok); px = px+0.022 end
    local room = w-0.04-(px-G.x-(w+gap))
    local size = cv.fit(text, 0.027, F.bold, room, 0.019)
    cv.text(text, px, vy+0.002+(0.027-size)*0.6, size, color, 0, F.bold, room)
    local c = st.cooler
    label(2, c.full and "COOLER  ·  MAX SIZE" or "COOLER")
    local cx = G.x+2*(w+gap)+0.016
    cv.text(c.used.." / "..c.capacity, cx, vy, 0.031, c.used >= c.capacity and C.warn or C.white, 0, F.bold)
    local cell = 0.0105
    local per = c.max > 6 and math.ceil(c.max/2) or c.max
    slots(cv, c, G.x+3*w+2*gap-0.014-per*cell*1.28+cell*0.28, y+0.031, cell)
end

local function tabs(cv, o, v, y)
    local h, side = G.tabs, 0.062
    local x0, x1 = G.x+side, G.x+G.w-side
    local gap = 0.006
    local w = (x1-x0-gap*(#v.tabs-1))/#v.tabs
    cv.rect(G.x, y, G.w, h, alpha(C.panel, 0xd8))
    local gh = o.input == "keyboard" and h*0.56 or h*0.62
    dpad(cv, o, {"left"}, G.x+side/2, y+h/2, gh)
    dpad(cv, o, {"right"}, G.x+G.w-side/2, y+h/2, gh)
    for i, t in ipairs(v.tabs) do
        local x = x0+(i-1)*(w+gap)
        local on = t.id == v.tab
        local bg = on and C.coral or t.offered and C.tab or C.tabOff
        local fg = on and C.navy or t.offered and C.text or C.dim
        cv.rect(x, y+0.006, w, h-0.012, bg)
        if on and o.theme == "Leonida" and o.dealer then
            cv.rect(x, y+h-0.006, w, 0.006, C.gold)
        elseif on and o.theme == "Leonida" then
            for k, c in ipairs(V.SUNSET) do cv.rect(x+(k-1)*w/3, y+h-0.006, w/3, 0.006, c) end
        elseif on then cv.rect(x, y+h-0.006, w, 0.006, C.cream) end
        local label = t.label:upper()
        local badge = t.offered and t.count > 0 and tostring(t.count) or (not t.offered and "CLOSED") or nil
        local bw = badge and cv.width(badge, 0.016, F.bold)+0.014 or 0
        local size = cv.fit(label, 0.0245, F.bold, w-0.03-(badge and bw+0.01 or 0), 0.019)
        local lw = cv.width(label, size, F.bold)
        local total = lw+(badge and bw+0.01 or 0)
        local tx = x+(w-total)/2
        cv.mid(label, tx, y+0.006, h-0.012, size, fg, 0, F.bold, w-0.02-bw)
        if badge then
            local bx, by = tx+lw+0.01, y+h/2-0.012
            cv.box(bx, by, bw, 0.024, 0.008, on and C.navy or t.offered and alpha(C.mint, 0x40) or alpha(C.dim, 0x40))
            cv.mid(badge, bx+bw/2, by, 0.024, 0.016, on and C.cream or t.offered and C.mintSoft or C.dim, 1, F.bold)
        end
    end
end

-- Rows ---------------------------------------------------------------------------------
local function icon(cv, r, x, cy, focus)
    local s = 0.024
    if r.fish then
        local c = r.illicit and C.dim or r.selected and C.mint or focus and C.white or C.muted
        if r.illicit then
            cv.poly(circle(x+s/2, cy, s/2, 16), alpha(C.bad, 0x50))
            cv.line(x+s*0.15, cy+s*0.35, x+s*0.85, cy-s*0.35, 0.003, C.bad)
            return
        end
        cv.frame(x, cy-s/2, s, s, c, 0.0024)
        if r.selected then
            cv.rect(x+0.004, cy-s/2+0.004, s-0.008, s-0.008, C.mint)
            cv.line(x+s*0.24, cy+s*0.02, x+s*0.44, cy+s*0.22, 0.0035, C.navy)
            cv.line(x+s*0.42, cy+s*0.22, x+s*0.8, cy-s*0.22, 0.0035, C.navy)
        end
    elseif r.id == "all" then
        cv.frame(x+0.004, cy-s/2-0.002, s-0.004, s-0.004, C.muted, 0.002)
        cv.frame(x, cy-s/2+0.004, s-0.004, s-0.004, focus and C.white or C.muted, 0.002)
    elseif r.id == "sell" then
        cv.poly(circle(x+s/2, cy, s*0.55, 18), r.enabled and C.mint or C.faint)
        cv.text("$", x+s/2, cy-0.0125, 0.02, C.navy, 1, F.bold)
    elseif r.request and r.request.kind == "pass" then
        local tint = ({C.mint, C.gold, C.coral})[r.request.tier] or C.mint
        cv.box(x-0.002, cy-s*0.42, s+0.004, s*0.84, 0.004, (r.enabled or r.held) and tint or alpha(tint, 0x60))
        cv.text(({"S", "C", "O"})[r.request.tier] or "?", x+s/2, cy-0.0115, 0.018, C.navy, 1, F.bold)
    elseif r.id == "upgrade" then
        cv.rect(x, cy-s*0.2, s, s*0.6, r.enabled and C.mint or alpha(C.mint, 0x60))
        cv.rect(x-0.002, cy-s*0.42, s+0.004, s*0.16, r.enabled and C.mintSoft or alpha(C.mint, 0x60))
    end
end

local function rowAt(cv, o, v, r, x, y, w, h, focus, compact)
    cv.rect(x, y, w, h, focus and C.rowFocus or C.row)
    if focus then
        cv.rect(x, y, 0.006, h, C.coral)
        cv.frame(x, y, w, h, C.outline, 0.0015)
    elseif r.selected then
        cv.rect(x, y, 0.004, h, C.mint)
    end
    local cy = y+h/2
    icon(cv, r, x+0.022, cy, focus)
    local right = x+w-0.012
    -- compact: beside the THIS SALE column the action is only the A glyph (the verb is in the
    -- prompt bar), so the fish names keep their room.
    local actionW = compact and 0.045 or 0.17
    local priceR = right-actionW-0.012
    local nameX = x+0.066
    local nameMax = priceR-nameX-(compact and 0.07 or 0.085)
    local nameColor = not r.enabled and not r.held and C.muted or focus and C.white or C.text
    if r.action then nameColor = r.enabled and (focus and C.white or C.mintSoft) or C.muted end
    cv.text(r.name or r.label, nameX, y+0.006, 0.0235, nameColor, 0, F.body, nameMax)
    cv.text(r.detail or "", nameX, y+0.034, 0.0175, focus and C.text or C.muted, 0, F.body, priceR-nameX-0.01)
    if r.price then
        local pc = r.price:sub(1, 1) == "+" and C.mint or C.gold
        if not r.enabled and not r.held then pc = alpha(pc, 0x78) end
        cv.mid(r.price, priceR, y, h, 0.028, pc, 2, F.bold)
    end
    -- Action column: the glyph and verb, or why not.
    local ax = right-actionW
    if r.enabled then
        local gh = 0.03
        local gw = glyph(cv, o, "a", ax+0.006, cy, gh, not focus)
        if focus and not compact then cv.mid(r.verb or "Select", ax+gw+0.016, y, h, 0.0205, C.white, 0, F.semi, actionW-gw-0.02) end
    elseif r.held then
        cv.box(ax+0.006, cy-0.013, 0.07, 0.026, 0.006, alpha(C.ok, 0x38))
        cv.mid("HELD", ax+0.041, cy-0.013, 0.026, 0.0165, C.ok, 1, F.bold)
    elseif r.reason then
        local room = (r.price and actionW or actionW+0.09)+(compact and 0.09 or 0)
        cv.mid(r.reason, right, y, h, cv.fit(r.reason, 0.0175, F.semi, room), r.reason == "Not offered here" and C.dim
            or C.warn, 2, F.semi, room)
    end
end

-- The rows window around the focus. Returns first, last.
-- A trailing action row (Sell) stays pinned in the last slot when the list scrolls.
local function window(v)
    local n, at = #v.rows, 1
    for i, r in ipairs(v.rows) do if r.id == v.focus then at = i end end
    local pinned = n > G.rows and v.rows[n].action and n or nil
    local m, slots = pinned and n-1 or n, pinned and G.rows-1 or G.rows
    local first = math.max(1, math.min((at > m and m or at)-slots//2, m-slots+1))
    return first, math.min(m, first+slots-1), at, pinned
end
V.window = window

local function tri(cv, cx, cy, s, up, c)
    cv.poly(up and {cx-s, cy+s*0.6, cx+s, cy+s*0.6, cx, cy-s*0.6} or {cx-s, cy-s*0.6, cx+s, cy-s*0.6, cx, cy+s*0.6}, c)
end

local function emptyState(cv, v, top, h)
    local cx, cy = G.x+G.w/2, top+h*0.38
    local st = v.status or {}
    local title, sub = v.empty, nil
    if v.empty == "Your cooler is empty" then
        sub = "Keep a legal catch with the right pass, then sell it here."
        -- A simple fish outline.
        cv.poly({cx-0.06, cy, cx-0.02, cy-0.035, cx+0.03, cy-0.03, cx+0.055, cy, cx+0.03, cy+0.03, cx-0.02, cy+0.035}, C.faint)
        cv.poly({cx+0.05, cy, cx+0.085, cy-0.028, cx+0.085, cy+0.028}, C.faint)
        cv.poly(circle(cx-0.035, cy-0.006, 0.006, 10), C.muted)
    elseif v.empty == "Nothing to buy here" and st.cooler and st.cooler.full then
        title = "Cooler at its largest size"
        sub = st.cooler.capacity.." slots. Upgrades are permanent."
        cv.rect(cx-0.05, cy-0.02, 0.1, 0.05, C.faint); cv.rect(cx-0.056, cy-0.034, 0.112, 0.012, C.mint)
    else
        sub = "Try another Club supplier for this service."
        cv.poly(circle(cx, cy, 0.035, 22), C.faint)
        cv.rect(cx-0.02, cy-0.004, 0.04, 0.008, C.muted)
    end
    cv.text(title, cx, cy+0.05, 0.03, C.text, 1, F.bold, G.w-0.06)
    if sub then cv.text(sub, cx, cy+0.09, 0.02, C.muted, 1, F.body, G.w-0.06) end
end

-- Extra panels under short lists: the cooler path and the pass rules.
local function extras(cv, v, top, bottom)
    local st = v.status
    if not st or bottom-top < 0.11 then return end
    local x, w = G.x, G.w
    cv.rect(x, top, w, bottom-top, alpha(C.row, 0x90))
    if v.tab == "cooler" then
        local c = st.cooler
        cv.text("YOUR COOLER", x+0.02, top+0.012, 0.0175, C.muted, 0, F.semi)
        local cell = 0.03
        local used = slots(cv, c, x+0.02, top+0.042, cell)
        local tx = x+0.02+used+0.03
        local steps = {{slots=c.base, cost=0, done=true}}
        for _, p in ipairs(c.path or {}) do steps[#steps+1] = p end
        local sy = top+0.04
        for i, p in ipairs(steps) do
            local col = p.done and C.mint or C.muted
            local label = p.slots.." slots   "..(p.cost == 0 and "included" or "$"..p.cost)
            cv.poly(circle(tx+0.008, sy+0.012+(i-1)*0.034, 0.007, 12), p.done and C.mint or C.faint)
            cv.text(label, tx+0.024, sy+(i-1)*0.034, 0.02, col, 0, F.semi, x+w-tx-0.04)
            if p.done and p.slots == c.capacity then
                cv.text("current", x+w-0.02, sy+(i-1)*0.034, 0.018, C.mintSoft, 2, F.semi)
            end
        end
    elseif v.tab == "licences" then
        cv.text("HOW PASSES WORK", x+0.02, top+0.012, 0.0175, C.muted, 0, F.semi)
        local lines = {"Each pass lasts 7 game days from purchase.",
            "Buying a higher tier replaces your pass at full price.",
            "Keeping a fish needs its tier: Shore, Coastal or Offshore."}
        for i, s in ipairs(lines) do cv.text(s, x+0.02, top+0.04+(i-1)*0.03, 0.02, C.text, 0, F.body, w-0.04) end
    end
end

-- Screens --------------------------------------------------------------------------------
-- Leonida confirm card: how long the current confirm has been open, and a colour per line.
local confirmSince
local function confirmAge(tick)
    confirmSince = confirmSince or tick
    return tick-confirmSince
end
local function lineColour(s, i)
    local l = s:lower()
    if l:find("bonus", 1, true) then return C.gold end
    if l:find("count", 1, true) and l:find("toward", 1, true) then return C.mint end
    if l:find("pays saved", 1, true) or l:find("saved for", 1, true) then return C.warn end
    if l:find("stays unpaid", 1, true) then return C.warn end
    if l:find("wallet", 1, true) then return C.ok end
    return i == 1 and C.coral or C.muted
end

-- Leonida THIS SALE column beside the fish list (trip builds): what the marked fish do to the
-- orders, any saved purchase and the wallet, from the counter's cached T.saleLines preview.
local SIDE = 0.32
local function saleColumn(cv, o, v, sx, top, sw, h)
    local st = v.status or {}
    cv.rect(sx, top-0.004, sw, h+0.008, alpha(C.row, 0xd0))
    if o.dealer then cv.rect(sx, top-0.004, sw, 0.003, C.coral)
    else for i, c in ipairs(V.SUNSET) do cv.rect(sx+(i-1)*sw/3, top-0.004, sw/3, 0.003, c) end end
    cv.text("THIS SALE", sx+0.018, top+0.014, 0.022, C.white, 0, F.bold)
    local lines, n = st.preview, st.selected or 0
    if not lines or n == 0 then
        cv.text("Mark fish to see what", sx+0.018, top+0.058, 0.0185, C.muted, 0, F.body, sw-0.036)
        cv.text("this sale pays and completes.", sx+0.018, top+0.086, 0.0185, C.muted, 0, F.body, sw-0.036)
        return
    end
    -- Summary: how many fish and what they fetch, then what the sale does.
    cv.text(n == 1 and "1 FISH" or n.." FISH", sx+0.018, top+0.052, 0.018, C.muted, 0, F.semi)
    cv.text("$"..(st.total or 0), sx+sw-0.018, top+0.044, 0.03, C.gold, 2, F.bold)
    cv.rect(sx+0.018, top+0.086, sw-0.036, 0.0012, C.faint)
    local ly, cash = top+0.1, nil
    for i, s in ipairs(lines) do
        local amount = s:match("^Then pays %$([%d,]+) into your wallet")
        if amount then cash = amount
        elseif i <= 6 then
            -- "Order complete: bonus +$160" → label left, amount right in the line's colour.
            local label, amount2 = s:match("^(.-):?%s*([%+%-]%$[%d,]+)$")
            if label then label = label:gsub("^Pays saved ", "Saved: ") end
            local mark = lineColour(s, 2)
            s = s:gsub(" count toward ", " for ")
            cv.poly(circle(sx+0.024, ly+0.011, 0.005, 12), mark)
            if label and amount2 then
                local aw = cv.text(amount2, sx+sw-0.018, ly, 0.0185, mark, 2, F.bold)
                cv.text(label, sx+0.038, ly, 0.0175, C.text, 0, F.body, sw-0.07-aw)
            else
                cv.text(s, sx+0.038, ly, 0.0175, C.text, 0, F.body, sw-0.05)
            end
            ly = ly+0.03
        end
    end
    if cash then
        local by = top+h-0.075
        cv.rect(sx+0.018, by-0.008, sw-0.036, 0.0015, C.faint)
        cv.text("TO YOUR WALLET", sx+0.018, by+0.004, 0.0155, C.muted, 0, F.semi)
        cv.text("+$"..cash, sx+0.018, by+0.026, 0.036, C.ok, 0, F.bold, sw-0.036)
    end
end

-- UI01: the Dealer 9 Jobs tab, read-only: the current job, the later stages and the bid.
local function jobsPanel(cv, v, top, h)
    local j, x, w = v.jobs, G.x+0.024, G.w-0.048
    cv.text("YOUR JOB", x, top+0.012, 0.0175, C.muted, 0, F.semi)
    cv.text((j.rank.."  ·  bids "..j.bid.."%"):upper(), x+w, top+0.012, 0.0175, C.gold, 2, F.bold)
    local y = top+0.04
    if j.active then
        local bw = cv.text("+$"..j.active.bonus, x+w, y, 0.028, C.gold, 2, F.bold)
        cv.text(j.active.name:upper(), x, y, 0.028, C.white, 0, F.bold, w-bw-0.02)
        y = y+0.038
        for _, f in ipairs(j.active.fish) do
            local cw = cv.text(f.have.." / "..f.need, x+w, y, 0.019, f.have >= f.need and C.ok or C.muted, 2, F.semi)
            cv.text(f.name, x, y, 0.019, C.text, 0, F.body, w-cw-0.02)
            y = y+0.026
        end
    else
        cv.text(j.state or "", x, y, 0.024, C.text, 0, F.semi, w)
        y = y+0.038
    end
    cv.rect(x, y+0.006, w, 0.0012, C.faint)
    cv.text("JOB STAGES", x, y+0.016, 0.0175, C.muted, 0, F.semi)
    y = y+0.044
    for _, s in ipairs(j.stages) do
        local open = s.left == 0
        local rw = cv.text(open and "OPEN" or "after "..s.left..(s.left == 1 and " job" or " jobs"), x+w, y, 0.018,
            open and C.ok or C.dim, 2, F.bold)
        cv.text(s.stage.."   "..s.names, x, y, 0.018, open and C.text or C.dim, 0, F.body, w-rw-0.02)
        y = y+0.026
    end
    cv.text("Bid rate on job and endangered fish. Other poached fish: 80% of list.", x, top+h-0.028, 0.0165,
        C.muted, 0, F.body, w)
end

local function listScreen(cv, o, v, y)
    local top = y
    local listH = G.rows*(G.row+G.gap)-G.gap
    local x, w = G.x, G.w
    local side = o.theme == "Leonida" and v.tab == "sell" and CREDIT == "UNPAID CASH"
    if side then
        saleColumn(cv, o, v, x+w-SIDE, top, SIDE, listH)
        w = w-SIDE-0.012
    end
    cv.rect(x, top-0.004, w, listH+0.008, alpha(C.panel, 0xb0))
    local verb, dimA
    if v.jobs then
        jobsPanel(cv, v, top, listH)
    elseif #v.rows == 0 then
        emptyState(cv, v, top, listH)
    else
        local first, last, at, pinned = window(v)
        for i = first, last do
            local r = v.rows[i]
            local ry = top+(i-first)*(G.row+G.gap)
            rowAt(cv, o, v, r, x, ry, w, G.row, r.id == v.focus, side)
        end
        local used = (last-first+1)*(G.row+G.gap)
        if pinned then
            local r = v.rows[pinned]
            rowAt(cv, o, v, r, x, top+used, w, G.row, r.id == v.focus, side)
            used = used+G.row+G.gap
        end
        v._more = {up=first > 1, down=last < (pinned and pinned-1 or #v.rows)}
        local f = v.rows[at]
        verb, dimA = f and (f.verb or "Select"), f and not f.enabled
        if last-first+1 < G.rows and not side then extras(cv, v, top+used+0.004, top+listH) end
        v._index = at
    end
    -- Footer: notice, or the tab's summary.
    w = G.w
    local fy = top+listH+G.pad
    cv.rect(x, fy, w, G.footer, C.chip)
    local st = v.status or {}
    if v.notice then
        cv.rect(x, fy, 0.006, G.footer, C.warn)
        cv.poly(circle(x+0.03, fy+G.footer/2, 0.012, 16), C.warn)
        cv.text("!", x+0.03, fy+G.footer/2-0.013, 0.021, C.navy, 1, F.bold)
        cv.mid(v.notice, x+0.052, fy, G.footer, 0.021, C.cream, 0, F.semi, w-0.16)
    elseif v.empty and #v.rows > 0 then
        cv.mid(v.empty..". Try another Club supplier.", x+0.02, fy, G.footer, 0.0195, C.muted, 0, F.body, w-0.16)
    elseif v.tab == "sell" and (st.legal or 0) > 0 then
        cv.mid(("MARKED %d OF %d"):format(st.selected or 0, st.legal or 0), x+0.02, fy, G.footer, 0.0205, C.muted, 0, F.semi)
        local tw = cv.width("TOTAL", 0.0205, F.semi)
        cv.mid("+$"..(st.total or 0), x+0.4, fy, G.footer, 0.03, (st.selected or 0) > 0 and C.mint or C.dim, 2, F.bold)
        cv.mid("TOTAL", x+0.4-cv.width("+$"..(st.total or 0), 0.03, F.bold)-tw-0.012, fy, G.footer, 0.0205, C.muted, 0, F.semi)
    elseif v.tab == "licences" then
        cv.mid("Prices come from your Club credit.", x+0.02, fy, G.footer, 0.0195, C.muted, 0, F.body, w-0.16)
    elseif v.tab == "jobs" then
        cv.mid("Accept and skip jobs on your phone.", x+0.02, fy, G.footer, 0.0195, C.muted, 0, F.body, w-0.16)
    elseif v.tab == "cooler" then
        cv.mid("Upgrades survive pass expiry.", x+0.02, fy, G.footer, 0.0195, C.muted, 0, F.body, w-0.16)
    else
        cv.mid("Mark fish, then choose Sell.", x+0.02, fy, G.footer, 0.0195, C.muted, 0, F.body, w-0.16)
    end
    if #v.rows > G.rows and v._index then
        local iw = cv.mid(v._index.." / "..#v.rows, x+w-0.02, fy, G.footer, 0.019, C.muted, 2, F.semi)
        local ax = x+w-0.035-iw
        tri(cv, ax, fy+G.footer*0.33, 0.008, true, v._more.up and C.coral or C.faint)
        tri(cv, ax, fy+G.footer*0.67, 0.008, false, v._more.down and C.coral or C.faint)
    end
    local items = {}
    if verb then items[#items+1] = {glyph="a", label=verb, dim=dimA} end
    items[#items+1] = {glyph="b", label="Close"}
    items[#items+1] = {glyph="tabs", label="Tabs"}
    if #v.rows > 1 then items[#items+1] = {glyph="move", label="Move"} end
    return fy+G.footer+G.pad, items
end

local function card(cv, top, h, accent)
    local x, w = G.x+0.05, G.w-0.1
    cv.rect(x, top, w, h, C.header)
    cv.rect(x, top, w, 0.006, accent)
    cv.frame(x, top, w, h, C.outline, 0.0015)
    return x, w
end

local function arrow(cv, x, cy, len, c)
    cv.rect(x, cy-0.002, len-0.008, 0.004, c)
    cv.poly({x+len-0.012, cy-0.009, x+len, cy, x+len-0.012, cy+0.009}, c)
end

local function confirmScreen(cv, o, v, y, listBottom)
    cv.rect(G.x, y-0.004, G.w, listBottom-y+0.004, C.shade)
    local of = v.offer or {kind="sell", before=0, after=0, lines=v.info}
    local lines = of.lines or {}
    local shown = math.min(#lines, 6)
    local h = 0.075+shown*0.032+0.095+0.03
    local top = y+math.max(0.01, (listBottom-y-h)/2)
    local x, w = card(cv, top, h, C.coral)
    local title = of.kind == "sell" and "CONFIRM SALE" or of.kind == "pass" and "CONFIRM PASS" or "CONFIRM UPGRADE"
    cv.text(title, x+0.025, top+0.02, 0.031, C.coral, 0, F.bold)
    local ly = top+0.066
    local leonida = o.theme == "Leonida"
    -- Leonida: the lines appear one after another inside the existing confirm delay (300 ms, see
    -- counter.lua CONFIRM_DELAY_MS), each with a marker coloured by what it means.
    local age = leonida and math.type(o.tick) == "integer" and confirmAge(o.tick) or nil
    for i = 1, shown do
        local s = lines[i]
        if i == shown and #lines > shown then s = "+ "..(#lines-shown+1).." more" end
        s = s:gsub("^%s+", "")
        if leonida then
            local fade = age and math.min(1, math.max(0, (age-(i-1)*45)/90)) or 1
            local mark = lineColour(s, i)
            local a = math.floor(0x30+(0xff-0x30)*fade)
            cv.poly(circle(x+0.036, ly+0.012, 0.0055, 12), alpha(mark, a))
            cv.text(s, x+0.052, ly, 0.0215, alpha(i == 1 and C.white or C.text, a), 0, F.body, w-0.08)
        else
            cv.text(s, x+0.03, ly, 0.0215, i == 1 and C.white or C.text, 0, F.body, w-0.06)
        end
        ly = ly+0.032
    end
    if leonida and age then
        -- The confirm prompt is live once this bar is full.
        local f = math.min(1, age/300)
        cv.rect(x+0.025, ly+0.002, (w-0.05)*f, 0.003, C.coral)
    end
    cv.rect(x+0.025, ly+0.006, w-0.05, 0.0015, C.faint)
    if of.cash then
        -- E04 story-money sale: Club credit does not move. Cash is owed until the wallet confirms.
        cv.text("CASH TO YOU", x+0.025, ly+0.02, 0.0165, C.muted, 0, F.semi)
        local cy = ly+0.06
        cv.text("+$"..of.cash, x+0.025, cy-0.02, 0.032, C.mint, 0, F.bold)
        cv.text("Club credit stays $"..of.before, x+w-0.025, cy-0.017, 0.02, C.muted, 2, F.semi)
        return {{glyph="a", label=v.ready == false and "Confirm (release first)" or "Confirm", dim=v.ready == false},
            {glyph="b", label="Cancel"}}
    end
    cv.text(CREDIT, x+0.025, ly+0.02, 0.0165, C.muted, 0, F.semi)
    local cy = ly+0.06
    local bw = cv.text("$"..of.before, x+0.025, cy-0.02, 0.032, C.text, 0, F.bold)
    arrow(cv, x+0.025+bw+0.016, cy, 0.05, C.muted)
    cv.text("$"..of.after, x+0.025+bw+0.082, cy-0.02, 0.032, of.after >= of.before and C.mint or C.gold, 0, F.bold)
    local delta = of.after-of.before
    cv.text((delta >= 0 and "+$" or "-$")..math.abs(delta), x+w-0.025, cy-0.017, 0.026,
        delta >= 0 and C.mint or C.gold, 2, F.bold)
    return {{glyph="a", label=v.ready == false and "Confirm (release first)" or "Confirm", dim=v.ready == false},
        {glyph="b", label="Cancel"}}
end

local function pendingScreen(cv, o, v, y, listBottom)
    cv.rect(G.x, y-0.004, G.w, listBottom-y+0.004, C.shade)
    local top = y+0.1
    local x, w = card(cv, top, 0.13, C.mint)
    cv.text("SAVING TO YOUR CLUB LEDGER", x+w/2, top+0.03, 0.028, C.white, 1, F.bold, w-0.04)
    local n = ((o.tick or 0)//250) % 4
    for i = 0, 2 do
        cv.poly(circle(x+w/2-0.03+i*0.03, top+0.092, 0.008, 12), i < n and C.mint or C.faint)
    end
    return {}
end

local function resultScreen(cv, o, v, y, listBottom)
    cv.rect(G.x, y-0.004, G.w, listBottom-y+0.004, C.shade)
    local lines = v.receiptLines or {}
    local shown = math.min(#lines, 6)
    local h = 0.12+shown*0.03+0.05
    local top = y+math.max(0.01, (listBottom-y-h)/2)
    local accent = v.outcome == "ok" and C.ok or v.outcome == "failed" and C.bad or C.warn
    local x, w = card(cv, top, h, accent)
    local cx, cy = x+0.045, top+0.05
    cv.poly(circle(cx, cy, 0.022, 22), accent)
    if v.outcome == "ok" then
        cv.line(cx-0.011, cy+0.001, cx-0.003, cy+0.009, 0.005, C.navy)
        cv.line(cx-0.004, cy+0.009, cx+0.012, cy-0.009, 0.005, C.navy)
    elseif v.outcome == "failed" then
        cv.line(cx-0.009, cy-0.009, cx+0.009, cy+0.009, 0.005, C.navy)
        cv.line(cx-0.009, cy+0.009, cx+0.009, cy-0.009, 0.005, C.navy)
    else
        cv.text("!", cx, cy-0.016, 0.026, C.navy, 1, F.bold)
    end
    cv.text(v.outcome == "ok" and "RECEIPT" or v.outcome == "failed" and "NOT SAVED" or "NOT CONFIRMED",
        x+0.08, top+0.022, 0.017, C.muted, 0, F.semi)
    cv.text(v.info[1] or "", x+0.08, top+0.042, 0.029, C.white, 0, F.bold, w-0.1)
    local ly = top+0.095
    for i = 1, shown do
        cv.text(lines[i]:gsub("^%s+", ""), x+0.08, ly, 0.021, C.text, 0, F.body, w-0.11)
        ly = ly+0.03
    end
    cv.text(v.info[2] or "", x+0.08, ly+0.012, 0.0175, C.muted, 0, F.semi, w-0.11)
    return {{glyph="a", label="Continue"}}
end

-- Dot's dialogue at the same counter.
local function talkScreen(cv, o, v, y, listBottom)
    local x, w = G.x, G.w
    local top = y
    local info = v.info or {}
    cv.rect(x, top-0.004, w, listBottom-top+0.004, alpha(C.panel, 0xb0))
    local speaker = info[1] or ""
    cv.rect(x, top, 0.006, 0.05, C.coral)
    cv.mid(speaker:upper(), x+0.02, top, 0.05, 0.027, C.coral, 0, F.bold, w-0.04)
    local ly = top+0.06
    for i = 2, math.min(#info, 9) do
        cv.text(info[i], x+0.02, ly, 0.0215, C.text, 0, F.body, w-0.04)
        ly = ly+0.031
    end
    ly = ly+0.01
    for _, r in ipairs(v.rows or {}) do
        if ly+0.05 > listBottom then break end
        local focus = r.id == v.focus
        cv.rect(x, ly, w, 0.046, focus and C.rowFocus or C.row)
        if focus then cv.rect(x, ly, 0.006, 0.046, C.coral) end
        cv.mid(r.label, x+0.03, ly, 0.046, 0.022, r.enabled == false and C.muted or C.white, 0, F.body, w-0.06)
        ly = ly+0.052
    end
    local items = {}
    -- "A   next      B   later": alternate keys and labels split on wide gaps.
    local parts = {}
    -- Quest hints also come as "A next · B skip" and "A or B close".
    local hint = (v.hint or ""):gsub("%s*·%s*", "   "):gsub("A%s+or%s+B%s+(%S+)", "A   %1   B   %1")
    for p in (hint.."   "):gmatch("(.-)%s%s+") do if p ~= "" then parts[#parts+1] = p end end
    local i = 1
    while i <= #parts do
        local k = parts[i]:match("^([AB])$")
        if k and parts[i+1] then
            items[#items+1] = {glyph=k:lower(), label=parts[i+1]:gsub("^%l", string.upper)}
            i = i+2
        else
            local key, rest = parts[i]:match("^([AB])%s+(.+)$")
            if key then items[#items+1] = {glyph=key:lower(), label=rest:gsub("^%l", string.upper)} end
            i = i+1
        end
    end
    if #(v.rows or {}) > 1 then items[#items+1] = {glyph="move", label="Choose"} end
    return items
end

-- The approach card at a closed counter.
local function closedCard(cv, o, v)
    local x, w = G.x, 0.58
    local items = {}
    if v.hint then items[#items+1] = {glyph="right", label="Browse Tackle & Supply"} end
    if v.talk then items[#items+1] = {glyph="left", label=v.talk} end
    local n = #items
    local h = 0.07+n*0.044+(v.notice and 0.04 or 0)+(not v.hint and v.prompt and 0.04 or 0)+0.012
    local top = 0.64-h
    cv.rect(x, top, w, h, C.panel)
    cv.rect(x, top, 0.006, h, C.coral)
    sun(cv, x+0.04, top+0.045, 0.019)
    cv.text((o.shop or "Tackle & Supply"):upper(), x+0.075, top+0.012, 0.03, C.white, 0, F.bold, w-0.1)
    cv.text((o.site or ""):upper(), x+0.076, top+0.048, 0.0165, C.mintSoft, 0, F.semi, w-0.1)
    local ly = top+0.075
    if not v.hint and v.prompt then
        cv.mid(v.prompt, x+0.025, ly, 0.036, 0.021, C.warn, 0, F.semi, w-0.05)
        ly = ly+0.04
    end
    for _, it in ipairs(items) do
        glyph(cv, o, it.glyph, x+0.025, ly+0.02, 0.03)
        cv.mid(it.label, x+0.075, ly, 0.04, 0.022, C.white, 0, F.semi, w-0.1)
        ly = ly+0.044
    end
    if v.notice then cv.mid(v.notice, x+0.025, ly, 0.036, 0.019, C.cream, 0, F.body, w-0.05) end
    if o.marker then
        cv.text("PgUp  hide map dot", x+w-0.016, top+0.014, 0.016, C.muted, 2, F.semi)
    end
end

-- Builds the command list for one frame of the counter view.
function V.layout(v, o)
    o = o or {}
    theme(o)
    if type(v) ~= "table" or v.screen ~= "confirm" then confirmSince = nil end
    local cv = canvas(o)
    if type(v) ~= "table" then return cv.out end
    if v.screen == "closed" then
        if v.prompt or v.hint or v.talk then closedCard(cv, o, v) end
        return cv.out
    end
    local y = G.y
    header(cv, o, y)
    y = y+G.header+G.pad
    local listTop
    if v.screen == "talk" then
        listTop = y
    else
        status(cv, v, y)
        y = y+G.status+G.pad
        if v.tabs then tabs(cv, o, v, y); y = y+G.tabs+G.pad end
        listTop = y
    end
    local listBottom = listTop+G.rows*(G.row+G.gap)-G.gap+G.pad+G.footer
    local items
    if v.screen == "list" then
        local _, it = listScreen(cv, o, v, listTop)
        items = it
    elseif v.screen == "confirm" then items = confirmScreen(cv, o, v, listTop, listBottom)
    elseif v.screen == "pending" then items = pendingScreen(cv, o, v, listTop, listBottom)
    elseif v.screen == "result" then items = resultScreen(cv, o, v, listTop, listBottom)
    elseif v.screen == "talk" then
        -- Fit the card to Dot's lines and choices, within the list screen's height.
        local most = listTop+G.status+G.pad+G.tabs+G.pad+G.rows*(G.row+G.gap)-G.gap+G.pad+G.footer
        local lines = math.max(0, math.min(#(v.info or {}), 9)-1)
        listBottom = math.min(most, listTop+0.07+lines*0.031+#(v.rows or {})*0.052+0.012)
        items = talkScreen(cv, o, v, listTop, listBottom)
    else items = {} end
    local py = listBottom+G.pad
    cv.rect(G.x, py, G.w, G.prompts, C.panel)
    prompts(cv, o, items or {}, G.x+0.02, py, G.prompts)
    return cv.out
end

-- N04b: a hovering point over the counter in the world, like the game's own shop icons, drawn
-- while the player walks up. o = {aspect=, x= (height units), y=, distance= metres, near=bool,
-- tick=, measure=}. A coral disc with a fish, a pointer, and the shop's name and distance.
function V.pin(o)
    theme(o)
    local cv = canvas(o)
    local d = math.max(0, o.distance or 0)
    local r = 0.017+0.009*math.max(0, 1-d/90)
    local x, y = o.x, o.y+0.004*math.sin((o.tick or 0)/320)-r*1.9
    cv.poly(circle(x, y+0.003, r*1.12, 24), C.shade)
    cv.poly({x-r*0.55, y+r*0.75, x+r*0.55, y+r*0.75, x, y+r*1.55}, C.coral)
    cv.poly(circle(x, y, r*1.06, 24), C.cream)
    cv.poly(circle(x, y, r*0.92, 24), C.coral)
    -- The fish: an oval body, a forked tail and an eye.
    local body = {}
    for i = 0, 15 do
        local a = 2*math.pi*i/16
        body[#body+1] = x+r*0.12+r*0.46*math.cos(a); body[#body+1] = y+r*0.27*math.sin(a)
    end
    cv.poly(body, C.cream)
    cv.poly({x-r*0.28, y, x-r*0.62, y-r*0.3, x-r*0.54, y, x-r*0.62, y+r*0.3}, C.cream)
    cv.poly(circle(x+r*0.36, y-r*0.06, r*0.07, 8), C.navy)
    local label = (o.shop or "Tackle & Supply"):upper()
    local sub = o.near and "Fishing Club counter" or ("%d m"):format(math.floor(d+0.5))
    local size, subSize = 0.0175, 0.0165
    local w = math.max(cv.width(label, size, F.bold), cv.width(sub, subSize, F.semi))+0.024
    local top = y+r*1.7
    cv.box(x-w/2, top, w, 0.05, 0.008, C.panel)
    cv.text(label, x, top+0.005, size, C.white, 1, F.bold)
    cv.text(sub, x, top+0.026, subSize, o.near and C.mintSoft or C.muted, 1, F.semi)
    return cv.out
end

-- Bottom of everything layout draws for a list screen, for tests.
function V.bottom()
    return G.y+G.header+G.pad+G.status+G.pad+G.tabs+G.pad+G.rows*(G.row+G.gap)-G.gap+G.pad+G.footer+G.pad+G.prompts
end

-- Issues a command list through vh.draw (or a stand-in with the same functions).
function V.paint(list, draw, aspect)
    aspect = aspect or 16/9
    for _, c in ipairs(list) do
        local k = c[1]
        if k == "rect" then draw.rect(c[2]/aspect, c[3], c[4]/aspect, c[5], c[6])
        elseif k == "text" then draw.text(c[2], c[3]/aspect, c[4], c[5], c[6], c[7], c[8])
        elseif k == "line" then draw.line(c[2]/aspect, c[3], c[4]/aspect, c[5], c[6], c[7])
        elseif k == "poly" then
            local pts = {}
            for i, p in ipairs(c[2]) do pts[i] = i % 2 == 1 and p/aspect or p end
            draw.poly(pts, c[3])
        end
    end
end

return V
