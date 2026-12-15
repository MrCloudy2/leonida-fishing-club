#pragma once
// E01b live landing and retention trial: the passive part. Pure C++17, no game, Windows or file access.
//
// The adapter (adapter.inc) calls capture() from native observers on the game's script thread and
// drain() from the ViceHook tick. capture() copies a few argument cells into a fixed ring and never
// allocates, logs or blocks on I/O. drain() turns the ring into private log lines with the raw entity
// cells replaced by a tag relative to the catch screen's ped, so a log never carries handles.
//
// Nothing here calls a native, writes a ped flag, injects input, creates a prompt or holds a release.
// The informational lock (overlayText) is drawn by ViceHook's overlay, not by a game prompt.
#include <array>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <mutex>
#include <string>
#include <vector>

namespace keeptrial {

// Natives (research/natives.md on the private Keep branch, our labels).
constexpr uint64_t screenId = 0x17C0A88F751A05B8ull;   // catch screen on/off (shown)
constexpr uint64_t createId = 0x80354D9FD1E3C19Full;   // create prompt (action, 0, 0, ped[2], ...) -> handle
constexpr uint64_t deleteId = 0x00F6E2618E1D85F7ull;   // delete prompt (handle)
constexpr uint64_t callbackId = 0x19FD7C058006B8CDull; // set prompt done callback (handle, delegate)
constexpr uint64_t pedFlagId = 0x0F456975F69039B3ull;  // ped flag (ped[2], flag, on); 32 asks for the release
constexpr uint64_t clearId = 0x834CDF67555CB075ull;    // CLEAR_PED_TASKS_IMMEDIATELY (ped[2], 0, 0)
constexpr uint64_t uiSendId = 0x48F7582B86E94FA9ull;   // send UI message (handle, struct, 0)
constexpr uint64_t uiPostId = 0x94A25E5BB1EDF88Eull;   // post UI message (handle, struct)
constexpr uint64_t noLongerNeededId = 0xE9D4698BB68E2D07ull;      // SET_ENTITY_AS_NO_LONGER_NEEDED (entity*)
constexpr uint64_t destroyId = 0x42E65B68B32C7387ull;             // DELETE_ENTITY (entity*)

constexpr uint32_t throwBackAction = 0x7FBDC842u;  // B on the catch screen
constexpr uint32_t keepAction = 0x1837D675u;       // A; the dinner mission's Keep uses it
constexpr uint32_t releaseFlag = 32, holdFlag16 = 16, holdFlag8 = 8, missionKeepFlag = 1u << 11;

constexpr uint64_t watched[] = {screenId, createId, deleteId, callbackId, pedFlagId,
                                clearId, uiSendId, uiPostId, noLongerNeededId, destroyId};

inline bool wants(uint64_t id) {
    for (auto w : watched) if (w == id) return true;
    return false;
}

enum Kind : uint8_t { None, ScreenOn, ScreenOff, Create, Delete, Callback, PedFlag, Clear, UiSend, UiPost,
                      Unneeded, Destroy, PadDown, PadUp, Landing, OverlayOn, OverlayOff };

inline const char* kindName(Kind k) {
    switch (k) {
    case ScreenOn: return "screen-on";
    case ScreenOff: return "screen-off";
    case Create: return "prompt";
    case Delete: return "prompt-delete";
    case Callback: return "prompt-callback";
    case PedFlag: return "flag";
    case Clear: return "task-clear";
    case UiSend: return "ui-send";
    case UiPost: return "ui-post";
    case Unneeded: return "entity-unneeded";
    case Destroy: return "entity-delete";
    case PadDown: return "pad-down";
    case PadUp: return "pad-up";
    case Landing: return "landing";
    case OverlayOn: return "overlay-on";
    case OverlayOff: return "overlay-off";
    default: return "none";
    }
}

struct Event {
    uint64_t ms = 0;
    Kind kind = None;
    uint64_t ped0 = 0, ped1 = 0;  // raw cells, only inside the process; drain() maps them to a tag
    uint64_t a = 0, b = 0;        // kind-specific small values (action, flag, on, handle, button)
};

// From a native call's argument cells. Returns false for calls that are not worth a ring slot:
// screen calls are always kept, ped flags only for the fishing flags and the dinner Keep flag,
// UI and entity calls only while a catch window is open (they are frequent elsewhere).
inline bool fromNative(uint64_t id, const uint64_t* args, int argc, uint64_t ret, bool window, uint64_t ms, Event& e) {
    e = Event{};
    e.ms = ms;
    if (!args || argc < 1) return false;
    switch (id) {
    case screenId:
        e.kind = uint32_t(args[0]) ? ScreenOn : ScreenOff;
        return true;
    case createId:
        if (argc < 5) return false;
        e.kind = Create;
        e.a = uint32_t(args[0]);
        e.ped0 = args[3]; e.ped1 = args[4];
        e.b = uint32_t(ret);
        return e.a == throwBackAction || e.a == keepAction || window;
    case deleteId:
        if (!window) return false;
        e.kind = Delete; e.b = uint32_t(args[0]);
        return true;
    case callbackId:
        if (!window) return false;
        e.kind = Callback; e.b = uint32_t(args[0]);
        return true;
    case pedFlagId: {
        if (argc < 4) return false;
        const uint32_t flag = uint32_t(args[2]);
        if (flag != releaseFlag && flag != holdFlag16 && flag != holdFlag8 && flag != missionKeepFlag && !window) return false;
        e.kind = PedFlag;
        e.ped0 = args[0]; e.ped1 = args[1];
        e.a = flag; e.b = uint32_t(args[3]) & 1u;
        return true;
    }
    case clearId:
        if (argc < 2) return false;
        e.kind = Clear; e.ped0 = args[0]; e.ped1 = args[1];
        return true;
    case uiSendId: if (!window) return false; e.kind = UiSend; return true;
    case uiPostId: if (!window) return false; e.kind = UiPost; return true;
    case noLongerNeededId: if (!window) return false; e.kind = Unneeded; return true;
    case destroyId: if (!window) return false; e.kind = Destroy; return true;
    default: return false;
    }
}

// Lock-protected fixed ring. capture() is the only call made from observers.
template <size_t N> struct Ring {
    std::array<Event, N> slots{};
    uint64_t written = 0, read = 0, dropped = 0;
    std::mutex lock;
    void capture(const Event& e) {
        std::lock_guard<std::mutex> g(lock);
        if (written - read >= N) { ++dropped; return; }  // never overwrite unread evidence silently
        slots[written++ % N] = e;
    }
    // Copies up to out.size() events, oldest first. Returns the count and the drops since the last call.
    size_t take(std::array<Event, N>& out, uint64_t& drops) {
        std::lock_guard<std::mutex> g(lock);
        size_t n = 0;
        while (read < written && n < out.size()) out[n++] = slots[read++ % N];
        drops = dropped; dropped = 0;
        return n;
    }
};

// Tick-side state: correlates events by session, landing, screen and ped, and decides the overlay.
struct Correlator {
    uint64_t session = 0, landing = 0, landingMs = 0, screen = 0;
    uint64_t lastModel = 0;
    bool screenOpen = false, overlay = false;
    uint64_t ped0 = 0, ped1 = 0, windowUntil = 0;
    std::string lock;  // synthetic informational reason; empty means no overlay
    uint16_t padWas = 0;

    // Overlay-only, informational: the game's own prompts and buttons are never changed.
    static std::string overlayText(const std::string& reason) {
        if (reason == "no-pass") return "Keep locked: no Leonida Fishing Club pass (E01b trial, B still releases)";
        if (reason == "full") return "Keep locked: cooler full (E01b trial, B still releases)";
        return std::string();
    }
    static const char* tagFor(uint64_t a, uint64_t b, uint64_t s0, uint64_t s1) {
        if (!(a | b)) return "-";
        if (!(s0 | s1)) return "?";
        return a == s0 && b == s1 ? "screen-ped" : "other-ped";
    }
    // Opens a catch window when a screen opens. Window events (UI, entity, deletes) are kept until
    // 10 s after the screen closes, so the release and control return are inside it.
    bool window(uint64_t now) const { return screenOpen || now < windowUntil; }

    // Formats one event. The line has no raw cells and no process id.
    std::string line(const Event& e) {
        char buf[200];
        const char* tag = tagFor(e.ped0, e.ped1, ped0, ped1);
        switch (e.kind) {
        case ScreenOn: ++screen; screenOpen = true; ped0 = ped1 = 0; break;
        case ScreenOff: screenOpen = false; windowUntil = e.ms + 10000; break;
        case Create:
            // The first Throw Back on a screen binds its ped. A later Throw Back for a different ped is
            // logged as other-ped and never rebinds; replay treats it as a conflict.
            if (e.a == throwBackAction && (e.ped0 | e.ped1) && !(ped0 | ped1)) { ped0 = e.ped0; ped1 = e.ped1; tag = "screen-ped"; }
            break;
        default: break;
        }
        std::snprintf(buf, sizeof buf, "%llu %s landing=%llu screen=%llu ped=%s a=%llx b=%llx",
                      (unsigned long long)e.ms, kindName(e.kind), (unsigned long long)landing,
                      (unsigned long long)screen, tag, (unsigned long long)e.a, (unsigned long long)e.b);
        return buf;
    }
    // Pad edges for A and B, read-only, only inside a catch window.
    void pad(uint16_t buttons, uint64_t now, std::vector<Event>& out) {
        const uint16_t mask = 0x1000 | 0x2000;
        const uint16_t was = padWas & mask, is = buttons & mask;
        padWas = buttons;
        if (!window(now) || was == is) return;
        for (uint16_t bit : {uint16_t(0x1000), uint16_t(0x2000)}) {
            if ((was ^ is) & bit) {
                Event e; e.ms = now; e.kind = (is & bit) ? PadDown : PadUp; e.a = bit == 0x1000 ? 0xA : 0xB;
                out.push_back(e);
            }
        }
    }
    // Overlay decision for this frame. Emits an edge event when it changes.
    bool overlayFrame(uint64_t now, std::vector<Event>& out) {
        const bool want = screenOpen && !overlayText(lock).empty();
        if (want != overlay) {
            overlay = want;
            Event e; e.ms = now; e.kind = want ? OverlayOn : OverlayOff;
            out.push_back(e);
        }
        return overlay;
    }
    // A new landing from the Club tracker (sequence, model key, weight tag).
    bool landed(uint64_t seq, uint64_t model, uint64_t now, Event& e) {
        if (seq <= landing) return false;
        landing = seq; landingMs = now; lastModel = model;
        e = Event{}; e.ms = now; e.kind = Landing; e.a = seq; e.b = model;
        return true;
    }
};

// Reads the opt-in file's first line: "lock=no-pass", "lock=full" or "lock=none". Anything else is none.
inline std::string parseLock(const char* text) {
    if (!text) return std::string();
    if (!std::strncmp(text, "lock=no-pass", 12)) return "no-pass";
    if (!std::strncmp(text, "lock=full", 9)) return "full";
    return std::string();
}

}  // namespace keeptrial
