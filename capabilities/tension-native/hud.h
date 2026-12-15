// F05b · The cue between a data source and a draw sink, with an off switch.
//
// Two separate entry points keep data collection apart from drawing:
//   sample(s)          on the probe tick, only while wants_samples() is true
//   frame(wall, w, h)  on every rendered frame; returns the draw list and whether it changed
// Nothing here reads or writes the game. A later adapter supplies the samples and replays
// the draw list into its overlay.
//
// Disable stops sampling and draws nothing at once. Enable re-arms: the cue stays hidden
// ("next-cast") until it sees a sample that is not hooked, so a cue switched on in the
// middle of a fight never starts from a partial history or with a rank chosen mid-cast.
#pragma once
#include "cue.h"
#include "draw.h"

namespace f05b {

class Hud {
public:
    enum class State : uint8_t { Off, Armed, On };

    explicit Hud(int rank = 0, Style style = {}, bool enabled = true)
        : cue_(rank), style_(style), state_(enabled ? State::Armed : State::Off) {}

    bool set_rank(int rank) { return cue_.set_rank(rank); }
    void set_style(const Style& st) { style_ = st; }
    State state() const { return state_; }
    bool wants_samples() const { return state_ != State::Off; }

    void set_enabled(bool on) {
        if (!on) state_ = State::Off;
        else if (state_ == State::Off) state_ = State::Armed;
    }

    // Data side. Ignored while disabled, so the adapter may skip reading altogether.
    void sample(const Sample& s) {
        if (state_ == State::Off) return;
        const View& v = cue_.feed(s);
        if (state_ == State::Armed && (v.reason == Reason::NotHooked || v.reason == Reason::Unsupported))
            state_ = State::On;
    }

    // What a frame drawn at this wall time shows.
    View view(int64_t wall) const {
        if (state_ == State::Off) return View::hidden(Reason::Disabled);
        if (state_ == State::Armed) return View::hidden(Reason::NextCast);
        return cue_.at(wall);
    }

    // Draw side. changed is false when the list equals the previous frame's, which lets an
    // overlay skip its repaint.
    const DrawList& frame(int64_t wall, int w, int h, bool* changed = nullptr) {
        next_.clear();
        layout(view(wall), w, h, style_, next_);
        const bool diff = next_ != list_ || w != w_ || h != h_;
        if (diff) { list_ = next_; w_ = w; h_ = h; }
        if (changed) *changed = diff;
        return list_;
    }

private:
    TensionCue cue_;
    Style style_;
    State state_;
    DrawList list_{}, next_{};
    int w_ = 0, h_ = 0;
};

}  // namespace f05b
