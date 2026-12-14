// F02. Opt-in, read-only fight trial probe. Standalone ViceHook script fiber.
// No hooks, patches, input injection or native setters. See research/fight-trials.md.
// Extends the F04b row with the rod tension, full rod flags, two script-set rod
// floats and the raw pad (buttons, triggers, both sticks) on the same tick clock.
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
        // The first eight match F04b. The last three cover the tension setter,
        // the flag setter's bit writes (after its thread-local access) and the tension shake comparison read here.
        struct Check { unsigned rva, size, hash; };
        constexpr Check checks[] = {
            {0x4ab25f0,127,0xb5a8b0a0}, {0x31fd00,60,0x85820ce1},
            {0x526e340,49,0x1a8f4758}, {0x4a83160,65,0x9293d2ba},
            {0x2c5eab0,54,0x76b6677f}, {0x2c66800,8,0xa487e7e9},
            {0x2c66750,31,0x19f1650a}, {0x2553d60,114,0x69d377b0},
            {0x4aa2480,101,0x918dce5d}, {0x4aa2353,290,0xdf6772cf}, {0x2c6be17,56,0x18f94c8d}
        };
        bool ok = true;
        for (auto c : checks) {
            unsigned h = 2166136261u;
            for (unsigned i = 0; i < c.size; ++i) h = (h ^ image[c.rva+i]) * 16777619u;
            if (h != c.hash) {
                char why[96];
                snprintf(why, sizeof why, "F02 check failed rva=0x%x", c.rva);
                logLine(why);
                ok = false;
            }
        }
        if (!ok) return false;
    } __except(EXCEPTION_EXECUTE_HANDLER) { return false; }
    // ScriptHook VI NativeDB via ViceHook 0.9.0, CC BY 4.0, see NOTICE.md.
    constexpr uint64_t ids[] = {
        0x6471F11FF69D8A77, 0x790A5E6474E3089F, 0x705AD601A6AD205C,
        0x582C0998B0981713, 0x6F9A64F38E2B40A7, 0xAD6886E212DF34E0,
        0x0430B50DC8065BD9, 0x26A8372BB81C7A4F, 0x93551A734004CA67
    };
    for (auto id : ids) if (!nativeExists(id)) { logLine("F02 check failed: native"); return false; }
    return true;
}

struct Row {
    uint64_t ms;
    unsigned timer;
    int mode = -1, phase = -1, flags = -1, active = -1;
    long long rod = -1;
    float input = NAN, speed = NAN, line = NAN, tension = NAN, f94 = NAN, f9c = NAN;
    int buttons = -1, lt = -1, rt = -1, lx = 0, ly = 0, rx = 0, ry = 0;
};

template<class T> static T readAt(Bytes base, unsigned offset) {
    T value;
    std::memcpy(&value, base + offset, sizeof value);
    return value;
}

// Resolve from a fresh two-cell player ref each tick, as F04b does.
// Never retain a dereferenceable reference or report an address in the log.
static bool sample(Row& r, Entity& player, uintptr_t& identity) {
    __try {
        r.ms = GetTickCount64();
        r.timer = MISC::GET_GAME_TIMER();
        VhPad pad{};
        if (getPadState(&pad)) {
            r.buttons = pad.buttons; r.lt = pad.leftTrigger; r.rt = pad.rightTrigger;
            r.lx = pad.thumbLX; r.ly = pad.thumbLY; r.rx = pad.thumbRX; r.ry = pad.thumbRY;
        }
        if (DLC::GET_IS_LOADING_SCREEN_ACTIVE() || STREAMING::IS_PLAYER_SWITCH_IN_PROGRESS()
            || !CAM::IS_SCREEN_FADED_IN() || !PLAYER::IS_PLAYER_PLAYING(PLAYER::GET_PLAYER_INDEX()))
            return true;
        player = PLAYER::PLAYER_PED_ID();
        if (!player.a) return true;
        r.mode = TASK::_GET_HOLD_TO_REEL_SETTING_ENABLED();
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
        // Unlike F04b, keep reading the rod through result and exit phases so a
        // break flag or a tension collapse after the fight remains visible.
        if (r.phase < 8 || r.phase > 13) return true;
        auto rod = reinterpret_cast<Bytes(*)(Bytes)>(reinterpret_cast<uintptr_t>(image) + 0x2c5eab0)(task);
        if (rod) {
            r.rod = readAt<unsigned>(rod, 0x2c);
            r.f94 = readAt<float>(rod, 0x94);
            r.tension = readAt<float>(rod, 0x98);
            r.f9c = readAt<float>(rod, 0x9c);
            r.line = reinterpret_cast<float(*)(unsigned)>(reinterpret_cast<uintptr_t>(image) + 0x2553d60)(
                readAt<unsigned>(rod, 0x54));
        }
        return true;
    } __except(EXCEPTION_EXECUTE_HANDLER) { return false; }
}

static void observe() {
    image = static_cast<Bytes>(getGameBase());
    if (!supported()) { logLine("F02 unavailable: build, signatures or natives"); return; }
    char line[320];
    // Read-only context: the shake threshold, struggle drag, angle escape and maximum distance tunables.
    __try {
        snprintf(line, sizeof line, "F02 tunables shake=%.9g drag=%u angle=%u maxdist=%.9g maxms=%u reel=%.9g",
                 readAt<float>(image, 0x9aa2d04), readAt<unsigned char>(image, 0x9aa2be9),
                 readAt<unsigned char>(image, 0x9aa30f8), readAt<float>(image, 0x9aa2d18),
                 readAt<unsigned>(image, 0x9aa2d1c), readAt<float>(image, 0x9aa2c68));
    } __except(EXCEPTION_EXECUTE_HANDLER) { logLine("F02 fault: tunables"); return; }
    logLine(line);
    logLine("F02 start ms,timer,epoch,mode,phase,flags,rod,active,input,speed,line,tension,f94,f9c,buttons,lt,rt,lx,ly,rx,ry");
    Entity last{};
    uintptr_t previous = 0;
    unsigned epoch = 0;
    uint64_t heartbeat = 0;
    for (unsigned count = 0; count < 150000;) {
        WAIT(0);
        Row r{};
        Entity player{};
        uintptr_t task = 0;
        if (!sample(r, player, task)) { logLine("F02 fault: stopped"); return; }
        const bool changed = task != previous || player != last;
        if (changed) { ++epoch; previous = task; last = player; }
        if (!task && !changed && r.ms < heartbeat) continue;
        heartbeat = r.ms + 1000;
        snprintf(line, sizeof line,
                 "F02 row %llu,%u,%u,%d,%d,%d,%lld,%d,%.6g,%.6g,%.6g,%.6g,%.6g,%.6g,%d,%d,%d,%d,%d,%d,%d",
                 r.ms, r.timer, epoch, r.mode, r.phase, r.flags, r.rod, r.active, r.input, r.speed,
                 r.line, r.tension, r.f94, r.f9c, r.buttons, r.lt, r.rt, r.lx, r.ly, r.rx, r.ry);
        logLine(line);
        ++count;
    }
    logLine("F02 limit: stopped");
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
