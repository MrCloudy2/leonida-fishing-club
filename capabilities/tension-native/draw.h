// F05b · Drawing side: a View becomes a small list of rectangles and text items.
//
// The list mirrors the ViceHook 0.9.x overlay primitives (drawRect, drawText: coordinates
// are 0..1 of the window, origin top left, text size a fraction of window height, rgba
// 0xRRGGBBAA). layout() sees only the View and the screen size, never samples, so data
// collection and drawing stay separate. It is pure and deterministic: the same View and
// screen give the same list, so an unchanged cue gives an unchanged list, and the
// overlay skips its repaint (ViceHook compares the list with the previous frame).
//
// Legibility without color: every item uses the same foreground color. Direction is a
// shape (up triangles, down triangles, a square) plus a word. Detail (chevron count, bar,
// peak mark) is size and position. There is no zone, tick, frame, threshold mark or
// countdown. Hidden views draw nothing.
#pragma once
#include <cstdint>
#include <cstdio>
#include <cstring>
#include "cue.h"

namespace f05b {

enum class Kind : uint8_t { Rect, Text };

struct Item {
    Kind kind;
    float x, y, w, h;   // text: x, y, unused, size (fraction of window height)
    uint32_t rgba;
    int align;          // text: 0 left, 1 centre, 2 right
    char text[24];      // ASCII only, so the GDI fallback under Wine has every glyph
    bool operator==(const Item& o) const {
        return kind == o.kind && x == o.x && y == o.y && w == o.w && h == o.h && rgba == o.rgba &&
               align == o.align && std::strcmp(text, o.text) == 0;
    }
};

struct DrawList {
    static constexpr int kMax = 64;
    Item items[kMax];
    int n = 0;
    void clear() { n = 0; }
    bool rect(float x, float y, float w, float h, uint32_t rgba) {
        if (n == kMax) return false;
        Item& it = items[n++];
        it = Item{Kind::Rect, x, y, w, h, rgba, 0, {0}};
        return true;
    }
    bool text(const char* s, float x, float y, float size, uint32_t rgba, int align) {
        if (n == kMax) return false;
        Item& it = items[n++];
        it = Item{Kind::Text, x, y, 0, size, rgba, align, {0}};
        std::snprintf(it.text, sizeof it.text, "%s", s);
        return true;
    }
    bool operator==(const DrawList& o) const {
        if (n != o.n) return false;
        for (int i = 0; i < n; ++i) if (!(items[i] == o.items[i])) return false;
        return true;
    }
    bool operator!=(const DrawList& o) const { return !(*this == o); }
};

constexpr uint32_t kInk = 0xF4F3EEFF;       // the one foreground color for every state
constexpr uint32_t kBackdrop = 0x0E1012C0;  // dark, 75% opaque, for contrast on bright water or sky

struct Style {
    // Panel anchor: right edge and vertical centre as fractions of the window. The default
    // keeps clear of the minimap and ViceHook toasts (bottom left), subtitles (bottom
    // centre) and the 5% title-safe border. Not verified against the game's own prompts.
    float right = 0.93f, middle = 0.40f;
    float scale = 1.0f;          // player text scale; 1.0 meets 26 px body height at 1080p
    bool show_reason = false;    // analyst previews only: name the reason a cue is hidden
};

// Layout units: 1 u = 1/1080 of the window height, so the panel keeps its proportions
// at every resolution and aspect ratio.
constexpr float kTextU = 26.0f;     // XAG 101 console minimum body height at 1080p
constexpr float kSmallU = 26.0f;    // the secondary line keeps the same minimum
constexpr float kPad = 14.0f;
constexpr float kGlyphW = 46.0f;
constexpr float kRowH = 56.0f;
constexpr float kBarW = 300.0f, kBarH = 16.0f;
constexpr float kPanelW = 340.0f;  // glyph, word and value; the peak line fits in Segoe UI and the preview font

struct Geometry {
    float u, ux;     // one unit as a fraction of height and of width
    float half_px;   // half a pixel as a fraction of height
};

inline Geometry geometry(int w, int h, const Style& st) {
    return {st.scale / 1080.0f, st.scale * static_cast<float>(h) / 1080.0f / static_cast<float>(w),
            0.5f / static_cast<float>(h)};
}

// A filled triangle as horizontal strips (overlays have no polygon primitive).
inline void triangle(DrawList& out, const Geometry& g, float cx, float top, float wu, float hu, bool up, int rows,
                     uint32_t ink) {
    for (int r = 0; r < rows; ++r) {
        const float frac = (static_cast<float>(r) + 1.0f) / static_cast<float>(rows);   // 1/rows .. 1
        const float width = wu * (up ? frac : (1.0f + 1.0f / rows - frac));
        const float y = top + hu * static_cast<float>(r) / static_cast<float>(rows);
        // Each strip reaches 0.5 px into the next, so rounding never opens a gap between them.
        out.rect((cx - width / 2) * g.ux, y * g.u, width * g.ux, hu / static_cast<float>(rows) * g.u + g.half_px, ink);
    }
}

// An open chevron (^ or v) as pairs of strips: two arms meeting at the apex.
inline void chevron(DrawList& out, const Geometry& g, float cx, float top, float wu, float hu, float arm, bool up,
                    int rows, uint32_t ink) {
    for (int r = 0; r < rows; ++r) {
        const float yf = (static_cast<float>(r) + 0.5f) / static_cast<float>(rows);
        const float off = (up ? yf : 1.0f - yf) * (wu - arm) / 2;
        const float y = top + hu * static_cast<float>(r) / static_cast<float>(rows);
        const float sh = hu / static_cast<float>(rows) * g.u + g.half_px;
        out.rect((cx - off - arm / 2) * g.ux, y * g.u, arm * g.ux, sh, ink);
        if (off * 2 >= arm) out.rect((cx + off - arm / 2) * g.ux, y * g.u, arm * g.ux, sh, ink);
    }
}

// Strip count from the triangle's pixel height: smooth enough at 4K, few items at 720p.
inline int strips(float hu, int h, float scale, int most = 12) {
    const float px = hu * scale * static_cast<float>(h) / 1080.0f;
    int rows = static_cast<int>(px / 3.0f);
    return rows < 4 ? 4 : rows > most ? most : rows;
}

inline float panel_height(const View& v) {
    float hu = kRowH + 2 * kPad;
    if (v.has_level) hu += kBarH + 12.0f;
    if (v.has_peak) hu += kSmallU + 8.0f;
    return hu;
}

inline void layout(const View& v, int w, int h, const Style& st, DrawList& out) {
    out.clear();
    const Geometry g = geometry(w, h, st);
    // Work in units with origin at the window's top left: x in "width units" (ux), y in u.
    const float right_u = st.right / g.ux, mid_u = st.middle / g.u;
    if (!v.shown) {
        if (st.show_reason) {
            char line[24];
            std::snprintf(line, sizeof line, "HIDDEN: %s", name(v.reason));
            for (char* c = line; *c; ++c) if (*c >= 'a' && *c <= 'z') *c = static_cast<char>(*c - 32);
            out.text(line, (right_u - kPanelW) * g.ux, (mid_u - kTextU / 2) * g.u, kTextU * g.u, kInk & 0xFFFFFF80u, 0);
        }
        return;
    }
    const float hu = panel_height(v);
    const float left = right_u - kPanelW, top = mid_u - hu / 2;
    out.rect(left * g.ux, top * g.u, kPanelW * g.ux, hu * g.u, kBackdrop);

    // Direction glyph: 1-3 chevrons up or down, or one square. Size, count and orientation
    // carry the meaning; the word beside it repeats it.
    const float gx = left + kPad + kGlyphW / 2, gy = top + kPad;
    if (v.dir == Dir::Steady) {
        const float s = 26.0f;
        out.rect((gx - s / 2) * g.ux, (gy + (kRowH - s) / 2) * g.u, s * g.ux, s * g.u, kInk);
    } else {
        const bool up = v.dir == Dir::Rising;
        const int count = v.strength < 1 ? 1 : v.strength;
        if (v.strength == 0) {          // basic tiers: one large triangle, direction only
            triangle(out, g, gx, gy + 8.0f, 44.0f, 40.0f, up, strips(40.0f, h, st.scale), kInk);
        } else {                         // open chevrons stacked, 1 to 3, the same size each
            const float ch = 14.0f, gap = 4.0f;
            const float total = count * ch + (count - 1) * gap;
            float y = gy + (kRowH - total) / 2;
            for (int i = 0; i < count; ++i, y += ch + gap)
                chevron(out, g, gx, y, 40.0f, ch, 9.0f, up, strips(ch, h, st.scale, 6), kInk);
        }
    }
    const char* word = v.dir == Dir::Rising ? "RISING" : v.dir == Dir::Easing ? "EASING" : "STEADY";
    const float tx = left + kPad + kGlyphW + 12.0f;
    out.text(word, tx * g.ux, (gy + (kRowH - kTextU) / 2) * g.u, kTextU * g.u, kInk, 0);
    float y = top + kPad + kRowH;
    if (v.has_level) {
        char num[8];
        std::snprintf(num, sizeof num, "%d", static_cast<int>(v.level * 100 + 0.5));
        out.text(num, (right_u - kPad) * g.ux, (gy + (kRowH - kTextU) / 2) * g.u, kTextU * g.u, kInk, 2);
        // Open bar: no frame, track, ticks or zones. Full width is the field's own maximum 1.0.
        const float bw = kPanelW - 2 * kPad;
        const float bx = left + kPad, by = y + 4.0f;
        const float fill = static_cast<float>(v.level) * bw;
        if (fill > 0) out.rect(bx * g.ux, by * g.u, fill * g.ux, kBarH * g.u, kInk);
        if (v.has_peak && v.peak > v.level) {
            const float px = bx + static_cast<float>(v.peak) * bw;
            out.rect((px - 2.0f) * g.ux, (by - 5.0f) * g.u, 4.0f * g.ux, (kBarH + 10.0f) * g.u, kInk);
        }
        y += kBarH + 12.0f;
    }
    if (v.has_peak && v.peak > v.level) {
        char line[24];
        const int64_t tenths = (v.peak_age_ms + 50) / 100;
        std::snprintf(line, sizeof line, "PEAK %d %d.%dS AGO", static_cast<int>(v.peak * 100 + 0.5),
                      static_cast<int>(tenths / 10), static_cast<int>(tenths % 10));
        out.text(line, (left + kPad) * g.ux, (y + 2.0f) * g.u, kSmallU * g.u, kInk, 0);
    }
}

}  // namespace f05b
