// E01d · ClubKeepObserver.asi: passive Keep evidence for the Club on ViceHook 0.13.0 (V02), as a standalone plugin.
// It does not modify ViceHook. It is opt-in: it does nothing unless mods/scripts/Club/keep-observer.on exists and the game
// is Xbox Series 1.0.2.1.
//
// Watchers (nativeWatch, game worker threads) only call Collector::watch: two atomics and a ring copy. The script
// fiber registers the watchers, reads the Club landing journal, samples the pad and the story flow (read-only),
// and appends mods/scripts/Club/keep-observer.log. Nothing calls a native on a watcher thread. Nothing writes a ped
// flag, creates or deletes a prompt, blocks or injects input, holds a release or touches the cooler or a ledger.
#include "main.h"
#include "watch.h"
#include <cstdio>
#include <string>

namespace {
HMODULE g_module = nullptr;
keepwatch::Collector g_collector;
std::wstring g_dir, g_log;
uint64_t g_session = 0;
bool g_running = false;

void watcher(uint64_t id, const uint64_t* args, int argc, const uint64_t* ret) {
    g_collector.watch(id, args, argc, ret, GetTickCount64());
}

void append(const std::string& text) {
    if (text.empty() || g_log.empty()) return;
    FILE* f = nullptr;
    if (_wfopen_s(&f, g_log.c_str(), L"ab") || !f) return;
    fwrite(text.data(), 1, text.size(), f);
    fclose(f);
}

std::string readSmall(const std::wstring& path) {
    FILE* f = nullptr;
    if (_wfopen_s(&f, path.c_str(), L"rb") || !f) return std::string();
    std::string text(64 * 1024, '\0');
    const size_t n = fread(&text[0], 1, text.size(), f);
    fclose(f);
    text.resize(n);
    return text;
}

// The Club hook's process session (bridge.inc): process id xor the process creation time.
uint64_t processSession() {
    uint64_t s = GetCurrentProcessId();
    FILETIME made{}, end{}, kernel{}, user{};
    if (GetProcessTimes(GetCurrentProcess(), &made, &end, &kernel, &user))
        s ^= (uint64_t(made.dwHighDateTime) << 32) | made.dwLowDateTime;
    return s;
}

std::wstring clubDir() {
    wchar_t path[MAX_PATH]{};
    if (!GetModuleFileNameW(g_module, path, MAX_PATH)) return std::wstring();
    std::wstring dir(path);
    const size_t slash = dir.find_last_of(L"\\/");
    if (slash == std::wstring::npos) return std::wstring();
    return dir.substr(0, slash) + L"\\scripts\\Club\\";
}

// Runs on the script thread before a reload unloads this plugin. Short: one drain and one append.
void onUnload() {
    if (!g_running) return;
    append(g_collector.stop(GetTickCount64()));
    g_running = false;
}

void scriptMain() {
    g_dir = clubDir();
    if (g_dir.empty() || GetFileAttributesW((g_dir + L"keep-observer.on").c_str()) == INVALID_FILE_ATTRIBUTES) {
        for (;;) WAIT(1000);  // not opted in: stay idle
    }
    if (getGameVersion() != 1794606036u) {
        logLine("Club keep observer: unsupported game build, idle");
        for (;;) WAIT(1000);
    }
    g_log = g_dir + L"keep-observer.log";
    g_session = processSession();
    int registered = 0;
    for (auto id : keeptrial::watched) registered += nativeWatch(id, &watcher) ? 1 : 0;
    append(g_collector.start(registered, g_session));
    g_running = true;
    char note[128];
    std::snprintf(note, sizeof note, "Club keep observer: %s, %d/%d watchers (passive)",
                  g_collector.enabled() ? "observing" : "incomplete, logging only the header", registered,
                  int(sizeof keeptrial::watched / sizeof keeptrial::watched[0]));
    logLine(note);
    uint64_t nextJournal = 0, nextFlow = 0;
    keepwatch::Journal journal;
    keepwatch::Flow flow = keepwatch::Flow::Unknown;
    for (;;) {
        const uint64_t now = GetTickCount64();
        if (now >= nextJournal) {
            keepwatch::Journal j;
            if (keepwatch::parseJournal(readSmall(g_dir + L"landings.txt"), g_session, j)) journal = j;
            nextJournal = now + 250;
        }
        if (now >= nextFlow) {
            VhFlow f{};
            flow = getFlowState(&f) ? (f.ticking ? keepwatch::Flow::Free : keepwatch::Flow::Held) : keepwatch::Flow::Unknown;
            nextFlow = now + 500;
        }
        VhPad pad{};
        const uint16_t buttons = getPadState(&pad) ? pad.buttons : 0;
        append(g_collector.drain(now, journal, buttons, flow));
        WAIT(0);
    }
}
}  // namespace

BOOL APIENTRY DllMain(HMODULE module, DWORD reason, LPVOID) {
    if (reason == DLL_PROCESS_ATTACH) {
        g_module = module;
        DisableThreadLibraryCalls(module);
        unloadHandlerRegister(module, onUnload);
        scriptRegister(module, scriptMain);
    } else if (reason == DLL_PROCESS_DETACH) {
        scriptUnregister(module);
    }
    return TRUE;
}
