#pragma once
#include <cmath>

namespace m01 {
enum class Look { Objective, StoreBoat };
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
    Look look = Look::Objective;
    int id = 0;
    bool hidden = false;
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
        if (hidden) {
            if (game.player() != owner) return quarantine();
            if (key == 'd') {
                hidden = false;
                game.release();
                return "disposed hidden";
            }
            if (key != 's') return "hidden";
        }
        if (!id) {
            if (!hidden) {
                if (key != 'c' && key != 'b') return "empty";
                look = key == 'b' ? Look::StoreBoat : Look::Objective;
                owner = game.player();
                if (!owner.valid()) return "no player";
                at = game.origin(owner);
                if (!valid(at)) return "no position";
                at.x += 32;
                if (!game.claim()) return quarantine();
            }
            id = game.add(at, look);
            if (!id || id == -1) {
                id = 0;
                if (!hidden) game.release();
                return "creation failed";
            }
            hidden = false;
            if (!matches()) return quarantine();
            game.sprite(id, look);
            return "created";
        }
        if (!matches()) return quarantine();
        switch (key) {
        case 'b':
        case 'c': return "already created";
        case 'm': {
            Point next = at;
            next.y += 32;
            if (!game.move(id, next)) return "move rejected";
            at = next;
            return "moved";
        }
        case 's': return "already visible";
        case 'h':
        case 'd':
            game.remove(id);
            if (game.exists(id)) return quarantine();
            id = 0;
            hidden = key == 'h';
            if (hidden) return "hidden; removed";
            game.release();
            return "removed";
        default: return "present";
        }
    }
};
}
