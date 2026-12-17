// E02g, one disposable free-roam session. Only the script fiber calls game APIs.
#include "../../markers/vicehook.h"
#include "natives.h"
#include <initializer_list>
#include <cstdio>
#include "lua.hpp"
#include "embedded.h"

namespace {
lua_State* vm;
m02::ViceHookMarkers api;
m02::ShopMarker<m02::ViceHookMarkers> marker(api);
bool place, hide, suspend;

void keyboard(DWORD key, WORD, BYTE, BOOL, BOOL, BOOL wasDown, BOOL up) {
    if (wasDown || up) return;
    if (key == VK_NEXT) place = true;
    if (key == VK_PRIOR) hide = true;
    if (key == VK_END || key == VK_ESCAPE || key == VK_UP || key == VK_F10)
        suspend = true;
}

int note(lua_State* L) {
    char buf[512];
    snprintf(buf, sizeof buf, "E02g %llu %s", GetTickCount64(), luaL_checkstring(L, 1));
    logLine(buf);
    return 0;
}

bool start() {
    vm = luaL_newstate();
    if (!vm) return false;
    const luaL_Reg libs[] = {{"_G",luaopen_base}, {"table",luaopen_table},
                             {"math",luaopen_math}, {"string",luaopen_string}};
    for (const auto& lib : libs) {
        lua_pushcfunction(vm, lib.func);
        if (lua_pcall(vm, 0, 1, 0)) return false;
        lua_setglobal(vm, lib.name);
    }
    if (luaL_loadbuffer(vm, dock, sizeof dock-1, "dock")) return false;
    for (auto text : {shop, counter, ledger}) {
        if (luaL_loadstring(vm, text) || lua_pcall(vm, 0, 1, 0)) return false;
    }
    lua_pushstring(vm, species);
    lua_pushstring(vm, guide);
    lua_pushcfunction(vm, note);
    return !lua_pcall(vm, 6, 1, 0) && lua_isfunction(vm, 1);
}

void shutdown() {
    if (vm) lua_close(vm);
    vm = nullptr;
}

void line(int row, const char* text, unsigned colour) {
    float size = .021f;
    float width = getTextWidth(text, size);
    if (width > .412f) size *= .412f / width;
    // Wine GDI clipped final glyphs in the trial. Leave spare advance at the end.
    char padded[512];
    snprintf(padded, sizeof padded, "%s    ", text);
    drawText(padded, .295f, .156f + .031f * row, size, colour, 0);
}

void paint() {
    int rows = int(lua_rawlen(vm, 3));
    drawRect(.28f, .145f, .44f, .024f+.031f*(rows+1), 0x081d2ef2);
    drawRect(.28f, .145f, .004f, .024f+.031f*(rows+1), 0x49dbc2ff);
    line(0, marker.status() == m02::Status::Shown ?
        "DOCK TRIAL    /    Synthetic only    /    PgUp hide dot" :
        "DOCK TRIAL    /    Synthetic only    /    No marker", 0x69f2d5ff);
    for (int i=1; i<=rows; ++i) {
        lua_rawgeti(vm, 3, i);
        const char* text = lua_tostring(vm, -1);
        if (text) line(i, text, *text == '>' ? 0xffd26fff : 0xffffffff);
        lua_pop(vm, 1);
    }
}

void run() {
    if (getGameVersion()!=1794606036 || getHookVersion()!=0x000a01 ||
        !nativeExists(0x6471F11FF69D8A77ull) || !nativeExists(0x6C660BB25792A0F9ull) ||
        !nativeExists(0xE2DA35F466854298ull) || !nativeExists(0x7D0DA88AD501AD08ull)) {
        logLine("E02g unavailable build or native");
        return;
    }
    if (!start()) {
        logLine(vm && lua_isstring(vm,-1) ? lua_tostring(vm,-1) : "E02g Lua init failed");
        shutdown();
        return;
    }
    api.bind();
    logLine("E02g ready / PgDn place on foot");
    Entity owner{};
    ULONGLONG last = 0;
    int connected = -1;
    for (;;) {
        WAIT(0);
        VhPad pad{};
        int present = !!getPadState(&pad);
        if (connected != present) {
            logLine(present ? "E02g controller detected" : "E02g no controller");
            connected = present;
        }
        if (!owner.valid() && !place) { hide = suspend = false; continue; }
        auto now = GetTickCount64();
        auto ped = PLAYER::PLAYER_PED_ID();
        if (owner.valid() && (owner != ped || now-last > 5000)) {
            marker.invalidate();
            logLine(owner != ped ? "E02g retired: player changed" : "E02g retired: long tick gap");
            showNotification("Dock trial ended. Marker ownership uncertain.");
            break;
        }
        if (last && now-last >= 450) suspend = true; // input block expires at 500 ms
        last = now;
        DWORD pid = 0;
        GetWindowThreadProcessId(GetForegroundWindow(), &pid);
        if (pid != GetCurrentProcessId() || (GetAsyncKeyState(getHookKey(VH_KEY_CONSOLE)) & 0x8000))
            suspend = true;
        auto at = ped.valid() ? ENTITY::GET_ENTITY_COORDS(ped, TRUE) : Vector3{};
        m02::Point point{at.x,at.y,at.z};
        bool valid = m02::valid(point) && !PED::IS_PED_IN_ANY_VEHICLE(ped,FALSE,FALSE,FALSE);
        if (ped.valid() && PED::IS_PED_RUNNING_MOBILE_PHONE_TASK(ped,FALSE)) suspend = true;
        const char* command = suspend ? "suspend" : "";
        if (place && valid && !suspend) {
            command = owner.valid() ? "resume" : "place";
            if (!owner.valid()) {
                owner = ped;
                logLine(marker.show(point) == m02::Status::Shown ?
                    "E02g marker added" : "E02g marker unavailable");
            }
        } else if (place) {
            logLine("E02g place/resume refused");
            showNotification("Dock trial unavailable. Close other UI and stand on foot.");
        }
        if (hide && marker.status() == m02::Status::Shown)
            logLine(marker.hide() == m02::Status::Off ? "E02g marker removed" : "E02g removal uncertain");
        place = hide = suspend = false;
        if (!owner.valid()) continue;

        lua_pushvalue(vm, 1);
        lua_pushinteger(vm, now);
        if (valid) {
            lua_createtable(vm, 0, 4);
            lua_pushnumber(vm, at.x); lua_setfield(vm,-2,"x");
            lua_pushnumber(vm, at.y); lua_setfield(vm,-2,"y");
            lua_pushnumber(vm, at.z); lua_setfield(vm,-2,"z");
            lua_pushboolean(vm, true); lua_setfield(vm,-2,"verified");
        } else lua_pushnil(vm);
        if (present) lua_pushinteger(vm, pad.buttons);
        else lua_pushnil(vm);
        lua_pushstring(vm, command);
        if (lua_pcall(vm,4,2,0)) {
            logLine(lua_tostring(vm,-1));
            marker.hide();
            break;
        }
        if (lua_toboolean(vm,2)) blockGameInput(VH_BLOCK_PAD_NAV);
        if (lua_istable(vm,3)) paint();
        lua_settop(vm,1);
    }
    shutdown();
}
}

BOOL WINAPI DllMain(HMODULE mod, DWORD reason, LPVOID) {
    if (reason == DLL_PROCESS_ATTACH) {
        scriptRegister(mod, run);
        keyboardHandlerRegister(keyboard);
        unloadHandlerRegister(mod, shutdown); // ViceHook removes its registered markers on reload
    } else if (reason == DLL_PROCESS_DETACH) {
        keyboardHandlerUnregister(keyboard);
        scriptUnregister(mod);
    }
    return TRUE;
}
