// F05b · Offline software rasterizer for previews and readability checks. Not for the game.
//
// Rectangles round their edges like ViceHook's software overlay path (int(x * W + 0.5)) and
// blend with the same 8-bit rounding. Text uses an original 5x7 bitmap font authored for
// this preview (ASCII capitals, digits and a few marks), scaled so its 9-row body is
// exactly the requested height. In the game ViceHook draws Segoe UI
// semibold with DirectWrite or GDI, so glyph shapes and widths differ from these previews.
// Backgrounds are procedural. No game asset, screenshot or font file is read.
//
// Integer arithmetic after layout keeps every frame byte-identical across runs.
#pragma once
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <string>
#include <vector>
#include "draw.h"

namespace f05b {

struct Canvas {
    int w = 0, h = 0;
    std::vector<uint8_t> px;   // RGB8, row major
    Canvas() = default;
    Canvas(int w_, int h_) : w(w_), h(h_), px(static_cast<size_t>(w_) * h_ * 3, 0) {}
    uint8_t* at(int x, int y) { return &px[(static_cast<size_t>(y) * w + x) * 3]; }
    const uint8_t* at(int x, int y) const { return &px[(static_cast<size_t>(y) * w + x) * 3]; }
    void fill(uint8_t r, uint8_t g, uint8_t b) {
        for (size_t i = 0; i < px.size(); i += 3) { px[i] = r; px[i + 1] = g; px[i + 2] = b; }
    }
};

inline void blend(uint8_t* d, uint32_t rgba) {
    const unsigned a = rgba & 0xFF;
    const unsigned c[3] = {(rgba >> 24) & 0xFF, (rgba >> 16) & 0xFF, (rgba >> 8) & 0xFF};
    for (int k = 0; k < 3; ++k) d[k] = static_cast<uint8_t>((c[k] * a + d[k] * (255 - a) + 127) / 255);
}

inline void fill_rect(Canvas& c, int x0, int y0, int x1, int y1, uint32_t rgba) {
    if (x0 < 0) x0 = 0;
    if (y0 < 0) y0 = 0;
    if (x1 > c.w) x1 = c.w;
    if (y1 > c.h) y1 = c.h;
    for (int y = y0; y < y1; ++y)
        for (int x = x0; x < x1; ++x) blend(c.at(x, y), rgba);
}

// ---- Font: original 5x7 glyphs, '#' is ink -------------------------------------------
struct Glyph { char ch; const char* rows[7]; };
constexpr Glyph kFont[] = {
    {'A', {".###.", "#...#", "#...#", "#####", "#...#", "#...#", "#...#"}},
    {'B', {"####.", "#...#", "#...#", "####.", "#...#", "#...#", "####."}},
    {'C', {".###.", "#...#", "#....", "#....", "#....", "#...#", ".###."}},
    {'D', {"####.", "#...#", "#...#", "#...#", "#...#", "#...#", "####."}},
    {'E', {"#####", "#....", "#....", "####.", "#....", "#....", "#####"}},
    {'F', {"#####", "#....", "#....", "####.", "#....", "#....", "#...."}},
    {'G', {".###.", "#...#", "#....", "#.###", "#...#", "#...#", ".####"}},
    {'H', {"#...#", "#...#", "#...#", "#####", "#...#", "#...#", "#...#"}},
    {'I', {"#####", "..#..", "..#..", "..#..", "..#..", "..#..", "#####"}},
    {'J', {"..###", "...#.", "...#.", "...#.", "...#.", "#..#.", ".##.."}},
    {'K', {"#...#", "#..#.", "#.#..", "##...", "#.#..", "#..#.", "#...#"}},
    {'L', {"#....", "#....", "#....", "#....", "#....", "#....", "#####"}},
    {'M', {"#...#", "##.##", "#.#.#", "#.#.#", "#...#", "#...#", "#...#"}},
    {'N', {"#...#", "##..#", "#.#.#", "#..##", "#...#", "#...#", "#...#"}},
    {'O', {".###.", "#...#", "#...#", "#...#", "#...#", "#...#", ".###."}},
    {'P', {"####.", "#...#", "#...#", "####.", "#....", "#....", "#...."}},
    {'Q', {".###.", "#...#", "#...#", "#...#", "#.#.#", "#..#.", ".##.#"}},
    {'R', {"####.", "#...#", "#...#", "####.", "#.#..", "#..#.", "#...#"}},
    {'S', {".####", "#....", "#....", ".###.", "....#", "....#", "####."}},
    {'T', {"#####", "..#..", "..#..", "..#..", "..#..", "..#..", "..#.."}},
    {'U', {"#...#", "#...#", "#...#", "#...#", "#...#", "#...#", ".###."}},
    {'V', {"#...#", "#...#", "#...#", "#...#", "#...#", ".#.#.", "..#.."}},
    {'W', {"#...#", "#...#", "#...#", "#.#.#", "#.#.#", "##.##", "#...#"}},
    {'X', {"#...#", "#...#", ".#.#.", "..#..", ".#.#.", "#...#", "#...#"}},
    {'Y', {"#...#", "#...#", ".#.#.", "..#..", "..#..", "..#..", "..#.."}},
    {'Z', {"#####", "....#", "...#.", "..#..", ".#...", "#....", "#####"}},
    {'0', {".###.", "#...#", "#..##", "#.#.#", "##..#", "#...#", ".###."}},
    {'1', {"..#..", ".##..", "..#..", "..#..", "..#..", "..#..", ".###."}},
    {'2', {".###.", "#...#", "....#", "...#.", "..#..", ".#...", "#####"}},
    {'3', {"####.", "....#", "....#", ".###.", "....#", "....#", "####."}},
    {'4', {"...#.", "..##.", ".#.#.", "#..#.", "#####", "...#.", "...#."}},
    {'5', {"#####", "#....", "####.", "....#", "....#", "#...#", ".###."}},
    {'6', {".###.", "#....", "#....", "####.", "#...#", "#...#", ".###."}},
    {'7', {"#####", "....#", "...#.", "..#..", ".#...", ".#...", ".#..."}},
    {'8', {".###.", "#...#", "#...#", ".###.", "#...#", "#...#", ".###."}},
    {'9', {".###.", "#...#", "#...#", ".####", "....#", "....#", ".###."}},
    {'.', {".....", ".....", ".....", ".....", ".....", ".##..", ".##.."}},
    {',', {".....", ".....", ".....", ".....", ".##..", "..#..", ".#..."}},
    {':', {".....", ".##..", ".##..", ".....", ".##..", ".##..", "....."}},
    {'-', {".....", ".....", ".....", "#####", ".....", ".....", "....."}},
    {'+', {".....", "..#..", "..#..", "#####", "..#..", "..#..", "....."}},
    {'/', {"....#", "....#", "...#.", "..#..", ".#...", "#....", "#...."}},
    {'(', {"...#.", "..#..", ".#...", ".#...", ".#...", "..#..", "...#."}},
    {')', {".#...", "..#..", "...#.", "...#.", "...#.", "..#..", ".#..."}},
    {'?', {".###.", "#...#", "....#", "...#.", "..#..", ".....", "..#.."}},
};

inline const Glyph* glyph(char ch) {
    if (ch >= 'a' && ch <= 'z') ch = static_cast<char>(ch - 32);
    for (const auto& g : kFont) if (g.ch == ch) return &g;
    return nullptr;   // space and anything unknown: blank cell
}

constexpr int kCellW = 6, kCellH = 9;   // 5x7 ink plus one column and two rows of space

// Body height in pixels, as ViceHook computes it (never under 6 px).
inline float text_px(float size, int h) { float p = size * static_cast<float>(h); return p < 6.f ? 6.f : p; }
// Size of one font cell in pixels: the 9-row body fills exactly the requested height.
inline float text_cell(float px) { return px / kCellH; }
inline int snap(float v) { return static_cast<int>(std::floor(v + 0.5f)); }
inline int text_width(const char* s, float cell) {
    const int n = static_cast<int>(std::strlen(s));
    return n ? snap((n * kCellW - 1) * cell) : 0;
}

// Nearest-neighbour scaling: each font pixel becomes a rectangle with rounded edges, so any
// body height is exact and strokes vary by at most one pixel.
inline void draw_text(Canvas& c, const char* s, int x, int y, float cell, uint32_t rgba) {
    for (int i = 0; s[i]; ++i) {
        const Glyph* g = glyph(s[i]);
        if (g)
            for (int r = 0; r < 7; ++r)
                for (int k = 0; k < 5; ++k)
                    if (g->rows[r][k] == '#') {
                        const int col = i * kCellW + k;
                        fill_rect(c, x + snap(col * cell), y + snap((r + 1) * cell), x + snap((col + 1) * cell),
                                  y + snap((r + 2) * cell), rgba);
                    }
    }
}

// The box a text item covers in pixels (preview font).
struct Box { int x0, y0, x1, y1; };
inline Box text_box(const Item& it, int w, int h) {
    const float px = text_px(it.h, h);
    const int tw = text_width(it.text, text_cell(px));
    int x = snap(it.x * w);
    if (it.align == 1) x -= tw / 2;
    else if (it.align == 2) x -= tw;
    const int y = snap(it.y * h);
    return {x, y, x + tw, y + snap(px)};
}
inline Box rect_box(const Item& it, int w, int h) {
    return {static_cast<int>(it.x * w + 0.5f), static_cast<int>(it.y * h + 0.5f),
            static_cast<int>((it.x + it.w) * w + 0.5f), static_cast<int>((it.y + it.h) * h + 0.5f)};
}

inline void paint(Canvas& c, const DrawList& list) {
    for (int i = 0; i < list.n; ++i) {
        const Item& it = list.items[i];
        if ((it.rgba & 0xFF) == 0) continue;
        if (it.kind == Kind::Rect) {
            const Box b = rect_box(it, c.w, c.h);
            fill_rect(c, b.x0, b.y0, b.x1, b.y1, it.rgba);
        } else {
            const Box b = text_box(it, c.w, c.h);
            draw_text(c, it.text, b.x0, b.y0, text_cell(text_px(it.h, c.h)), it.rgba);
        }
    }
}

// ---- Procedural backgrounds ------------------------------------------------------------
enum class Backdrop { Water, White, Black, Grey };

inline uint32_t mix32(uint32_t x) {
    x ^= x >> 16; x *= 0x7feb352dU; x ^= x >> 15; x *= 0x846ca68bU; x ^= x >> 16; return x;
}

// A bright sky over sunlit water with ripples and glints: a hard, original test scene.
inline void background(Canvas& c, Backdrop kind) {
    if (kind == Backdrop::White) { c.fill(255, 255, 255); return; }
    if (kind == Backdrop::Black) { c.fill(0, 0, 0); return; }
    if (kind == Backdrop::Grey) { c.fill(119, 119, 119); return; }
    const int horizon = c.h * 45 / 100;
    for (int y = 0; y < c.h; ++y) {
        uint8_t r, g, b;
        if (y < horizon) {
            const int t = y * 255 / horizon;            // pale sky brightening to the horizon
            r = static_cast<uint8_t>(150 + t * 100 / 255); g = static_cast<uint8_t>(190 + t * 55 / 255);
            b = static_cast<uint8_t>(235 + t * 15 / 255);
        } else {
            const int t = (y - horizon) * 255 / (c.h - horizon);
            r = static_cast<uint8_t>(40 + t * 20 / 255); g = static_cast<uint8_t>(110 - t * 50 / 255);
            b = static_cast<uint8_t>(140 - t * 60 / 255);
        }
        for (int x = 0; x < c.w; ++x) {
            uint8_t* p = c.at(x, y);
            p[0] = r; p[1] = g; p[2] = b;
            if (y >= horizon) {
                // ripple bands and sparse specular glints, from integer hashes only
                const int band = ((x * 7 + y * 31 + ((y * y) >> 7)) / (3 + (y - horizon) * 12 / (c.h - horizon + 1))) & 31;
                if (band < 4) { p[0] = static_cast<uint8_t>(p[0] + 60); p[1] = static_cast<uint8_t>(p[1] + 60); p[2] = static_cast<uint8_t>(p[2] + 60); }
                if ((mix32(static_cast<uint32_t>(y) * 92821u ^ static_cast<uint32_t>(x)) & 1023) < 6) { p[0] = p[1] = p[2] = 255; }
            }
        }
    }
}

// ---- Measures --------------------------------------------------------------------------
inline double linear(uint8_t v) {
    const double c = v / 255.0;
    return c <= 0.04045 ? c / 12.92 : std::pow((c + 0.055) / 1.055, 2.4);
}
inline double luminance(const uint8_t* p) { return 0.2126 * linear(p[0]) + 0.7152 * linear(p[1]) + 0.0722 * linear(p[2]); }
inline double contrast(double a, double b) { return a > b ? (a + 0.05) / (b + 0.05) : (b + 0.05) / (a + 0.05); }

inline uint64_t fnv64(const std::vector<uint8_t>& v) {
    uint64_t h = 1469598103934665603ULL;
    for (uint8_t b : v) { h ^= b; h *= 1099511628211ULL; }
    return h;
}

// ---- PNG with stored (uncompressed) deflate blocks: no zlib needed ----------------------
inline uint32_t crc32(const uint8_t* d, size_t n, uint32_t c = 0) {
    static uint32_t table[256];
    static bool init = false;
    if (!init) {
        for (uint32_t i = 0; i < 256; ++i) {
            uint32_t k = i;
            for (int j = 0; j < 8; ++j) k = k & 1 ? 0xEDB88320u ^ (k >> 1) : k >> 1;
            table[i] = k;
        }
        init = true;
    }
    c ^= 0xFFFFFFFFu;
    for (size_t i = 0; i < n; ++i) c = table[(c ^ d[i]) & 0xFF] ^ (c >> 8);
    return c ^ 0xFFFFFFFFu;
}

inline bool write_png(const std::string& path, const Canvas& c) {
    std::vector<uint8_t> raw;
    raw.reserve(static_cast<size_t>(c.h) * (c.w * 3 + 1));
    for (int y = 0; y < c.h; ++y) {
        raw.push_back(0);
        raw.insert(raw.end(), c.px.begin() + static_cast<long>(y) * c.w * 3, c.px.begin() + static_cast<long>(y + 1) * c.w * 3);
    }
    std::vector<uint8_t> z = {0x78, 0x01};
    uint32_t a = 1, b = 0;
    for (uint8_t v : raw) { a = (a + v) % 65521; b = (b + a) % 65521; }
    for (size_t off = 0; off < raw.size() || off == 0; off += 65535) {
        const size_t n = raw.size() - off < 65535 ? raw.size() - off : 65535;
        z.push_back(off + n >= raw.size() ? 1 : 0);
        z.push_back(n & 0xFF); z.push_back(n >> 8); z.push_back(~n & 0xFF); z.push_back((~n >> 8) & 0xFF);
        z.insert(z.end(), raw.begin() + static_cast<long>(off), raw.begin() + static_cast<long>(off + n));
        if (raw.empty()) break;
    }
    const uint32_t adler = (b << 16) | a;
    for (int s = 24; s >= 0; s -= 8) z.push_back((adler >> s) & 0xFF);
    FILE* f = std::fopen(path.c_str(), "wb");
    if (!f) return false;
    auto be32 = [&](uint32_t v) { uint8_t o[4] = {uint8_t(v >> 24), uint8_t(v >> 16), uint8_t(v >> 8), uint8_t(v)}; std::fwrite(o, 1, 4, f); };
    auto chunk = [&](const char* type, const std::vector<uint8_t>& data) {
        be32(static_cast<uint32_t>(data.size()));
        std::vector<uint8_t> td(type, type + 4);
        td.insert(td.end(), data.begin(), data.end());
        std::fwrite(td.data(), 1, td.size(), f);
        be32(crc32(td.data(), td.size()));
    };
    static const uint8_t sig[8] = {0x89, 'P', 'N', 'G', 0x0D, 0x0A, 0x1A, 0x0A};
    std::fwrite(sig, 1, 8, f);
    std::vector<uint8_t> ihdr = {uint8_t(c.w >> 24), uint8_t(c.w >> 16), uint8_t(c.w >> 8), uint8_t(c.w),
                                 uint8_t(c.h >> 24), uint8_t(c.h >> 16), uint8_t(c.h >> 8), uint8_t(c.h), 8, 2, 0, 0, 0};
    chunk("IHDR", ihdr);
    chunk("IDAT", z);
    chunk("IEND", {});
    return std::fclose(f) == 0;
}

// Copy a region of src into dst at (dx, dy), clipped.
inline void blit(Canvas& dst, const Canvas& src, int sx, int sy, int w, int h, int dx, int dy) {
    for (int y = 0; y < h; ++y)
        for (int x = 0; x < w; ++x) {
            const int X = sx + x, Y = sy + y, DX = dx + x, DY = dy + y;
            if (X < 0 || Y < 0 || X >= src.w || Y >= src.h || DX < 0 || DY < 0 || DX >= dst.w || DY >= dst.h) continue;
            std::memcpy(dst.at(DX, DY), src.at(X, Y), 3);
        }
}

}  // namespace f05b
