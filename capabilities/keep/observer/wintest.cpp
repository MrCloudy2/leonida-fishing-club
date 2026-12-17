// E01d Windows check: the real ClubKeepObserver.asi loaded by a stand-in host. Built twice by wintest.sh:
//   -DFAKE_VICEHOOK  ViceHook.dll with the nine exports the plugin imports (script fiber, watchers, unload handler)
//   (default)        wintest.exe: loads mods\ClubKeepObserver.asi, runs frames, calls the watchers from four
//                    threads, unloads, then checks the log the plugin wrote. Nothing here is the game or ViceHook.
#include <windows.h>
#include <atomic>
#include <cstdint>
#include <cstdio>
#include <string>
#include <thread>
#include <vector>

typedef void (*NativeWatcher)(uint64_t id, const uint64_t* args, int argc, const uint64_t* ret);
struct VhFlow { BOOL running, ticking, busy; int activeNodes; };
struct VhPad { WORD buttons; BYTE lt, rt; SHORT lx, ly, rx, ry; };

#ifdef FAKE_VICEHOOK
#define API extern "C" __declspec(dllexport)
static void (*g_main)() = nullptr;
static void (*g_unload)() = nullptr;
static LPVOID g_host = nullptr, g_script = nullptr;
static std::vector<std::pair<uint64_t, NativeWatcher>> g_watch;
static WORD g_pad = 0;
API void scriptRegister(HMODULE, void (*main)()) { g_main = main; }
API void scriptUnregister(HMODULE) {}
API void scriptWait(DWORD) { SwitchToFiber(g_host); }
API BOOL nativeWatch(uint64_t id, NativeWatcher w) { g_watch.push_back({id, w}); return TRUE; }
API void unloadHandlerRegister(HMODULE, void (*h)()) { g_unload = h; }
API BOOL getPadState(VhPad* p) { *p = VhPad{}; p->buttons = g_pad; return TRUE; }
API BOOL getFlowState(VhFlow* f) { *f = VhFlow{TRUE, TRUE, FALSE, 3}; return TRUE; }
API uint32_t getGameVersion() { return 1794606036u; }
API void logLine(const char* s) { std::printf("  ViceHook.log: %s\n", s); }
// Host side.
API void fakeFrames(int n) {
    if (!g_script) g_script = CreateFiber(0, [](LPVOID) { g_main(); }, nullptr);
    for (int i = 0; i < n; ++i) SwitchToFiber(g_script);
}
API void fakeStart() { g_host = ConvertThreadToFiber(nullptr); }
API int fakeWatchers() { return int(g_watch.size()); }
API void fakeCall(uint64_t id, const uint64_t* args, int argc, uint64_t ret) {
    for (auto& w : g_watch) if (w.first == id) w.second(id, args, argc, &ret);
}
API void fakePad(WORD b) { g_pad = b; }
API void fakeUnload() { if (g_unload) g_unload(); g_watch.clear(); }
BOOL APIENTRY DllMain(HMODULE, DWORD, LPVOID) { return TRUE; }
#else
#define IMPORT extern "C" __declspec(dllimport)
IMPORT void fakeFrames(int);
IMPORT void fakeStart();
IMPORT int fakeWatchers();
IMPORT void fakeCall(uint64_t, const uint64_t*, int, uint64_t);
IMPORT void fakePad(WORD);
IMPORT void fakeUnload();

static int failures = 0;
#define CHECK(c) do { if (!(c)) { std::printf("FAILED line %d: %s\n", __LINE__, #c); ++failures; } } while (0)

int main() {
    // The same session formula as the Club hook (bridge.inc), so the plugin accepts this journal.
    uint64_t session = GetCurrentProcessId();
    FILETIME made{}, e{}, k{}, u{};
    GetProcessTimes(GetCurrentProcess(), &made, &e, &k, &u);
    session ^= (uint64_t(made.dwHighDateTime) << 32) | made.dwLowDateTime;
    CreateDirectoryA("mods\\scripts", nullptr);
    CreateDirectoryA("mods\\scripts\\Club", nullptr);
    DeleteFileA("mods\\scripts\\Club\\keep-observer.log");
    FILE* f = std::fopen("mods\\scripts\\Club\\landings.txt", "wb");
    std::fprintf(f, "%llu\n1 7EFE132328B8A025 0.75 1\n", (unsigned long long)session);
    std::fclose(f);
    fakeStart();
    HMODULE plugin = LoadLibraryA("mods\\ClubKeepObserver.asi");
    CHECK(plugin != nullptr);
    if (!plugin) return 1;
    fakeFrames(3);
    CHECK(fakeWatchers() == 10);
    // A catch screen and a release, from four game threads at once, while the script fiber drains.
    const uint64_t screen = 0x17C0A88F751A05B8ull, create = 0x80354D9FD1E3C19Full, flag = 0x0F456975F69039B3ull;
    uint64_t on[1] = {1}, off[1] = {0};
    fakeCall(screen, on, 1, 0);
    uint64_t tb[11] = {0x7FBDC842, 0, 0, 0x11, 0x22, 0, 0, 1, 0, 0, 0};
    fakeCall(create, tb, 11, 0x51);
    std::atomic<int> done{0};
    std::vector<std::thread> pool;
    for (int t = 0; t < 4; ++t)
        pool.emplace_back([&] {
            uint64_t ui[1] = {0};
            for (int i = 0; i < 500; ++i) fakeCall(0x48F7582B86E94FA9ull, ui, 1, 0);
            done++;
        });
    while (done < 4) fakeFrames(1);
    for (auto& th : pool) th.join();
    fakePad(0x2000);
    fakeFrames(2);
    fakeCall(screen, off, 1, 0);
    uint64_t release[4] = {0x11, 0x22, 32, 1};
    fakeCall(flag, release, 4, 0);
    fakePad(0);
    fakeFrames(2);
    fakeUnload();
    fakeCall(flag, release, 4, 0);  // after unload: not delivered, not logged
    FreeLibrary(plugin);
    f = std::fopen("mods\\scripts\\Club\\keep-observer.log", "rb");
    CHECK(f != nullptr);
    if (!f) return 1;
    std::string log;
    char buf[4096];
    size_t n;
    while ((n = std::fread(buf, 1, sizeof buf, f)) > 0) log.append(buf, n);
    std::fclose(f);
    CHECK(log.rfind("E01B1 session=", 0) == 0 && log.find("observers=10/10 lock=none source=watch") != std::string::npos);
    CHECK(log.find(" landing landing=1 screen=0 ped=- a=1 b=7efe132328b8a025") != std::string::npos);
    CHECK(log.find(" screen-on landing=1 screen=1") != std::string::npos);
    CHECK(log.find(" prompt landing=1 screen=1 ped=screen-ped a=7fbdc842 b=51") != std::string::npos);
    size_t sends = 0;
    for (size_t at = log.find(" ui-send "); at != std::string::npos; at = log.find(" ui-send ", at + 1)) ++sends;
    unsigned long long dropped = 0;
    const size_t d = log.find(" dropped ");
    if (d != std::string::npos) dropped = std::strtoull(log.c_str() + d + 9, nullptr, 10);
    CHECK(sends + dropped == 2000);
    CHECK(log.find(" pad-down landing=1 screen=1 ped=- a=b") != std::string::npos);
    size_t releases = 0;
    for (size_t at = log.find("ped=screen-ped a=20 b=1"); at != std::string::npos; at = log.find("ped=screen-ped a=20 b=1", at + 1)) ++releases;
    CHECK(releases == 1);
    std::printf("%s  real .asi under Wine: loaded, 10 watchers, %zu threaded calls kept, %llu dropped, release logged once, unloaded\n",
                failures ? "FAIL" : "ok", sends, dropped);
    return failures ? 1 : 0;
}
#endif
