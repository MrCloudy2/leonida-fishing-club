#pragma once
// M02: one optional map marker for one supplied shop coordinate. Script fiber only.
// Api supplies can_mark(), can_move(), can_name(), add(Point, style), move(id, Point),
// remove(id) and name(id, label). See vicehook.h for the runtime binding.
#include <cmath>
#include <cstdint>

namespace m02 {
struct Point { float x, y, z; };
inline bool valid(Point p) {
    return std::isfinite(p.x) && std::isfinite(p.y) && std::isfinite(p.z) && (p.x != 0 || p.y != 0);
}
inline bool same(Point a, Point b) { return a.x == b.x && a.y == b.y && a.z == b.z; }

// Styles ViceHook #49 saw drawn, minus the waypoint pin (joaat of the lower-case name).
enum class Style : uint32_t {
    Objective = 0x1857A152u,  // blip_style_objective, pink dot
    Friendly = 0xFAAB68A9u,   // blip_style_friendly, small blue dot
    Safehouse = 0xFA79D23Fu,  // blip_style_safehouse, labelled "Safehouse" by the game
};

// Unsupported, Failed and Stopped never affect shopping; they only mean no marker.
enum class Status { Off, Shown, Unnamed, Unsupported, Failed, Stopped };

template<class Api> class ShopMarker {
    Api& api;
    int id = 0;
    Point at{};
    Style look{};
    uint32_t label = 0;
    Status state = Status::Off;

    Status stop() {  // ownership unknown: forget the id and never touch it again
        id = 0;
        return state = Status::Stopped;
    }
    Status create(Point p, Style s, uint32_t l) {
        const int got = api.add(p, static_cast<uint32_t>(s));
        if (got <= 0) return state = Status::Failed;  // next show retries
        id = got, at = p, look = s, label = l;
        if (!l) return state = Status::Shown;
        return state = api.can_name() && api.name(id, l) ? Status::Shown : Status::Unnamed;
    }
public:
    explicit ShopMarker(Api& a): api(a) {}
    ShopMarker(const ShopMarker&) = delete;
    ShopMarker& operator=(const ShopMarker&) = delete;
    // No native calls here: ViceHook removes a plugin's markers on reload.
    ~ShopMarker() = default;

    Status status() const { return state; }
    bool owns(int other) const { return id && other == id; }

    // After an unexpected load or loss of ownership, the ID may already be reused.
    // Do not call into ViceHook with it, even for cleanup.
    Status invalidate() { return stop(); }

    // Idempotent for an unchanged request, so it can run on every shop open.
    Status show(Point p, Style s = Style::Objective, uint32_t l = 0) {
        if (state == Status::Stopped) return state;
        if (!api.can_mark()) return id ? stop() : (state = Status::Unsupported);
        if (s != Style::Objective && s != Style::Friendly && s != Style::Safehouse)
            return id ? state : (state = Status::Failed);
        if (!valid(p)) return id ? state : state = Status::Failed;
        if (!id) return create(p, s, l);
        if (s == look && l == label) {
            if (same(p, at)) return state;
            if (api.can_move()) {
                if (!api.move(id, p)) return stop();
                at = p;
                return state;
            }
        }
        if (!api.remove(id)) return stop();
        id = 0;
        return create(p, s, l);
    }
    Status hide() {
        if (state == Status::Stopped) return state;
        if (id && (!api.can_mark() || !api.remove(id))) return stop();
        id = 0;
        return state = Status::Off;
    }
};
}
