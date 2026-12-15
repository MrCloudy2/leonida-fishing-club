// F05b · Native tests: interruptions, the off switch, rank changes during a cast,
// readability at common resolutions without color, and deterministic frames. No game data.
#include <cctype>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <memory>
#include <string>
#include <vector>
#include "hud.h"
#include "raster.h"

using namespace f05b;

static int failures = 0, checks = 0;
#define CHECK(cond) do { ++checks; if (!(cond)) { ++failures; std::fprintf(stderr, "%s:%d: CHECK(%s)\n", __FILE__, __LINE__, #cond); } } while (0)

namespace {

struct Feeder {
    int64_t timer = 100000, wall = 9000000, epoch = 1;
    int mode = 1, phase = kHooked;
    Sample next(double v, int64_t dt = 55, int64_t dw = -1) {
        timer += dt;
        wall += dw < 0 ? dt : dw;
        return Sample{timer, wall, epoch, mode, phase, v, true};
    }
};

double ramp(int k, double a, double per_s) {
    double v = a + per_s * k * 55 / 1000.0;
    v = v < 0 ? 0 : v > 1 ? 1 : v;
    return std::round(v * 100) / 100;
}

// Warm a cue up on a rise so it shows a direction.
View warm(TensionCue& cue, Feeder& f, int n = 40) {
    View v;
    for (int k = 0; k < n; ++k) v = cue.feed(f.next(ramp(k, 0.05, 0.2)));
    return v;
}

void test_interruptions() {
    for (int rank = 0; rank < kRanks; ++rank) {
        auto cue = std::make_unique<TensionCue>(rank);
        Feeder f;
        CHECK(cue->at(0).reason == Reason::NotHooked);               // nothing fed yet
        View v = warm(*cue, f);
        CHECK(v.shown && v.dir == Dir::Rising && v.rank == rank);
        // Stale between samples: shown up to 150 ms after the last sample, hidden after.
        CHECK(cue->at(f.wall + 150).shown);
        CHECK(cue->at(f.wall + 151).reason == Reason::Stale);
        // Long gap: hidden, history cleared, rank kept, then warms up again.
        v = cue->feed(f.next(0.30, 60000));
        CHECK(v.reason == Reason::Gap && v.rank == rank);
        v = cue->feed(f.next(0.30));
        CHECK(v.reason == Reason::Warming);
        warm(*cue, f);
        // Exactly 150 ms is not a gap; 151 is.
        CHECK(cue->feed(f.next(0.30, 150)).reason != Reason::Gap);
        CHECK(cue->feed(f.next(0.30, 151)).reason == Reason::Gap);
        warm(*cue, f);
        // Pause: the game timer stands still while the wall clock runs.
        CHECK(cue->feed(f.next(0.30, 0, 55)).reason == Reason::Paused);
        warm(*cue, f);
        // Clock reversal ends the cast; wall not advancing too.
        CHECK(cue->feed(f.next(0.30, -500, 55)).reason == Reason::Reset);
        warm(*cue, f);
        CHECK(cue->feed(f.next(0.30, 55, 0)).reason == Reason::Reset);
        warm(*cue, f);
        // Invalid tension.
        CHECK(cue->feed(f.next(NAN)).reason == Reason::NoData);
        warm(*cue, f);
        CHECK(cue->feed(f.next(INFINITY)).reason == Reason::NoData);
        CHECK(cue->feed(f.next(-0.01)).reason == Reason::Ambiguous);
        CHECK(cue->feed(f.next(1.01)).reason == Reason::Ambiguous);
        warm(*cue, f);
        v = cue->feed(f.next(0.95));                                 // jump far above the last value
        CHECK(v.reason == Reason::Ambiguous);
        // Task changes: reload (epoch), hold setting, leaving the hooked phase, unsupported.
        warm(*cue, f);
        ++f.epoch;
        CHECK(cue->feed(f.next(0.3)).reason == Reason::Reset);
        warm(*cue, f);
        f.mode = 0;
        CHECK(cue->feed(f.next(0.3)).reason == Reason::Reset);
        f.mode = 2;
        CHECK(cue->feed(f.next(0.3)).reason == Reason::Unsupported);
        f.mode = 1;
        f.phase = 11;
        CHECK(cue->feed(f.next(0.0)).reason == Reason::NotHooked);
        CHECK(cue->active_rank() == kNoRank);
        f.phase = kHooked;
        Sample bad = f.next(0.3);
        bad.supported = false;
        CHECK(cue->feed(bad).reason == Reason::Unsupported);
    }
}

void test_rank_changes_during_cast() {
    auto cue = std::make_unique<TensionCue>(0);
    Feeder f;
    View v = warm(*cue, f);
    CHECK(v.rank == 0 && !v.has_level);
    CHECK(cue->set_rank(4));
    CHECK(!cue->set_rank(5) && !cue->set_rank(-1));
    v = warm(*cue, f, 20);
    CHECK(v.rank == 0 && !v.has_level);                              // same cast keeps rank 0
    v = cue->feed(f.next(0.3, 400));                                 // a gap does not end the cast
    CHECK(v.rank == 0);
    f.phase = 4;
    cue->feed(f.next(0.0));                                          // cast over
    f.phase = kHooked;
    v = warm(*cue, f);
    CHECK(v.rank == 4 && v.has_level && v.has_peak);                 // next cast at rank 4
}

void test_hud_switch() {
    // Enabled before casting: the first non-hooked sample arms it straight away.
    auto hud = std::make_unique<Hud>(4);
    Feeder f;
    f.phase = 4;
    CHECK(hud->view(f.wall).reason == Reason::NextCast);
    hud->sample(f.next(0.0));
    f.phase = kHooked;
    for (int k = 0; k < 40; ++k) hud->sample(f.next(ramp(k, 0.05, 0.2)));
    CHECK(hud->view(f.wall).shown);
    bool changed = false;
    CHECK(hud->frame(f.wall, 1920, 1080, &changed).n > 0 && changed);
    hud->frame(f.wall, 1920, 1080, &changed);
    CHECK(!changed);                                                 // identical list: no repaint
    // Disable mid-fight: nothing drawn at once and samples are not wanted.
    hud->set_enabled(false);
    CHECK(!hud->wants_samples());
    CHECK(hud->frame(f.wall, 1920, 1080, &changed).n == 0 && changed);
    CHECK(hud->view(f.wall).reason == Reason::Disabled);
    // Re-enable mid-fight: stays hidden until the cast ends, then works on the next cast.
    hud->set_enabled(true);
    CHECK(hud->wants_samples());
    auto missing = f.next(0.0);
    missing.supported = false;
    hud->sample(missing);
    CHECK(hud->state() == Hud::State::Armed);
    f.mode = 2;
    hud->sample(f.next(0.0));
    CHECK(hud->state() == Hud::State::Armed);
    f.mode = 1;
    for (int k = 0; k < 40; ++k) hud->sample(f.next(ramp(k, 0.05, 0.2)));
    CHECK(hud->view(f.wall).reason == Reason::NextCast);
    CHECK(hud->frame(f.wall, 1920, 1080).n == 0);
    f.phase = 11;
    hud->sample(f.next(0.0));
    f.phase = kHooked;
    for (int k = 0; k < 40; ++k) hud->sample(f.next(ramp(k, 0.05, 0.2)));
    CHECK(hud->view(f.wall).shown);
    // Disabled from the start never draws, whatever arrives.
    auto off = std::make_unique<Hud>(4, Style{}, false);
    Feeder g;
    for (int k = 0; k < 60; ++k) off->sample(g.next(ramp(k, 0.05, 0.2)));
    CHECK(off->frame(g.wall, 1920, 1080).n == 0);
}

// Representative views for drawing checks.
std::vector<View> states() {
    std::vector<View> out;
    for (int rank : {0, 2, 3, 4})
        for (Dir d : {Dir::Rising, Dir::Easing, Dir::Steady})
            for (int s = 0; s <= 3; ++s) {
                const Profile& p = kProfiles[rank];
                const bool want_zero = d == Dir::Steady || p.nstrength == 0;
                if (want_zero != (s == 0) || s > p.nstrength + 1) continue;
                View v;
                v.shown = true; v.reason = Reason::Ok; v.rank = rank; v.tier = p.tier; v.dir = d;
                v.strength = d == Dir::Steady ? 0 : s;
                v.has_level = p.level; v.level = 1.0;            // widest bar
                v.has_peak = p.peak; v.peak = 1.0; v.peak_age_ms = 4950;
                out.push_back(v);
                if (p.peak) { View w = v; w.level = 0.0; w.peak = 1.0; out.push_back(w); }   // peak mark at the far end
            }
    return out;
}

struct Res { int w, h; };
const Res kRes[] = {{1280, 720}, {1280, 800}, {1600, 900}, {1920, 1080}, {2560, 1080}, {2560, 1440},
                    {3440, 1440}, {3840, 2160}};

bool forbidden(const char* text) {
    std::string t(text);
    for (auto& c : t) c = static_cast<char>(std::toupper(static_cast<unsigned char>(c)));
    for (const char* w : {"DANGER", "BREAK", "SNAP", "SAFE", "LIMIT", "THRESHOLD", "WARN", "%", "0.5"})
        if (t.find(w) != std::string::npos) return true;
    return false;
}

void test_layout_rules() {
    for (const Res& r : kRes)
        for (const View& v : states()) {
            DrawList list;
            layout(v, r.w, r.h, Style{}, list);
            CHECK(list.n > 0 && list.n <= 48);                       // bounded overlay work
            DrawList again;
            layout(v, r.w, r.h, Style{}, again);
            CHECK(list == again);                                    // pure and deterministic
            for (int i = 0; i < list.n; ++i) {
                const Item& it = list.items[i];
                // One ink for every state, plus the backdrop: color carries no meaning.
                CHECK(it.rgba == kInk || (it.rgba == kBackdrop && i == 0));
                // Everything inside the 5% title-safe area, in the preview font and in Segoe UI
                // (estimated at 0.62 em per capital, wider than its real average).
                Box b = it.kind == Kind::Rect ? rect_box(it, r.w, r.h) : text_box(it, r.w, r.h);
                if (it.kind == Kind::Text) {
                    const float px = text_px(it.h, r.h);
                    const int seg = static_cast<int>(std::strlen(it.text) * px * 0.62f);
                    const int x = static_cast<int>(it.x * r.w + 0.5f);
                    const int x0 = it.align == 2 ? x - seg : x, x1 = it.align == 2 ? x : x + seg;
                    CHECK(x0 >= r.w * 5 / 100 && x1 <= r.w * 95 / 100);
                    // Body height at least the XAG 101 console minimum, 26 px at 1080p, scaled.
                    CHECK(px + 0.01f >= 26.0f * r.h / 1080.0f);
                    CHECK(px >= 17.0f);
                    for (const char* c = it.text; *c; ++c) CHECK(*c > 0x1F && *c < 0x7F);   // ASCII only
                    CHECK(!forbidden(it.text));
                }
                CHECK(b.x0 >= r.w * 5 / 100 && b.x1 <= r.w * 95 / 100);
                CHECK(b.y0 >= r.h * 5 / 100 && b.y1 <= r.h * 95 / 100);
                if (b.x1 > r.w * 95 / 100) std::fprintf(stderr, "  %dx%d item %d '%s' x1=%d\n", r.w, r.h, i, it.text, b.x1);
            }
            // Peak text stays inside the panel in the preview font.
            for (int i = 1; i < list.n; ++i)
                if (list.items[i].kind == Kind::Text) {
                    const Box p = rect_box(list.items[0], r.w, r.h), b = text_box(list.items[i], r.w, r.h);
                    CHECK(b.x0 >= p.x0 && b.x1 <= p.x1 && b.y0 >= p.y0 && b.y1 <= p.y1 + 2);
                    if (b.x1 > p.x1 || b.y1 > p.y1 + 2)
                        std::fprintf(stderr, "  %dx%d '%s' box %d..%d,%d..%d panel %d..%d,%d..%d\n", r.w, r.h,
                                     list.items[i].text, b.x0, b.x1, b.y0, b.y1, p.x0, p.x1, p.y0, p.y1);
                }
        }
    // Hidden views draw nothing, whatever the reason, so the overlay hides its window.
    for (int r = 0; r <= static_cast<int>(Reason::NextCast); ++r) {
        if (static_cast<Reason>(r) == Reason::Ok) continue;
        DrawList list;
        layout(View::hidden(static_cast<Reason>(r), 4, Tier::Experienced), 1920, 1080, Style{}, list);
        CHECK(list.n == 0);
    }
}

// Ink mask of the glyph box for one view, from luminance alone.
std::vector<uint8_t> glyph_mask(const View& v, int w, int h, Backdrop bg) {
    DrawList list;
    layout(v, w, h, Style{}, list);
    Canvas c(w, h);
    background(c, bg);
    paint(c, list);
    const Box p = rect_box(list.items[0], w, h);
    const int gw = static_cast<int>((kPad + kGlyphW) * h / 1080.0f), gh = static_cast<int>((kRowH + kPad) * h / 1080.0f);
    std::vector<uint8_t> m;
    for (int y = p.y0; y < p.y0 + gh; ++y)
        for (int x = p.x0; x < p.x0 + gw; ++x) m.push_back(luminance(c.at(x, y)) > 0.5 ? 1 : 0);
    return m;
}

double mask_difference(const std::vector<uint8_t>& a, const std::vector<uint8_t>& b) {
    size_t diff = 0, ink = 0;
    for (size_t i = 0; i < a.size(); ++i) { diff += a[i] != b[i]; ink += a[i] | b[i]; }
    return ink ? static_cast<double>(diff) / ink : 0.0;
}

void test_shapes_without_color() {
    for (const Res& r : kRes) {
        if (r.w > 2560) continue;                                    // the mask test is size independent
        for (int rank : {0, 4}) {
            View base;
            base.shown = true; base.reason = Reason::Ok; base.rank = rank; base.tier = kProfiles[rank].tier;
            base.has_level = kProfiles[rank].level; base.level = 0.3;
            base.has_peak = kProfiles[rank].peak; base.peak = 0.3;
            const int s = rank ? 2 : 0;
            View up = base, down = base, flat = base;
            up.dir = Dir::Rising; up.strength = s;
            down.dir = Dir::Easing; down.strength = s;
            flat.dir = Dir::Steady;
            const auto mu = glyph_mask(up, r.w, r.h, Backdrop::Grey), md = glyph_mask(down, r.w, r.h, Backdrop::Grey),
                       mf = glyph_mask(flat, r.w, r.h, Backdrop::Grey);
            // Rising and easing are mirror shapes; steady is a square. At least 40% of the
            // inked pixels differ between any two, judged on luminance only.
            CHECK(mask_difference(mu, md) > 0.4);
            CHECK(mask_difference(mu, mf) > 0.4);
            CHECK(mask_difference(md, mf) > 0.4);
            if (rank == 4) {
                // Chevron counts differ by shape too: ink grows by at least 25% per step.
                size_t ink[4] = {0, 0, 0, 0};
                for (int k = 1; k <= 3; ++k) {
                    View c = up; c.strength = k;
                    for (uint8_t b : glyph_mask(c, r.w, r.h, Backdrop::Grey)) ink[k] += b;
                }
                CHECK(ink[2] * 4 >= ink[1] * 5 && ink[3] * 4 >= ink[2] * 5);
            }
        }
    }
}

void test_contrast() {
    View v;
    v.shown = true; v.reason = Reason::Ok; v.rank = 4; v.tier = Tier::Experienced; v.dir = Dir::Rising;
    v.strength = 3; v.has_level = true; v.level = 0.5; v.has_peak = true; v.peak = 0.8; v.peak_age_ms = 1200;
    for (Backdrop bg : {Backdrop::White, Backdrop::Black, Backdrop::Grey, Backdrop::Water})
        for (const Res& r : {Res{1280, 720}, Res{1920, 1080}}) {
            DrawList list;
            layout(v, r.w, r.h, Style{}, list);
            Canvas c(r.w, r.h);
            background(c, bg);
            paint(c, list);
            const Box p = rect_box(list.items[0], r.w, r.h);
            // The ink against the brightest backdrop pixel anywhere in the panel.
            double ink = 1e9, back_hi = 0;
            for (int y = p.y0; y < p.y1; ++y)
                for (int x = p.x0; x < p.x1; ++x) {
                    const uint8_t* q = c.at(x, y);
                    const double l = luminance(q);
                    if (q[0] == 0xF4 && q[1] == 0xF3 && q[2] == 0xEE) ink = std::min(ink, l);
                    else back_hi = std::max(back_hi, l);
                }
            CHECK(ink < 1e9);
            // WCAG and XAG 102: 4.5:1 for standard text against the worst backdrop pixel.
            const double ratio = contrast(ink, back_hi);
            CHECK(ratio >= 4.5);
            if (ratio < 4.5) std::fprintf(stderr, "contrast %.2f\n", ratio);
        }
}

void test_frames_deterministic() {
    Feeder f;
    auto a = std::make_unique<Hud>(4), b = std::make_unique<Hud>(4);
    f.phase = 4;
    Sample s0 = f.next(0);
    a->sample(s0); b->sample(s0);
    f.phase = kHooked;
    uint64_t ha = 0, hb = 0;
    Canvas bg(1280, 720);
    background(bg, Backdrop::Water);
    for (int k = 0; k < 80; ++k) {
        Sample s = f.next(ramp(k, 0.05, k < 40 ? 0.2 : -0.2));
        a->sample(s); b->sample(s);
        Canvas ca = bg, cb = bg;
        paint(ca, a->frame(f.wall, 1280, 720));
        paint(cb, b->frame(f.wall, 1280, 720));
        ha = ha * 31 + fnv64(ca.px);
        hb = hb * 31 + fnv64(cb.px);
    }
    CHECK(ha == hb);
}

}  // namespace

int main() {
    test_interruptions();
    test_rank_changes_during_cast();
    test_hud_switch();
    test_layout_rules();
    test_shapes_without_color();
    test_contrast();
    test_frames_deterministic();
    std::printf("%d checks, %d failures\n", checks, failures);
    return failures ? 1 : 0;
}
