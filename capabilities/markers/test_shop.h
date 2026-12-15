// M02 adapter tests with fake ViceHook exports. Included by test.cpp.
#include "shop.h"
#include <cassert>
#include <cstdio>
#include <map>

namespace m02test {
using m02::Point; using m02::Status; using m02::Style;
struct Fake {
    bool has_add = true, has_move = true, has_remove = true, has_name = true;
    bool fail_add = false, name_ok = true;
    int next = 100, calls = 0, names = 0;
    std::map<int, Point> live;  // every marker in the game, ours and foreign
    std::map<int, uint32_t> style;
    bool can_mark() const { return has_add && has_remove; }
    bool can_move() const { return has_move; }
    bool can_name() const { return has_name; }
    int add(Point p, uint32_t s) {
        assert(has_add && s && s != 0x85C4987Bu);  // never the waypoint pin
        ++calls;
        if (fail_add) return 0;
        live[next] = p, style[next] = s;
        return next++;
    }
    bool move(int id, Point p) {
        assert(has_move); ++calls;
        if (!live.count(id)) return false;
        live[id] = p;
        return true;
    }
    bool remove(int id) { assert(has_remove); ++calls; return live.erase(id) == 1; }
    bool name(int id, uint32_t) { assert(has_name && live.count(id)); ++calls; ++names; return name_ok; }
    void reload() { live.clear(); }  // ViceHook drops a reloaded plugin's markers
};
using Marker = m02::ShopMarker<Fake>;
const Point shop{120.5f, -40.25f, 2}, moved{121.5f, -40.25f, 2};
const uint32_t label = 0x12345678u;  // synthetic label hash

inline void run() {
    {   // add, repeated open, move, removal and coexistence with foreign markers
        Fake g; g.live[7] = {1, 1, 1}; g.live[8] = shop;
        Marker m(g);
        assert(m.show(shop, Style::Objective, label) == Status::Shown && g.names == 1);
        const int ours = 100;
        assert(m.owns(ours) && !m.owns(7) && !m.owns(0) && g.style[ours] == 0x1857A152u);
        const int calls = g.calls;
        for (int i = 0; i < 3; ++i) assert(m.show(shop, Style::Objective, label) == Status::Shown);
        assert(g.calls == calls && g.live.size() == 3);
        assert(m.show(moved, Style::Objective, label) == Status::Shown);
        assert(g.live[ours].x == moved.x && g.calls == calls + 1);
        assert(m.show(moved, Style::Safehouse) == Status::Shown);  // restyle recreates
        assert(!g.live.count(ours) && g.live.count(101) && g.style[101] == 0xFA79D23Fu);
        assert(m.hide() == Status::Off && m.hide() == Status::Off);
        assert(g.live.size() == 2 && g.live.count(7) && g.live[8].x == shop.x);
        assert(m.show(shop) == Status::Shown && g.live.count(102));  // reopen after hide
    }
    {   // failed creation retries on the next open, and invalid input never calls
        Fake g; g.fail_add = true;
        Marker m(g);
        assert(m.show(shop) == Status::Failed && g.live.empty());
        assert(m.hide() == Status::Off && g.calls == 1);
        g.fail_add = false;
        assert(m.show(shop) == Status::Shown);
        const int calls = g.calls;
        assert(m.show({0, 0, 5}) == Status::Shown && m.show({NAN, 1, 1}) == Status::Shown);
        assert(g.calls == calls && g.live.begin()->second.x == shop.x);
        Marker fresh(g);
        assert(fresh.show({0, 0, 0}) == Status::Failed);
    }
    {   // missing or failed naming keeps an unnamed marker
        Fake g; g.has_name = false;
        Marker m(g);
        assert(m.show(shop, Style::Objective, label) == Status::Unnamed && g.live.size() == 1);
        Fake h; h.name_ok = false;
        Marker n(h);
        assert(n.show(shop, Style::Friendly, label) == Status::Unnamed && h.names == 1);
        assert(n.show(shop, Style::Friendly, label) == Status::Unnamed && h.names == 1);
    }
    {   // missing or partial support: no marker, no calls
        for (int which = 0; which < 2; ++which) {
            Fake g; (which ? g.has_remove : g.has_add) = false;
            Marker m(g);
            assert(m.show(shop) == Status::Unsupported && m.hide() == Status::Off && g.calls == 0);
        }
        Fake g; g.has_move = false;  // move falls back to remove and add
        Marker m(g);
        m.show(shop);
        assert(m.show(moved) == Status::Shown && g.live.size() == 1 && g.live.count(101));
    }
    {   // stale handle: stop, never retry or touch the id again
        for (int hiding = 0; hiding < 2; ++hiding) {
            Fake g;
            Marker m(g);
            m.show(shop);
            g.live.erase(100);  // e.g. a save load or ViceHook reload dropped it
            assert((hiding ? m.hide() : m.show(moved)) == Status::Stopped);
            const int calls = g.calls;
            assert(m.show(shop) == Status::Stopped && m.hide() == Status::Stopped && !m.owns(100));
            assert(g.calls == calls);
        }
    }
    {   // Untrusted configuration must not select the default pin or waypoint style.
        Fake g;
        Marker m(g);
        assert(m.show(shop, static_cast<Style>(0)) == Status::Failed);
        assert(m.show(shop, static_cast<Style>(0x85C4987Bu)) == Status::Failed);
        assert(g.calls == 0);
    }
    {   // A load invalidates ownership even if the same ID exists again.
        Fake g;
        Marker m(g);
        assert(m.show(shop) == Status::Shown);
        g.reload();
        g.live[100] = moved;
        const int calls = g.calls;
        assert(m.invalidate() == Status::Stopped && !m.owns(100));
        assert(m.hide() == Status::Stopped && m.show(shop) == Status::Stopped);
        assert(g.calls == calls && g.live.count(100));
    }
    {
        Fake g;
        Marker m(g);
        assert(m.show(shop) == Status::Shown);
        g.has_remove = false;
        assert(m.hide() == Status::Stopped && g.calls == 1);
    }
    {   // plugin reload: the old instance makes no calls, the new one starts empty
        Fake g; g.live[7] = shop;
        int calls;
        {
            Marker m(g);
            m.show(shop);
            g.reload();
            g.live[7] = shop;  // foreign plugin re-adds its marker
            calls = g.calls;
        }
        assert(g.calls == calls);
        Marker m(g);
        assert(m.status() == Status::Off && m.show(shop) == Status::Shown && m.owns(101));
        assert(m.hide() == Status::Off && g.live.size() == 1 && g.live.count(7));
    }
    puts("M02 shop marker adapter OK");
}
}
