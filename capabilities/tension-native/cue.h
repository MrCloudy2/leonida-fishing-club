// F05b · Native port of the F05 tension cue (capabilities/tension/display.py).
//
// Data side only: samples in, a View out. No drawing, I/O, game access, input,
// allocation after construction or exceptions. The Python module is the reference;
// differential.py checks that every rank produces identical views, bit for bit.
//
// The only gameplay signal is rod line tension (F02, rod extension +0x98, 0..1 in 0.01
// steps). There is deliberately no field for buttons or sticks. Nothing here implies a
// break threshold, danger zone or prediction.
//
// Floating point: build with -ffp-contract=off (or MSVC /fp:precise, the default) so the
// least-squares sums round exactly as CPython's compensated float sum() does (3.12+).
#pragma once
#include <cmath>
#include <cstdint>
#include <cstring>

namespace f05b {

constexpr int kHooked = 9;          // fishing task phase while a fish is on the line
constexpr int64_t kGapMs = 150;     // longer steps are gaps, never interpolated
constexpr double kJump = 0.10;      // observed per-tick change is at most 0.03
constexpr double kLow = 0.0, kHigh = 1.0;
constexpr int64_t kPeakMs = 5000;
constexpr int kRanks = 5;
constexpr int kNoRank = -1;         // Python None

enum class Tier : uint8_t { None, Basic, Practised, Experienced };
enum class Dir : uint8_t { None, Rising, Easing, Steady };
// Why a view is hidden. Ok means shown. Disabled and NextCast are set by the Hud wrapper only.
enum class Reason : uint8_t { Ok, Unsupported, NotHooked, Reset, Paused, Gap, Stale, NoData, Ambiguous, Warming,
                              Disabled, NextCast };

inline const char* name(Tier t) {
    switch (t) { case Tier::Basic: return "basic"; case Tier::Practised: return "practised";
                 case Tier::Experienced: return "experienced"; default: return "None"; }
}
inline const char* name(Dir d) {
    switch (d) { case Dir::Rising: return "rising"; case Dir::Easing: return "easing";
                 case Dir::Steady: return "steady"; default: return "None"; }
}
inline const char* name(Reason r) {
    static const char* n[] = {"ok", "unsupported", "not-hooked", "reset", "paused", "gap", "stale", "no-data",
                              "ambiguous", "warming", "disabled", "next-cast"};
    return n[static_cast<int>(r)];
}

struct Profile {
    Tier tier;
    int64_t window_ms, hold_ms;
    double on_rate, off_rate;
    int nstrength;
    double strength[2];
    bool level, peak;
    int64_t slow_ms;
    double slow_rate;
};

// Same table as display.PROFILES. differential.py checks the two stay equal.
constexpr Profile kProfiles[kRanks] = {
    {Tier::Basic, 900, 600, 0.06, 0.03, 0, {0, 0}, false, false, 0, 0.0},
    {Tier::Basic, 750, 500, 0.06, 0.03, 0, {0, 0}, false, false, 0, 0.0},
    {Tier::Practised, 600, 400, 0.05, 0.025, 1, {0.15, 0}, false, false, 1500, 0.025},
    {Tier::Experienced, 450, 300, 0.05, 0.025, 2, {0.10, 0.25}, true, false, 1200, 0.025},
    {Tier::Experienced, 300, 250, 0.05, 0.025, 2, {0.10, 0.25}, true, true, 1200, 0.025},
};

struct Sample {
    int64_t timer;      // game timer, ms
    int64_t wall;       // monotonic wall clock, ms
    int64_t epoch;      // task or session epoch; a change is a reload
    int mode;           // raw hold-to-reel setting, 0 stick or 1 button
    int phase;
    double tension;     // NaN when unreadable
    bool supported = true;
};

struct View {
    bool shown = false;
    Reason reason = Reason::NotHooked;
    int rank = kNoRank;
    Tier tier = Tier::None;
    Dir dir = Dir::None;
    int strength = 0;
    bool has_level = false, has_peak = false;
    double level = 0, peak = 0;
    int64_t peak_age_ms = 0;

    static View hidden(Reason r, int rank = kNoRank, Tier tier = Tier::None) {
        View v; v.reason = r; v.rank = rank; v.tier = tier; return v;
    }
    bool operator==(const View& o) const {
        return shown == o.shown && reason == o.reason && rank == o.rank && tier == o.tier && dir == o.dir &&
               strength == o.strength && has_level == o.has_level && has_peak == o.has_peak &&
               (!has_level || level == o.level) && (!has_peak || (peak == o.peak && peak_age_ms == o.peak_age_ms));
    }
    bool operator!=(const View& o) const { return !(*this == o); }
};

// Fixed-capacity ring of (timer, value). Timers inside one history strictly increase
// (any non-increasing step clears it), so a window of W ms holds at most W + 1 points.
template <int N>
struct Ring {
    struct P { int64_t t; double v; };
    P a[N];
    int head = 0, n = 0;
    void clear() { head = n = 0; }
    int size() const { return n; }
    const P& at(int i) const { return a[(head + i) % N]; }
    const P& back() const { return at(n - 1); }
    const P& front() const { return at(0); }
    void pop_front() { head = (head + 1) % N; --n; }
    void push(int64_t t, double v) {
        if (n == N) pop_front();   // unreachable while timers strictly increase; keeps memory bounded
        a[(head + n) % N] = {t, v};
        ++n;
    }
};

class TensionCue {
public:
    explicit TensionCue(int rank = 0) { set_rank(rank); }

    // Takes effect at the next cast, as in F04. Returns false (and changes nothing) for an
    // invalid rank, where display.py raises ValueError.
    bool set_rank(int rank) {
        if (rank < 0 || rank >= kRanks) return false;
        pending_ = rank;
        return true;
    }
    int active_rank() const { return active_; }

    const View& feed(const Sample& s) { view_ = feed_(s); has_view_ = true; return view_; }

    // View for a frame drawn between samples. Hides once the last sample is stale.
    View at(int64_t wall) const {
        if (!has_last_ || !has_view_) return View::hidden(Reason::NotHooked);
        if (wall - last_.wall > kGapMs) return View::hidden(Reason::Stale, active_);
        return view_;
    }

private:
    static constexpr int kHist = 2048;   // >= max(window, slow) / 1 ms + 1 = 1501
    static constexpr int kPeaks = 8192;  // >= kPeakMs / 1 ms + 1 = 5001

    int pending_ = 0, active_ = kNoRank;
    bool has_last_ = false, has_view_ = false;
    Sample last_{};
    Ring<kHist> hist_;
    Ring<kPeaks> peaks_;
    Dir dir_ = Dir::None;
    int64_t since_ = 0;
    int strength_ = 0;
    int64_t strength_since_ = 0;
    View view_{};

    void clear() {
        hist_.clear(); peaks_.clear();
        dir_ = Dir::None; since_ = 0; strength_ = 0; strength_since_ = 0;
    }
    void end_cast() { clear(); active_ = kNoRank; }

    // CPython >= 3.12 sum() over floats: the first item is added to the int start 0 plainly,
    // the rest with Neumaier's compensated summation (Python/bltinmodule.c, cs_add and
    // cs_to_double). Matching it keeps the native slope bit-identical to display._slope.
    struct PySum {
        double hi = 0.0, lo = 0.0;
        bool started = false;
        void add(double x) {
            if (!started) { hi = 0.0 + x; started = true; return; }
            const double t = hi + x;
            if (std::fabs(hi) >= std::fabs(x)) lo += (hi - t) + x;
            else lo += (x - t) + hi;
            hi = t;
        }
        double value() const { return (lo != 0.0 && std::isfinite(lo)) ? hi + lo : hi; }
    };

    // Least-squares slope in units per second, computed as display._slope does.
    template <class R>
    static double slope(const R& h, int from, int to) {
        const int n = to - from;
        int64_t st = 0;                 // Python sums the integer timers exactly
        PySum sv;
        for (int i = from; i < to; ++i) { st += h.at(i).t; sv.add(h.at(i).v); }
        const double mt = static_cast<double>(st) / n;
        const double mv = sv.value() / n;
        PySum den, num;
        for (int i = from; i < to; ++i) { const double d = static_cast<double>(h.at(i).t) - mt; den.add(d * d); }
        if (den.value() == 0) return 0.0;
        for (int i = from; i < to; ++i)
            num.add((static_cast<double>(h.at(i).t) - mt) * (h.at(i).v - mv));
        return 1000.0 * num.value() / den.value();
    }

    View feed_(const Sample& s) {
        const bool had_prev = has_last_;
        const Sample prev = last_;
        last_ = s; has_last_ = true;
        if (!s.supported || (s.mode != 0 && s.mode != 1)) { end_cast(); return View::hidden(Reason::Unsupported); }
        if (s.phase != kHooked) { end_cast(); return View::hidden(Reason::NotHooked); }
        Reason interruption = Reason::Ok;
        if (had_prev && active_ != kNoRank) {
            if (s.epoch != prev.epoch || s.mode != prev.mode) { interruption = Reason::Reset; end_cast(); }
            else if (s.timer < prev.timer || s.wall <= prev.wall) { interruption = Reason::Reset; end_cast(); }
            else if (s.timer == prev.timer) { interruption = Reason::Paused; clear(); }
            else if (s.timer - prev.timer > kGapMs || s.wall - prev.wall > kGapMs) { interruption = Reason::Gap; clear(); }
        }
        if (active_ == kNoRank) { active_ = pending_; clear(); }   // first hooked sample of a cast
        if (interruption != Reason::Ok) return View::hidden(interruption, active_);
        const double t = s.tension;
        if (!std::isfinite(t)) { clear(); return View::hidden(Reason::NoData, active_); }
        if (t < kLow || t > kHigh || (hist_.size() && std::fabs(t - hist_.back().v) > kJump)) {
            clear();
            return View::hidden(Reason::Ambiguous, active_);
        }
        const Profile& p = kProfiles[active_];
        hist_.push(s.timer, t);
        const int64_t keep = p.window_ms > p.slow_ms ? p.window_ms : p.slow_ms;
        while (hist_.size() && hist_.front().t < s.timer - keep) hist_.pop_front();
        if (p.peak) {
            peaks_.push(s.timer, t);
            while (peaks_.size() && peaks_.front().t < s.timer - kPeakMs) peaks_.pop_front();
        }
        int f0 = 0;
        while (f0 < hist_.size() && hist_.at(f0).t < s.timer - p.window_ms) ++f0;
        const int nfast = hist_.size() - f0;
        if (nfast < 3 || static_cast<double>(hist_.back().t - hist_.at(f0).t) < 0.6 * p.window_ms)
            return View::hidden(Reason::Warming, active_, p.tier);
        const double rate = slope(hist_, f0, hist_.size());
        int drift = 0;
        if (p.slow_ms && static_cast<double>(hist_.back().t - hist_.front().t) >= 0.8 * p.slow_ms) {
            const double slow = slope(hist_, 0, hist_.size());
            drift = (slow >= p.slow_rate) - (slow <= -p.slow_rate);
        }
        Dir want = dir_;
        if (rate >= p.on_rate || (drift > 0 && rate >= 0)) want = Dir::Rising;
        else if (rate <= -p.on_rate || (drift < 0 && rate <= 0)) want = Dir::Easing;
        else if (std::fabs(rate) < p.off_rate || want == Dir::None) want = Dir::Steady;
        const bool changed = want != dir_ && (dir_ == Dir::None || s.timer - since_ >= p.hold_ms);
        if (changed) { dir_ = want; since_ = s.timer; }
        int strength = 0;
        bool agrees = true;
        if (p.nstrength && dir_ != Dir::Steady) {
            agrees = dir_ == Dir::Rising ? rate > 0 : rate < 0;
            if (agrees) {
                strength = 1;
                for (int i = 0; i < p.nstrength; ++i) strength += std::fabs(rate) >= p.strength[i];
            } else {
                strength = 1;
            }
        }
        // Chevrons also hold for hold_ms, except a fall to one chevron when the rate disagrees.
        if (changed || strength == 0 || s.timer - strength_since_ >= p.hold_ms || (strength == 1 && !agrees)) {
            if (strength != strength_ || changed) strength_since_ = s.timer;
            strength_ = strength;
        }
        View v;
        v.shown = true; v.reason = Reason::Ok; v.rank = active_; v.tier = p.tier; v.dir = dir_;
        v.strength = strength_;
        if (p.level) { v.has_level = true; v.level = t; }
        if (p.peak) {
            // max by (value, timer): the highest value, the latest of equal values
            int best = 0;
            for (int i = 1; i < peaks_.size(); ++i) {
                const auto& c = peaks_.at(i); const auto& b = peaks_.at(best);
                if (c.v > b.v || (c.v == b.v && c.t > b.t)) best = i;
            }
            v.has_peak = true; v.peak = peaks_.at(best).v; v.peak_age_ms = s.timer - peaks_.at(best).t;
        }
        return v;
    }
};

}  // namespace f05b
