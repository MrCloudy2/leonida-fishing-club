// F05b · Opt-in draw sink for a later trial: replays a DrawList into ViceHook's overlay.
//
// Compile-only in this task (build-trial.sh makes an object file, never a DLL or ASI).
// There is deliberately no DllMain, scriptRegister, game read, input, hook or file I/O:
// a later trial plugin would own its script fiber, take samples from the read-only F02
// probe fields and call these two functions once per frame.
#include <main.h>
#include "hud.h"

namespace f05b {

// Draws the list for this frame. ViceHook clears its list every frame and skips the
// repaint when the new list equals the last one, so an unchanged cue costs no repaint.
void draw(const DrawList& list) {
    for (int i = 0; i < list.n; ++i) {
        const Item& it = list.items[i];
        if (it.kind == Kind::Rect) drawRect(it.x, it.y, it.w, it.h, it.rgba);
        else drawText(it.text, it.x, it.y, it.h, it.rgba, it.align);
    }
}

// One frame for a trial: the HUD decides what to show; nothing is drawn while hidden.
void frame(Hud& hud, int64_t wall_ms, int window_w, int window_h) {
    draw(hud.frame(wall_ms, window_w, window_h));
}

}  // namespace f05b
