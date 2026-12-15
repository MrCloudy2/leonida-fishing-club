// F05b · Offline command line for the native cue. No game, network or install.
//
//   tool ops --rank N < ops        print one view per F/A op and R results (differential.py)
//   tool profiles                  print the rank table
//   tool preview --ops FILE --out DIR [--res 1280x720,...] [--every MS] [--max ROWS] [--no-png]
//                                  hidden, rank 0 and rank 4 on the same input: contact
//                                  sheets, full frames and frame hashes
//   tool bench --ops FILE [--repeat K]
//                                  cue, layout and raster cost, items and list changes
//
// Op lines: "F timer wall epoch mode phase tension supported", "R rank", "A wall", "# ...".
#include <algorithm>
#include <chrono>
#include <cinttypes>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <filesystem>
#include <memory>
#include <string>
#include <vector>
#include "hud.h"
#include "raster.h"

using namespace f05b;

namespace {

struct Op { char kind; Sample s; int64_t arg; };

bool parse(const char* line, Op& op) {
    while (*line == ' ') ++line;
    if (*line == 'F') {
        char t[64];
        long long timer, wall, epoch;
        int mode, phase, sup;
        if (std::sscanf(line + 1, "%lld %lld %lld %d %d %63s %d", &timer, &wall, &epoch, &mode, &phase, t, &sup) != 7)
            return false;
        op.kind = 'F';
        op.s = Sample{timer, wall, epoch, mode, phase, std::strtod(t, nullptr), sup != 0};
        return true;
    }
    if (*line == 'R' || *line == 'A') {
        long long v;
        if (std::sscanf(line + 1, "%lld", &v) != 1) return false;
        op.kind = *line;
        op.arg = v;
        return true;
    }
    return false;
}

std::vector<Op> read_ops(FILE* f) {
    std::vector<Op> out;
    char line[256];
    while (std::fgets(line, sizeof line, f)) {
        if (line[0] == '#' || line[0] == '\n') continue;
        Op op{};
        if (!parse(line, op)) { std::fprintf(stderr, "bad op: %s", line); std::exit(2); }
        out.push_back(op);
    }
    return out;
}

std::vector<Op> load(const char* path) {
    FILE* f = std::fopen(path, "r");
    if (!f) { std::perror(path); std::exit(2); }
    auto ops = read_ops(f);
    std::fclose(f);
    return ops;
}

void print(const View& v) {
    char level[32] = "None", peak[32] = "None", age[32] = "None", rank[16] = "None";
    if (v.rank != kNoRank) std::snprintf(rank, sizeof rank, "%d", v.rank);
    if (v.has_level) std::snprintf(level, sizeof level, "%.17g", v.level);
    if (v.has_peak) {
        std::snprintf(peak, sizeof peak, "%.17g", v.peak);
        std::snprintf(age, sizeof age, "%" PRId64, v.peak_age_ms);
    }
    std::printf("%d %s %s %s %s %d %s %s %s\n", v.shown ? 1 : 0, name(v.reason), rank, name(v.tier),
                name(v.dir), v.strength, level, peak, age);
}

int cmd_ops(int argc, char** argv) {
    int rank = 0;
    for (int i = 2; i + 1 < argc; ++i) if (!std::strcmp(argv[i], "--rank")) rank = std::atoi(argv[i + 1]);
    auto cue = std::make_unique<TensionCue>(rank);
    char line[256];
    while (std::fgets(line, sizeof line, stdin)) {
        if (line[0] == '#' || line[0] == '\n') continue;
        Op op{};
        if (!parse(line, op)) { std::fprintf(stderr, "bad op: %s", line); return 2; }
        if (op.kind == 'F') print(cue->feed(op.s));
        else if (op.kind == 'A') print(cue->at(op.arg));
        else std::printf("R %d\n", cue->set_rank(static_cast<int>(op.arg)) ? 1 : 0);
    }
    return 0;
}

int cmd_profiles() {
    for (int r = 0; r < kRanks; ++r) {
        const Profile& p = kProfiles[r];
        std::printf("%d %s %" PRId64 " %" PRId64 " %.17g %.17g", r, name(p.tier), p.window_ms, p.hold_ms, p.on_rate,
                    p.off_rate);
        std::printf(" [");
        for (int i = 0; i < p.nstrength; ++i) std::printf(i ? ",%.17g" : "%.17g", p.strength[i]);
        std::printf("] %d %d %" PRId64 " %.17g\n", p.level, p.peak, p.slow_ms, p.slow_rate);
    }
    return 0;
}

const char* arg(int argc, char** argv, const char* key, const char* def) {
    for (int i = 2; i + 1 < argc; ++i) if (!std::strcmp(argv[i], key)) return argv[i + 1];
    return def;
}

struct Res { int w, h; };
std::vector<Res> resolutions(const char* list) {
    std::vector<Res> out;
    std::string s(list);
    size_t pos = 0;
    while (pos < s.size()) {
        size_t end = s.find(',', pos);
        if (end == std::string::npos) end = s.size();
        Res r{};
        if (std::sscanf(s.substr(pos, end - pos).c_str(), "%dx%d", &r.w, &r.h) == 2 && r.w > 0 && r.h > 0) out.push_back(r);
        pos = end + 1;
    }
    return out;
}

// The three columns compared on one input: the control with the cue hidden, rank 0, rank 4.
struct Column { const char* title; std::unique_ptr<Hud> hud; };

std::vector<Column> columns() {
    std::vector<Column> c;
    c.push_back({"HIDDEN", std::make_unique<Hud>(0, Style{}, false)});
    c.push_back({"RANK 0", std::make_unique<Hud>(0)});
    c.push_back({"RANK 4", std::make_unique<Hud>(4)});
    return c;
}

// Frame times: a fixed 60 Hz grid of wall time, plus one frame at each sample.
struct Moment { size_t op; int64_t wall; };

int cmd_preview(int argc, char** argv) {
    const char* ops_path = arg(argc, argv, "--ops", nullptr);
    const std::string out = arg(argc, argv, "--out", ".build/tension-native/preview");
    const auto res = resolutions(arg(argc, argv, "--res", "1280x720,1920x1080,2560x1440,3840x2160"));
    const int64_t every = std::atoll(arg(argc, argv, "--every", "1000"));
    const int max_rows = std::atoi(arg(argc, argv, "--max", "16"));
    bool png = true;
    for (int i = 2; i < argc; ++i) if (!std::strcmp(argv[i], "--no-png")) png = false;
    if (!ops_path || res.empty()) { std::fprintf(stderr, "preview needs --ops and --res\n"); return 2; }
    const auto ops = load(ops_path);

    // Pass 1: key moments. Every `every` ms of wall time from the first hooked sample, and
    // each sample where a column starts hiding for a new reason (so short interruptions show).
    std::vector<Moment> keys;
    std::vector<std::string> notes;
    {
        auto cols = columns();
        int64_t first = -1, next = 0;
        std::vector<int> last(cols.size(), -1);
        for (size_t i = 0; i < ops.size() && static_cast<int>(keys.size()) < max_rows; ++i) {
            if (ops[i].kind != 'F') continue;
            for (auto& c : cols) c.hud->sample(ops[i].s);
            const int64_t wall = ops[i].s.wall;
            if (first < 0 && ops[i].s.phase == kHooked) { first = wall; next = wall; }
            if (first < 0) continue;
            bool newly = false;
            for (size_t k = 0; k < cols.size(); ++k) {
                const View v = cols[k].hud->view(wall);
                const int r = static_cast<int>(v.reason);
                if (r != last[k] && v.reason != Reason::Ok && v.reason != Reason::Warming &&
                    v.reason != Reason::Disabled)
                    newly = true;
                last[k] = r;
            }
            if (wall >= next || newly) {
                keys.push_back({i, wall});
                char note[96];
                std::snprintf(note, sizeof note, "%.2f S  LINE %s", (wall - first) / 1000.0,
                              ops[i].s.tension == ops[i].s.tension ? std::to_string(static_cast<int>(ops[i].s.tension * 100 + 0.5)).c_str() : "NAN");
                notes.push_back(note);
                if (wall >= next) next = wall + every;
            }
        }
    }
    if (keys.empty()) { std::fprintf(stderr, "no hooked sample in %s\n", ops_path); return 2; }

    std::error_code ec;
    std::filesystem::create_directories(out, ec);
    if (ec) { std::fprintf(stderr, "cannot create %s\n", out.c_str()); return 2; }
    FILE* hashes = std::fopen((out + "/hashes.txt").c_str(), "w");
    if (!hashes) return 2;
    for (const Res& r : res) {
        Canvas scene(r.w, r.h);
        background(scene, Backdrop::Water);
        // Crop around the panel: same box for every column and row.
        const Geometry g = geometry(r.w, r.h, Style{});
        const Style st{};
        const int cx1 = std::min(r.w, static_cast<int>((st.right + 24 * g.ux) * r.w));
        const int cx0 = std::max(0, static_cast<int>((st.right - (kPanelW + 24) * g.ux) * r.w));
        const int cy0 = std::max(0, static_cast<int>((st.middle - 110 * g.u) * r.h));
        const int cy1 = std::min(r.h, static_cast<int>((st.middle + 110 * g.u) * r.h));
        const int cw = cx1 - cx0, chh = cy1 - cy0;
        const int label_scale = std::max(2, r.h / 540), label_w = 22 * kCellW * label_scale;
        const int head = kCellH * label_scale * 2, gap = 4;
        Canvas sheet(label_w + 3 * (cw + gap), head + static_cast<int>(keys.size()) * (chh + gap));
        sheet.fill(24, 24, 24);
        auto cols = columns();
        for (size_t k = 0; k < cols.size(); ++k)
            draw_text(sheet, cols[k].title, label_w + static_cast<int>(k) * (cw + gap) + 8, kCellH * label_scale / 2,
                      static_cast<float>(label_scale), 0xFFFFFFFF);
        size_t key = 0, i = 0;
        Canvas frame, best;
        int best_items = -1;
        for (; i < ops.size() && key < keys.size(); ++i) {
            if (ops[i].kind != 'F') continue;   // columns keep their own ranks; R ops are ignored here
            for (auto& c : cols) c.hud->sample(ops[i].s);
            if (i != keys[key].op) continue;
            const int y = head + static_cast<int>(key) * (chh + gap);
            draw_text(sheet, notes[key].c_str(), 6, y + chh / 2 - kCellH * label_scale / 2, static_cast<float>(label_scale), 0xD0D0D0FF);
            for (size_t k = 0; k < cols.size(); ++k) {
                frame = scene;
                const DrawList& list = cols[k].hud->frame(keys[key].wall, r.w, r.h);
                paint(frame, list);
                std::fprintf(hashes, "%dx%d %zu %s %016" PRIx64 " items=%d\n", r.w, r.h, key, cols[k].title,
                             fnv64(frame.px), list.n);
                const int x = label_w + static_cast<int>(k) * (cw + gap);
                blit(sheet, frame, cx0, cy0, cw, chh, x, y);
                // Analyst caption outside the game frame: why this column draws nothing.
                const View v = cols[k].hud->view(keys[key].wall);
                if (!v.shown && k > 0) {
                    const int ls = std::max(1, label_scale / 2 + 1);
                    fill_rect(sheet, x, y + chh - kCellH * ls - 4, x + text_width(name(v.reason), static_cast<float>(ls)) + 8, y + chh, 0x181818FF);
                    draw_text(sheet, name(v.reason), x + 4, y + chh - kCellH * ls - 2, static_cast<float>(ls), 0xFFFFFFFF);
                }
                if (k == 2 && list.n > best_items) { best = frame; best_items = list.n; }
            }
            ++key;
        }
        char name[64];
        if (!png) continue;
        if (r.h <= 1080 && best_items > 0) {
            std::snprintf(name, sizeof name, "/full-%dx%d-rank4.png", r.w, r.h);
            write_png(out + name, best);
        }
        std::snprintf(name, sizeof name, "/sheet-%dx%d.png", r.w, r.h);
        if (!write_png(out + name, sheet)) { std::fprintf(stderr, "cannot write %s\n", name); return 2; }
        std::printf("wrote %s%s (%zu rows)\n", out.c_str(), name, keys.size());
    }
    std::fclose(hashes);
    return 0;
}

double now_ns() {
    return static_cast<double>(std::chrono::duration_cast<std::chrono::nanoseconds>(
        std::chrono::steady_clock::now().time_since_epoch()).count());
}

int cmd_bench(int argc, char** argv) {
    const char* ops_path = arg(argc, argv, "--ops", nullptr);
    const int repeat = std::atoi(arg(argc, argv, "--repeat", "200"));
    if (!ops_path) { std::fprintf(stderr, "bench needs --ops\n"); return 2; }
    auto ops = load(ops_path);
    std::vector<Sample> samples;
    for (auto& o : ops) if (o.kind == 'F') samples.push_back(o.s);
    if (samples.empty()) return 2;
    std::printf("samples=%zu repeat=%d\n", samples.size(), repeat);
    std::printf("%-6s %10s %10s %10s %8s %8s %12s\n", "rank", "feed_ns", "frame_ns", "paint_us", "items", "max", "changes/min");
    for (int rank = 0; rank < kRanks; ++rank) {
        // Cue cost per sample: median over repeats of the mean per sample.
        std::vector<double> feed;
        volatile int sink = 0;
        for (int k = 0; k < repeat; ++k) {
            auto cue = std::make_unique<TensionCue>(rank);
            const double t0 = now_ns();
            for (auto& s : samples) sink = sink + cue->feed(s).strength;
            feed.push_back((now_ns() - t0) / samples.size());
        }
        std::sort(feed.begin(), feed.end());
        // Frames at 60 Hz over the stream: layout cost, list size and how often it changes.
        auto hud = std::make_unique<Hud>(rank);
        size_t si = 0, frames = 0, changes = 0, items = 0, maxitems = 0;
        // Frame clock over the hooked part of the stream (probe boundaries carry wall 0).
        int64_t w0 = -1, w1 = 0;
        for (auto& smp : samples)
            if (smp.supported && smp.phase == kHooked) { if (w0 < 0) w0 = smp.wall; w1 = std::max(w1, smp.wall); }
        if (w0 < 0) { std::fprintf(stderr, "no hooked sample\n"); return 2; }
        while (si < samples.size() && samples[si].wall < w0) hud->sample(samples[si++]);
        std::vector<double> layout_ns;
        for (int64_t f = 0;; ++f) {
            const int64_t wall = w0 + f * 50 / 3;
            if (wall > w1) break;
            while (si < samples.size() && samples[si].wall <= wall) hud->sample(samples[si++]);
            bool changed = false;
            const double t0 = now_ns();
            const DrawList& list = hud->frame(wall, 1920, 1080, &changed);
            layout_ns.push_back(now_ns() - t0);
            ++frames; changes += changed; items += static_cast<size_t>(list.n);
            maxitems = std::max(maxitems, static_cast<size_t>(list.n));
        }
        std::sort(layout_ns.begin(), layout_ns.end());
        // Offline paint of a busy list onto a 1080p frame (preview cost, not the game overlay).
        View v; v.shown = true; v.reason = Reason::Ok; v.rank = rank; v.tier = kProfiles[rank].tier;
        v.dir = Dir::Rising; v.strength = kProfiles[rank].nstrength ? 3 : 0;
        v.has_level = kProfiles[rank].level; v.level = 0.30; v.has_peak = kProfiles[rank].peak; v.peak = 0.44;
        v.peak_age_ms = 1800;
        DrawList list; layout(v, 1920, 1080, Style{}, list);
        Canvas c(1920, 1080);
        const double p0 = now_ns();
        for (int k = 0; k < 20; ++k) paint(c, list);
        const double paint_us = (now_ns() - p0) / 20 / 1000;
        const double minutes = (w1 - w0) / 60000.0;
        std::printf("%-6d %10.0f %10.0f %10.1f %8.1f %8zu %12.1f\n", rank, feed[feed.size() / 2],
                    layout_ns[layout_ns.size() / 2], paint_us, frames ? static_cast<double>(items) / frames : 0.0,
                    maxitems, minutes > 0 ? changes / minutes : 0.0);
    }
    return 0;
}

}  // namespace

int main(int argc, char** argv) {
    if (argc < 2) { std::fprintf(stderr, "usage: tool ops|profiles|preview|bench ...\n"); return 2; }
    if (!std::strcmp(argv[1], "ops")) return cmd_ops(argc, argv);
    if (!std::strcmp(argv[1], "profiles")) return cmd_profiles();
    if (!std::strcmp(argv[1], "preview")) return cmd_preview(argc, argv);
    if (!std::strcmp(argv[1], "bench")) return cmd_bench(argc, argv);
    std::fprintf(stderr, "unknown command %s\n", argv[1]);
    return 2;
}
