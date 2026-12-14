// F04b. Standalone ViceHook script fiber, no hooks, patches or input injection.
// Build-specific observations and provenance are documented in observation.md.
#include <natives.h>
#include <cstdio>
#include <cstring>
#include <cmath>

using Bytes = const unsigned char*;
static Bytes image;

static bool supported() {
    if (getGameVersion() != 1794606036 || !image) return false;
    __try {
        auto dos = reinterpret_cast<const IMAGE_DOS_HEADER*>(image);
        auto pe = reinterpret_cast<const IMAGE_NT_HEADERS64*>(image + dos->e_lfanew);
        if (pe->Signature != IMAGE_NT_SIGNATURE || pe->OptionalHeader.SizeOfImage != 0xb06d000)
            return false;
        // Locally derived FNV-1a fingerprints, not copies of executable code.
        struct Check { unsigned rva, size, hash; };
        constexpr Check checks[] = {
            {0x4ab25f0,127,0xb5a8b0a0}, {0x31fd00,60,0x85820ce1},
            {0x526e340,49,0x1a8f4758}, {0x4a83160,65,0x9293d2ba},
            {0x2c5eab0,54,0x76b6677f}, {0x2c66800,8,0xa487e7e9},
            {0x2c66750,31,0x19f1650a}, {0x2553d60,114,0x69d377b0}
        };
        for (auto c : checks) {
            unsigned h = 2166136261u;
            for (unsigned i = 0; i < c.size; ++i) h = (h ^ image[c.rva+i]) * 16777619u;
            if (h != c.hash) return false;
        }
    } __except(EXCEPTION_EXECUTE_HANDLER) { return false; }
    // ScriptHook VI NativeDB via ViceHook 0.9.0, CC BY 4.0, see NOTICE.md.
    constexpr uint64_t ids[] = {
        0x6471F11FF69D8A77, 0x790A5E6474E3089F, 0x705AD601A6AD205C,
        0x582C0998B0981713, 0x6F9A64F38E2B40A7, 0xAD6886E212DF34E0,
        0x0430B50DC8065BD9, 0x26A8372BB81C7A4F, 0x93551A734004CA67
    };
    for (auto id : ids) if (!nativeExists(id)) return false;
    return true;
}

struct Row {
    uint64_t ms;
    unsigned timer;
    int mode = -1, phase = -1, flags = -1, rod = -1, active = -1;
    float input = NAN, speed = NAN, coefficient = NAN, line = NAN;
    int stick = -1;
};

template<class T> static T readAt(Bytes base, unsigned offset) {
    T value;
    std::memcpy(&value, base + offset, sizeof value);
    return value;
}

// Resolve from a fresh two-cell player ref each tick, following the reel getter.
// Never retain a dereferenceable reference or report an address in the log.
static bool sample(Row& r, Entity& player, uintptr_t& identity) {
    __try {
        r.ms = GetTickCount64();
        r.timer = MISC::GET_GAME_TIMER();
        if (DLC::GET_IS_LOADING_SCREEN_ACTIVE() || STREAMING::IS_PLAYER_SWITCH_IN_PROGRESS()
            || !CAM::IS_SCREEN_FADED_IN() || !PLAYER::IS_PLAYER_PLAYING(PLAYER::GET_PLAYER_INDEX()))
            return true;
        player = PLAYER::PLAYER_PED_ID();
        if (!player.a) return true;
        r.mode = TASK::_GET_HOLD_TO_REEL_SETTING_ENABLED();
        r.coefficient = readAt<float>(image, 0x9aa2c68);
        alignas(16) Entity copy = player;
        auto ped = reinterpret_cast<Bytes(*)(Entity*)>(reinterpret_cast<uintptr_t>(image) + 0x526e340)(&copy);
        if (!ped) return true;
        auto task = reinterpret_cast<Bytes(*)(Bytes)>(reinterpret_cast<uintptr_t>(image) + 0x31fd00)(ped);
        if (!task) return true;
        identity = reinterpret_cast<uintptr_t>(task);
        r.phase = (readAt<unsigned>(task, 0xd0) >> 18) & 127;
        r.flags = (readAt<unsigned short>(task, 0x3c0) >> 6) & 3;
        r.speed = readAt<float>(task, 0x808);
        alignas(16) float out[4] = {NAN};
        r.active = _UNNAMED::_0x790A5E6474E3089F(player, reinterpret_cast<Any>(out));
        r.input = out[0];
        if (r.phase != 8 && r.phase != 9) return true;
        auto rod = reinterpret_cast<Bytes(*)(Bytes)>(reinterpret_cast<uintptr_t>(image) + 0x2c5eab0)(task);
        if (rod) {
            r.rod = readAt<unsigned char>(rod, 0x2c);
            r.line = reinterpret_cast<float(*)(unsigned)>(reinterpret_cast<uintptr_t>(image) + 0x2553d60)(
                readAt<unsigned>(rod, 0x54));
        }
        VhPad pad{};
        if (getPadState(&pad))
            r.stick = int(std::hypot(double(pad.thumbRX), double(pad.thumbRY)));
        return true;
    } __except(EXCEPTION_EXECUTE_HANDLER) { return false; }
}

static void observe() {
    image = static_cast<Bytes>(getGameBase());
    if (!supported()) { logLine("F04b unavailable: build, signatures or natives"); return; }
    // Private log through the SDK. No gameplay or landing callback is installed.
    logLine("F04b start ms,timer,epoch,mode,phase,flags,rod,active,input,speed,coefficient,line,stick");
    Entity last{};
    uintptr_t previous = 0;
    unsigned epoch = 0;
    uint64_t heartbeat = 0;
    for (unsigned count = 0; count < 60000;) {
        WAIT(0);
        Row r{};
        Entity player{};
        uintptr_t task = 0;
        if (!sample(r, player, task)) { logLine("F04b fault: stopped"); return; }
        const bool changed = task != previous || player != last;
        if (changed) { ++epoch; previous = task; last = player; }
        if (!task && !changed && r.ms < heartbeat) continue;
        heartbeat = r.ms + 1000;
        char line[256];
        snprintf(line, sizeof line, "F04b row %llu,%u,%u,%d,%d,%d,%d,%d,%.9g,%.9g,%.9g,%.9g,%d",
                 r.ms, r.timer, epoch, r.mode, r.phase, r.flags, r.rod, r.active,
                 r.input, r.speed, r.coefficient, r.line, r.stick);
        logLine(line);
        ++count;
    }
    logLine("F04b limit: stopped");
}

static void run() {
    observe();
    for (;;) WAIT(1000);
}
BOOL WINAPI DllMain(HMODULE mod, DWORD reason, LPVOID) {
    if (reason == DLL_PROCESS_ATTACH) scriptRegister(mod, run);
    if (reason == DLL_PROCESS_DETACH) scriptUnregister(mod);
    return TRUE;
}
