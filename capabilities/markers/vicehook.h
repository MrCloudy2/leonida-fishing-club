#pragma once
// Runtime binding of the ViceHook #49/#50 marker exports. Builds against the pinned 0.9.0 SDK,
// which lacks them, so each one is optional and resolved with GetProcAddress.
#include <windows.h>
#include "main.h"
#include "shop.h"

namespace m02 {
struct ViceHookMarkers {
    int (*add_)(Vector3, uint32_t) = nullptr;
    BOOL (*move_)(int, Vector3) = nullptr;
    BOOL (*remove_)(int) = nullptr;
    BOOL (*name_)(int, uint32_t) = nullptr;

    // Call once from the script fiber, before the first show.
    void bind() {
        const HMODULE vh = GetModuleHandleW(L"ViceHook.dll");
        if (!vh) return;
        add_ = reinterpret_cast<decltype(add_)>(GetProcAddress(vh, "mapMarkerAdd"));
        move_ = reinterpret_cast<decltype(move_)>(GetProcAddress(vh, "mapMarkerMove"));
        remove_ = reinterpret_cast<decltype(remove_)>(GetProcAddress(vh, "mapMarkerRemove"));
        name_ = reinterpret_cast<decltype(name_)>(GetProcAddress(vh, "mapMarkerName"));
    }
    static Vector3 vec(Point p) {
        Vector3 v;
        v.x = p.x, v.y = p.y, v.z = p.z;
        return v;
    }
    bool can_mark() const { return add_ && remove_; }  // never create what cannot be removed
    bool can_move() const { return move_ != nullptr; }
    bool can_name() const { return name_ != nullptr; }
    int add(Point p, uint32_t style) { return add_(vec(p), style); }
    bool move(int id, Point p) { return move_(id, vec(p)) != FALSE; }
    bool remove(int id) { return remove_(id) != FALSE; }
    bool name(int id, uint32_t label) { return name_(id, label) != FALSE; }
};
}
