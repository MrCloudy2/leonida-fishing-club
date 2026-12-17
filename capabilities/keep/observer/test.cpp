// E01d observer core: offline tests (C++17, threads). Synthetic native calls go through Collector::watch exactly
// as nativeWatch would deliver them, from several threads. The fixture logs are classified by test_observer.py.
// Usage: test <fixture folder> [private E01b keep-trial.log to re-run through the new path]
#include "watch.h"
#include <cstdlib>
#include <fstream>
#include <iostream>
#include <set>
#include <sstream>
#include <thread>

using namespace keepwatch;

static int failures = 0;
#define CHECK(c) do { if (!(c)) { std::cerr << __FILE__ << ":" << __LINE__ << " failed: " #c "\n"; ++failures; } } while (0)

constexpr uint64_t P0 = 0x1234567890ABull, P1 = 0x00DEADBEEF01ull;  // synthetic player cells
constexpr uint64_t O0 = 0x99990000AAAAull, O1 = 0x77770000BBBBull;  // another ped
constexpr uint64_t SESSION = 0x5150;
static std::string dir;

// One plugin lifetime: watchers deliver calls, the script fiber drains once a frame.
struct Sim {
    Collector c;
    uint64_t now = 1000;
    Journal journal;
    uint16_t pad = 0;
    std::string log;
    explicit Sim(int registered = 10) { log = c.start(registered, SESSION); }
    void call(uint64_t id, std::initializer_list<uint64_t> cells, uint64_t ret = 0) {
        uint64_t args[12]{};
        int n = 0;
        for (auto x : cells) args[n++] = x;
        c.watch(id, args, n, &ret, now);
    }
    void tick() { log += c.drain(now, journal, pad, Flow::Free); }
    void wait(uint64_t ms) { for (uint64_t t = 0; t < ms; t += 33) { now += 33; tick(); } }
    void land() { journal.seq++; journal.model = 0x1111; wait(100); }
    void screen(bool on) { call(screenId, {on ? 1u : 0u}); }
    void throwBack(uint64_t a = P0, uint64_t b = P1) { call(createId, {throwBackAction, 0, 0, a, b, 0, 0, 1, 0, 0, 0}, 0x51); }
    void keepPrompt(uint64_t a = P0, uint64_t b = P1, uint64_t h = 0x52) { call(createId, {keepAction, 0, 0, a, b, 0, 0, 1, 0, 0, 0}, h); }
    void flag(uint32_t f, bool on, uint64_t a = P0, uint64_t b = P1) { call(pedFlagId, {a, b, f, on ? 1u : 0u}); }
    void catchScreen() { land(); wait(4700); screen(true); throwBack(); tick(); }
    // The release frame seen live on VODKA 0.7.5 (E01b): delete, UI sends, two screen-offs, post, flag 32.
    void releaseFrame() {
        pad = 0x2000; tick();
        call(deleteId, {0x51}); call(uiSendId, {0}); call(uiSendId, {0}); call(uiSendId, {0});
        screen(false); call(uiPostId, {0}); screen(false); flag(releaseFlag, true);
        pad = 0; tick();
        wait(3990);
        flag(releaseFlag, false); call(uiPostId, {0}); screen(false); tick();
    }
    // The dinner mission as expected (never observed): game Keep prompt with callback, A, flag 1<<11, close.
    void missionKeep() {
        keepPrompt(); call(callbackId, {0x52, 0x9}); tick();
        pad = 0x1000; tick(); pad = 0; tick();
        flag(missionKeepFlag, true); screen(false); tick(); wait(3000);
    }
    void save(const std::string& name) { log += c.stop(now); std::ofstream(dir + "/" + name + ".log") << log; }
};

static size_t count(const std::string& s, const std::string& what) {
    size_t n = 0;
    for (size_t at = s.find(what); at != std::string::npos; at = s.find(what, at + 1)) ++n;
    return n;
}

// The private E01b live log, re-run through the new collection path. Overlay lines (the old trial's lock text) and
// the header differ by design; every other line must come out identical.
static std::string rerun(const std::string& text, std::string& expect) {
    Collector c;
    std::string out = c.start(10, SESSION);
    Journal j;
    uint16_t pad = 0;
    std::istringstream in(text);
    std::string line;
    const std::pair<const char*, uint64_t> ids[] = {{"screen-on", screenId}, {"screen-off", screenId}, {"prompt", createId},
        {"prompt-delete", deleteId}, {"prompt-callback", callbackId}, {"flag", pedFlagId}, {"task-clear", clearId},
        {"ui-send", uiSendId}, {"ui-post", uiPostId}, {"entity-unneeded", noLongerNeededId}, {"entity-delete", destroyId}};
    while (std::getline(in, line)) {
        if (line.rfind("E01B1", 0) == 0) continue;
        char kind[32], tag[16];
        unsigned long long ms, landing, screen, a, b;
        if (std::sscanf(line.c_str(), "%llu %31s landing=%llu screen=%llu ped=%15s a=%llx b=%llx", &ms, kind, &landing,
                        &screen, tag, &a, &b) != 7) { out += "UNPARSED\n"; continue; }
        const std::string k = kind, t = tag;
        if (k == "overlay-on" || k == "overlay-off") continue;
        expect += line + "\n";
        uint64_t c0 = 0, c1 = 0;
        if (t == "screen-ped" || t == "?") { c0 = P0; c1 = P1; } else if (t == "other-ped") { c0 = O0; c1 = O1; }
        if (k == "landing") {
            out += c.drain(ms, j, pad, Flow::Unknown);
            j.seq = landing; j.model = b;
            out += c.drain(ms, j, pad, Flow::Unknown);
            continue;
        }
        if (k == "pad-down" || k == "pad-up") {
            const uint16_t bit = a == 0xA ? 0x1000 : 0x2000;
            pad = k == "pad-down" ? pad | bit : pad & ~bit;
            out += c.drain(ms, j, pad, Flow::Unknown);
            continue;
        }
        uint64_t id = 0;
        for (auto& p : ids) if (k == p.first) id = p.second;
        uint64_t args[12]{}, ret = 0;
        int n = 4;
        if (id == screenId) args[0] = k == "screen-on";
        else if (id == createId) { args[0] = a; args[3] = c0; args[4] = c1; ret = b; n = 11; }
        else if (id == deleteId || id == callbackId) args[0] = b;
        else if (id == pedFlagId) { args[0] = c0; args[1] = c1; args[2] = a; args[3] = b; }
        else if (id == clearId) { args[0] = c0; args[1] = c1; }
        c.watch(id, args, n, &ret, ms);
        out += c.drain(ms, j, pad, Flow::Unknown);
    }
    out += c.stop(0);
    return out;
}

int main(int argc, char** argv) {
    if (argc < 2) { std::cerr << "usage: test <fixture folder> [live log]\n"; return 2; }
    dir = argv[1];

    {   // Four watcher threads at once, a draining script fiber: every call is a line or a counted drop.
        Collector c;
        c.start(10, SESSION);
        uint64_t args[12]{};
        args[0] = 1;
        c.watch(screenId, args, 1, nullptr, 1);  // open a window so every prompt is kept
        constexpr int threads = 4, each = 60000;
        std::atomic<bool> go{false};
        std::vector<std::thread> pool;
        for (int t = 0; t < threads; ++t)
            pool.emplace_back([&, t] {
                while (!go) {}
                for (int i = 0; i < each; ++i) {
                    uint64_t a[12]{uint64_t(throwBackAction), 0, 0, uint64_t(t + 1), uint64_t(i), 0, 0, 1, 0, 0, 0};
                    uint64_t ret = uint64_t(t) * each + uint64_t(i);
                    c.watch(createId, a, 11, &ret, 2);
                }
            });
        std::string out;
        go = true;
        std::thread([&] { for (int k = 0; k < 4000; ++k) out += c.drain(3, Journal{}, 0, Flow::Free); }).join();
        for (auto& th : pool) th.join();
        for (int k = 0; k < 400; ++k) out += c.drain(4, Journal{}, 0, Flow::Free);
        size_t lines = 0, drops = 0;
        std::set<std::string> seen;
        std::istringstream in(out);
        std::string l;
        bool dup = false;
        while (std::getline(in, l)) {
            unsigned long long d;
            if (std::sscanf(l.c_str(), "%*u dropped %llu", &d) == 1) { drops += d; continue; }
            if (l.find(" prompt ") == std::string::npos) continue;
            ++lines;
            const std::string b = l.substr(l.find(" b="));
            dup |= !seen.insert(b).second;
        }
        CHECK(lines + drops == size_t(threads) * each && !dup);
        std::cout << "ok  4 watcher threads x " << each << ": " << lines << " lines, " << drops
                  << " counted drops, none duplicated or lost silently\n";
    }
    {   // Overflow without a drain: the ring keeps the oldest 4096 and reports the rest.
        Sim s;
        s.screen(true);
        for (int i = 0; i < 5000; ++i) s.throwBack(P0, uint64_t(i) + 1);
        s.tick();
        while (s.log.find(" dropped ") == std::string::npos) s.tick();
        CHECK(s.log.find(" dropped 905") != std::string::npos);  // 5001 calls, 4096 slots
        std::cout << "ok  overflow is reported as dropped 905\n";
    }
    {   // A final burst larger than a frame must not disappear at unload.
        Sim s;
        s.screen(true);
        for (size_t i = 0; i < Collector::kRing - 1; ++i) s.throwBack(P0, i + 1);
        auto tail = s.c.stop(s.now);
        CHECK(count(tail, "\n") == Collector::kRing);
        s.c.start(10, SESSION);
        CHECK(s.c.stop(s.now).empty());
        std::cout << "ok  full ring drained at unload, restart clean\n";
    }
    {   // An incomplete registration logs the header only, then ignores every call.
        Sim s(9);
        CHECK(!s.c.enabled() && s.log.find("observers=9/10") != std::string::npos);
        s.catchScreen(); s.releaseFrame();
        CHECK(count(s.log, "\n") == 1);
        std::cout << "ok  9/10 watchers: header only, nothing collected\n";
    }
    {   // Stop (unload or reload): later calls are ignored; a restart writes a new segment header.
        Sim s;
        s.catchScreen();
        const std::string tail = s.c.stop(s.now);
        s.screen(false); s.flag(releaseFlag, true);
        CHECK(s.c.drain(s.now, s.journal, 0, Flow::Free).empty());
        s.log += tail;
        s.log += s.c.start(10, SESSION);
        CHECK(count(s.log, "E01B1 ") == 2);
        std::cout << "ok  stop ignores late calls, restart begins a new segment\n";
    }
    {   // Landing journal: only this process session; a torn row is ignored.
        Journal j;
        CHECK(!parseJournal("99999999999999999999\n1 C70D 1 1\n", 20816, j));
        CHECK(parseJournal("20816\n1 C70D3751ADB2F360 1.8125 1\n2 7EFE132328B8A025 0.75 1\n", 20816, j) && j.seq == 2 &&
              j.model == 0x7EFE132328B8A025ull);
        CHECK(!parseJournal("20815\n1 C70D3751ADB2F360 1.8125 1\n", 20816, j) && j.seq == 0);
        CHECK(parseJournal("20816\n1 C70D3751ADB2F360 1.8 1\n2 7EF", 20816, j) && j.seq == 1);
        CHECK(!parseJournal("x\n1 C70D 1 1\n", 20816, j) && !parseJournal("", 20816, j));
        std::cout << "ok  landing journal bound to the process session\n";
    }
    {   // The 8 MB cap ends with a drop, never a silent stop.
        Collector c;
        c.start(10, SESSION);
        uint64_t a[12]{1};
        c.watch(screenId, a, 1, nullptr, 1);
        std::string all;
        for (int k = 0; k < 40000 && all.find("dropped") == std::string::npos; ++k) {
            for (int i = 0; i < 300; ++i) {
                uint64_t p[12]{uint64_t(throwBackAction), 0, 0, 1, 2};
                c.watch(createId, p, 11, nullptr, 2);
            }
            all += c.drain(3, Journal{}, 0, Flow::Free);
        }
        CHECK(all.size() <= Collector::kLogCap && all.rfind("0 dropped 1\n") == all.size() - 12);
        std::cout << "ok  log cap ends with an explicit drop\n";
    }

    // Fixtures for replay (test_observer.py) and the E01c connection (test_connect.lua).
    { Sim s; s.catchScreen(); s.wait(1200); s.releaseFrame(); s.land(); s.wait(4700); s.screen(true); s.throwBack(); s.tick(); s.releaseFrame(); s.save("release"); }
    { Sim s; s.catchScreen(); s.wait(800); s.missionKeep(); s.save("mission-keep"); }
    {   // Negative controls: the Keep flag without the game's prompt, and a task clear with a close.
        Sim s; s.catchScreen(); s.wait(800); s.flag(missionKeepFlag, true); s.screen(false); s.tick(); s.wait(3000); s.save("flag-without-prompt");
    }
    { Sim s; s.catchScreen(); s.wait(800); s.screen(false); s.call(clearId, {P0, P1, 0, 0}); s.tick(); s.wait(4000); s.save("task-clear"); }
    {   // Stale identity: the journal of an earlier process gives no landing, so nothing binds.
        Sim s; s.wait(100); s.wait(4700); s.screen(true); s.throwBack(); s.tick(); s.missionKeep(); s.save("stale-landing");
    }
    {   // Stale ped: Keep prompt and flag for another ped than the Throw Back's.
        Sim s; s.catchScreen(); s.keepPrompt(O0, O1); s.call(callbackId, {0x52, 0x9}); s.tick();
        s.flag(missionKeepFlag, true, O0, O1); s.screen(false); s.tick(); s.wait(3000); s.save("other-ped-keep");
    }
    {   // Reordered: the callback after the flag, and the close before the flag.
        Sim s; s.catchScreen(); s.keepPrompt(); s.tick(); s.flag(missionKeepFlag, true); s.call(callbackId, {0x52, 0x9});
        s.screen(false); s.tick(); s.wait(3000); s.save("callback-after-flag");
    }
    {
        Sim s; s.catchScreen(); s.keepPrompt(); s.call(callbackId, {0x52, 0x9}); s.tick(); s.screen(false);
        s.flag(missionKeepFlag, true); s.tick(); s.wait(3000); s.save("close-before-flag");
    }
    {   // Simultaneous prompts: two Throw Backs for different peds, or Keep prompts for two peds.
        Sim s; s.land(); s.wait(4700); s.screen(true); s.throwBack(); s.throwBack(O0, O1); s.tick(); s.missionKeep(); s.save("two-throw-backs");
    }
    {
        Sim s; s.catchScreen(); s.keepPrompt(O0, O1, 0x53); s.tick(); s.missionKeep(); s.flag(missionKeepFlag, true, O0, O1); s.tick();
        s.save("two-keep-prompts");
    }
    {   // Lost records: a burst fills the ring between two drains, before the flag.
        Sim s; s.catchScreen(); s.keepPrompt(); s.call(callbackId, {0x52, 0x9});
        for (int i = 0; i < 5000; ++i) s.call(uiSendId, {0});
        s.flag(missionKeepFlag, true); s.screen(false); s.tick(); s.tick(); s.wait(3000); s.save("lost-records");
    }
    {   // Repeated closure: the release frame closes three times (vanilla). A late close cannot rescue a keep.
        Sim s; s.catchScreen(); s.wait(500); s.releaseFrame(); s.screen(false); s.tick(); s.save("repeated-close");
    }
    {
        Sim s; s.catchScreen(); s.keepPrompt(); s.call(callbackId, {0x52, 0x9}); s.screen(false); s.tick();
        s.wait(500); s.flag(missionKeepFlag, true); s.screen(false); s.tick(); s.wait(3000); s.save("second-close");
    }
    {   // Reload mid-screen: the plugin stops and starts again; the open screen never completes.
        Sim s; s.catchScreen(); s.keepPrompt(); s.call(callbackId, {0x52, 0x9}); s.tick();
        s.log += s.c.stop(s.now);
        s.log += s.c.start(10, SESSION);
        s.flag(missionKeepFlag, true); s.screen(false); s.tick(); s.wait(3000); s.save("reload-mid-screen");
    }

    if (argc > 2) {
        std::ifstream f(argv[2]);
        std::stringstream text;
        text << f.rdbuf();
        std::string expect, out = rerun(text.str(), expect);
        std::string body;
        std::istringstream in(out);
        std::string l;
        while (std::getline(in, l)) if (l.rfind("E01B1", 0) != 0 && l.find(" flow ") == std::string::npos) body += l + "\n";
        CHECK(!expect.empty() && body == expect);
        std::ofstream(dir + "/live-rerun.log") << out;
        std::cout << "ok  live E01b capture re-run through the watcher path: " << count(expect, "\n")
                  << " lines identical\n";
    }
    if (failures) std::cerr << failures << " failures\n";
    return failures ? 1 : 0;
}
