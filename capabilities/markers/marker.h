#pragma once
#include <cmath>

namespace m01 {
struct Point { float x, y, z; };
inline bool valid(Point p) {
    return std::isfinite(p.x) && std::isfinite(p.y) && std::isfinite(p.z)
        && (p.x != 0 || p.y != 0);
}

// One instance on the script fiber. No public import or lookup by game handle.
template<class Game> class Marker {
    Game& game;
    using Owner = decltype(game.player());
    Owner owner{};
    Point at{};
    int id = 0;
    bool blocked = false;

    const char* quarantine() {
        blocked = true;
        return "ownership uncertain; restart";
    }
    bool matches() {
        if (game.player() != owner || !game.exists(id)) return false;
        const auto p = game.position(id);
        return p.x == at.x && p.y == at.y && p.z == at.z;
    }
public:
    explicit Marker(Game& g): game(g) {}
    Marker(const Marker&) = delete;
    const char* command(char key) {
        if (blocked) return "blocked; restart";
        if (!game.available()) return "unavailable";
        if (!id) {
            if (key != 'c') return "empty";
            owner = game.player();
            if (!owner.valid()) return "no player";
            at = game.origin(owner);
            if (!valid(at)) return "no position";
            at.x += 32;
            if (!game.claim()) return quarantine();
            id = game.add(at);
            if (!id || id == -1) {
                id = 0;
                game.release();
                return "creation failed";
            }
            if (!matches()) return quarantine();
            game.sprite(id);
            return "created";
        }
        if (!matches()) return quarantine();
        switch (key) {
        case 'c': return "already created";
        case 'm': {
            Point next = at;
            next.y += 32;
            if (!game.move(id, next)) return "move rejected";
            at = next;
            return "moved";
        }
        case 'h': return game.scale(id, 0) ? "scale zero" : "hide rejected";
        case 's': return game.scale(id, 1) ? "scale one" : "show rejected";
        case 'd':
            game.remove(id);
            if (game.exists(id)) return quarantine();
            id = 0;
            game.release();
            return "removed";
        default: return "present";
        }
    }
};
}
