#include <natives.h>
#include <cstdio>
#include "marker.h"

using m01::Point;
using m01::Look;
static Hash joaat(const char* name) {
    Hash h = 0;
    while (*name) { h += *name++; h += h << 10; h ^= h >> 6; }
    h += h << 3; h ^= h >> 11;
    return h + (h << 15);
}

struct Game {
    bool available() {
        if (getGameVersion() != 1794606036) return false;
        // ScriptHook VI NativeDB via ViceHook 0.9.0 (CC BY 4.0, see NOTICE.md).
        constexpr uint64_t ids[] = {
            0x6471F11FF69D8A77, 0x6C660BB25792A0F9, 0x09692FFDAAB262AC,
            0xBF7F4C4E327D05E8, 0x684259FCDFE3CE68, 0xF812ADA38B08B2CD,
            0x1DC2B631B0098B0A, 0xB8555AB50D3C3625
        };
        for (auto hash : ids) if (!nativeExists(hash)) return false;
        return true;
    }
    // Process-local reload interlock. Never persist or reclaim an id.
    bool claim() {
        char buf[2];
        return !GetEnvironmentVariableA("M01_MARKER_ACTIVE", buf, sizeof buf)
            && SetEnvironmentVariableA("M01_MARKER_ACTIVE", "1");
    }
    void release() { SetEnvironmentVariableA("M01_MARKER_ACTIVE", nullptr); }
    Entity player() { return PLAYER::PLAYER_PED_ID(); }
    Point origin(Entity e) {
        auto p = ENTITY::GET_ENTITY_COORDS(e, TRUE);
        return {p.x,p.y,p.z};
    }
    int add(Point p, Look look) {
        const char* style = look == Look::StoreBoat ? "blip_style_store" : "blip_style_objective";
        int id = MAP::BLIP_ADD_FOR_COORDS(joaat(style), {p.x,p.y,p.z});
        trace("add",id,p);
        return id;
    }
    void trace(const char* label, int id, Point p) {
        char msg[160];
        snprintf(msg,sizeof msg,"M01 %s %d %.6f %.6f %.6f",label,id,p.x,p.y,p.z);
        logLine(msg);
    }
    bool exists(int id) { return HUD::DOES_BLIP_EXIST(id); }
    Point position(int id) {
        auto p = HUD::GET_BLIP_COORDS(id);
        trace("read", id, {p.x,p.y,p.z});
        return {p.x,p.y,p.z};
    }
    void sprite(int id, Look look) {
        const char* icon = look == Look::StoreBoat ? "blip_boat" : "blip_objective";
        HUD::SET_BLIP_SPRITE(id, joaat(icon), FALSE);
    }
    bool move(int id, Point p) { return HUD::SET_BLIP_COORDS(id, {p.x,p.y,p.z}); }
    void remove(int id) {
        // Adapted from ACDevkit/Kerosene engine_vicehook.cpp (Kerosene-LICENSE).
        alignas(16) uint64_t cell[2] = {uint64_t(uint32_t(id)), 0};
        HUD::REMOVE_BLIP(Any(reinterpret_cast<uintptr_t>(cell)));
    }
};

static void run() {
    Game game;
    m01::Marker<Game> marker(game);
    char path[2048];
    wchar_t file[2048];
    int n = getLogPath(path, sizeof path);
    if (n <= 0 || n >= sizeof path || !game.available()) {
        logLine("M01 unavailable");
        for (;;) WAIT(1000);
    }
    auto slash = strrchr(path, '\\');
    if (!slash || strcpy_s(slash+1, sizeof path - (slash+1-path), "M01.txt")
        || !MultiByteToWideChar(CP_UTF8, 0, path, -1, file, 2048)) {
        logLine("M01 invalid path");
        for (;;) WAIT(1000);
    }
    // Ignore commands left behind by a previous session.
    DeleteFileW(file);
    logLine("M01 ready");
    for (;;) {
        WAIT(250);
        if (GetFileAttributesW(file) == INVALID_FILE_ATTRIBUTES) continue;
        FILE* f = nullptr;
        _wfopen_s(&f, file, L"rb");
        if (!f) continue;
        int key = fgetc(f);
        fclose(f);
        if (!DeleteFileW(file) || key == EOF || !strchr("cbmhsdp", key)) continue;
        auto result = marker.command(char(key));
        char line[200];
        snprintf(line, sizeof line, "M01 %c %s waypoint=%d route=%d", key, result,
            nativeExists(0x3954A11BDFD4E440) ? HUD::IS_WAYPOINT_ACTIVE() : -1,
            nativeExists(0x41605FF979625534) ? PATHFIND::GET_GPS_BLIP_ROUTE_FOUND() : -1);
        logLine(line);
    }
}
BOOL WINAPI DllMain(HMODULE mod, DWORD reason, LPVOID) {
    if (reason == DLL_PROCESS_ATTACH) scriptRegister(mod, run);
    if (reason == DLL_PROCESS_DETACH) scriptUnregister(mod);
    return TRUE;
}
