// Stand-in handlers, following upstream tests/selftest.cpp. No game or saves.
// Link the patched trace and overlay objects, with core here for its fake bindings.
#include "core.cpp"
#include "landing.h"
#include <cassert>
#include <filesystem>
#include <fstream>

namespace {
int calls, watched;
__declspec(noinline) void model(NativeContext* c) { ++calls; c->ret[0] = 123; }
__declspec(noinline) void bone(NativeContext* c) { ++calls; c->ret[0] = 456; }
__declspec(noinline) void weight(NativeContext* c) { ++calls; c->ret[0] = 789; }

void watch(uint64_t id, const uint64_t* args, int n, const uint64_t* result) {
    assert(id == club::modelId && n == 2 && args[1] == 9 && result[0] == 123);
    ++watched;
}

void land(uint64_t entity) {
    uint64_t args[] = {entity, 9, 1079470075, 0x40000000}, ret[4]{};
    NativeContext ctx{args, ret, 2, 1};
    Handler volatile handlers[] = {model, bone, weight};
    for (auto handler : handlers) {
        handler(&ctx);
        ++ctx.argc;
    }
    traceTick();
}
}

int main() {
    namespace fs = std::filesystem;
    auto dir = fs::temp_directory_path() / ("club-test-" + std::to_string(GetCurrentProcessId()) + "-" +
                                           std::to_string(GetTickCount64()));
    assert(fs::create_directory(dir));
    auto clubDir = dir / "scripts" / "Club";
    fs::create_directories(clubDir);
    std::ofstream(clubDir / "main.lua") << "-- synthetic";
    g_dir = dir.wstring();
    g_build = 1794606036;
    g_natives[club::modelId] = reinterpret_cast<void*>(&model);
    g_natives[club::boneId] = reinterpret_cast<void*>(&bone);
    g_natives[club::weightId] = reinterpret_cast<void*>(&weight);
    assert(MH_Initialize() == MH_OK);
    indexTable();
    assert(!nativeWatch(club::modelId, watch)); // refused outside the tick thread
    g_tickThread = GetCurrentThreadId();
    traceTick();
    assert(nativeWatch(club::modelId, watch));
    land(1);
    land(1); // same fish, no second journal row
    assert(watched == 2);
    watchersDrop();
    land(2);
    assert(watched == 2);
    assert(traceNatives("0x6DEF2C9A2589560C").find("tracing 1 natives") == 0);
    traceStop();
    land(3);
    assert(traceFindStart({"123"}).find("watching ") == 0);
    traceStop();
    land(4);
    assert(calls == 15);
    std::ifstream journal(clubDir / "landings.txt");
    uint64_t session, seq, key, tag;
    double lb;
    assert(journal >> session && session);
    for (int i = 1; i <= 4; ++i) {
        assert(journal >> seq >> std::hex >> key >> std::dec >> lb >> tag);
        assert(seq == i && key == 123 && lb == 2 && tag == 1079470075);
    }
    assert(!(journal >> seq));
    journal.close();
    // ViceTrace.log stays open until exit. The runner owns the temporary folder.
    puts("PASS Club journal, deduplication, watcher reload, untrace and find off");
}
