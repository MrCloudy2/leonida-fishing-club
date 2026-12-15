// E01b trial observer: offline tests. Synthetic native calls go through the same filter, ring and
// correlator as the adapter and produce the fixture logs that test_replay.py classifies.
#include "observer.h"

#include <cstdlib>
#include <fstream>
#include <iostream>
#include <string>

using namespace keeptrial;

static int failures = 0;
#define CHECK(c) do { if (!(c)) { std::cerr << __FILE__ << ":" << __LINE__ << " failed: " #c "\n"; ++failures; } } while (0)

constexpr uint64_t P0 = 0x1234567890ABull, P1 = 0x00DEADBEEF01ull;  // the player's two cells (synthetic)
constexpr uint64_t O0 = 0x99990000AAAAull, O1 = 0x77770000BBBBull;  // another ped

// One simulated session: the hot side (window flags, filter, ring) and the tick side (correlator).
struct Sim {
    Ring<64> ring;
    Correlator corr;
    bool open = false;
    uint64_t until = 0, now = 1000, seq = 0;
    std::string log;
    explicit Sim(const std::string& lock = "") { corr.lock = lock; corr.session = 7; log = "E01B1 session=7 observers=10/10 lock=" + (lock.empty() ? std::string("none") : lock) + "\n"; }
    void call(uint64_t id, std::initializer_list<uint64_t> cells, uint64_t ret = 0) {
        uint64_t args[12]{};
        int n = 0;
        for (auto c : cells) args[n++] = c;
        if (id == screenId) { if (uint32_t(args[0])) open = true; else { open = false; until = now + 10000; } }
        Event e;
        if (fromNative(id, args, n, ret, open || now < until, now, e)) ring.capture(e);
    }
    void tick(uint16_t pad = 0) {
        std::vector<Event> extra;
        Event l;
        if (seq && corr.landed(seq, 0x1111, now, l)) extra.push_back(l);
        std::array<Event, 64> batch;
        uint64_t drops = 0;
        size_t n = ring.take(batch, drops);
        for (auto& e : extra) log += corr.line(e) + "\n";
        for (size_t i = 0; i < n; ++i) log += corr.line(batch[i]) + "\n";
        extra.clear();
        corr.pad(pad, now, extra);
        corr.overlayFrame(now, extra);
        for (auto& e : extra) log += corr.line(e) + "\n";
        if (drops) log += std::to_string(now) + " dropped " + std::to_string(drops) + "\n";
    }
    void wait(uint64_t ms, uint16_t pad = 0) { for (uint64_t t = 0; t < ms; t += 33) { now += 33; tick(pad); } }
    void land() { ++seq; wait(100); }
    void screen(bool on) { call(screenId, {on ? 1u : 0u}); }
    void throwBack(uint64_t a = P0, uint64_t b = P1) { call(createId, {throwBackAction, 0, 0, a, b, 0, 0, 1, 0, 0, 0}, 0x51); }
    void flag(uint32_t f, bool on, uint64_t a = P0, uint64_t b = P1) { call(pedFlagId, {a, b, f, on ? 1u : 0u}); }
    void save(const std::string& name) {
        const char* dir = std::getenv("KEEP_TRIAL_FIXTURES");
        std::ofstream(std::string(dir ? dir : ".build/keep-trial/fixtures") + "/" + name + ".log") << log;
    }
    // The vanilla catch: landing, screen ~4.8 s later, Throw Back for the player.
    void catchScreen() { land(); wait(4800); screen(true); throwBack(); tick(); }
    // The release frame as recorded in research/natives.md: UI message, screen off, post, flag 32.
    // Shaped like the two live VODKA 0.7.5 releases (E01b): Throw Back deleted, three UI sends, screen off,
    // post, screen off again, then flag 32, all on one frame.
    void releaseFrame() {
        call(deleteId, {0x51}); for (int i = 0; i < 3; ++i) call(uiSendId, {1, 2, 0});
        screen(false); call(uiPostId, {1, 2}); screen(false); flag(releaseFlag, true); tick();
    }
    // About 4 s later: 16 and 32 cleared, a post and a third screen off, 8 cleared, rod prompts return,
    // and flag 8 keeps toggling with later casts.
    void controlReturn() {
        wait(4000); flag(16, false); flag(32, false); call(uiPostId, {1, 2}); screen(false); flag(8, false);
        throwBackLike(0x3FD59E76); tick(); wait(20000); flag(8, true); wait(4000); flag(8, false); tick();
    }
    void throwBackLike(uint32_t action) { call(createId, {action, 0, 0, P0, P1, 0, 0, 1, 0, 0, 0}, 0x60); }
};

int main() {
    // Filters: outside a catch window only screen, Throw Back/Keep prompts, fishing flags and task clears pass.
    {
        Event e;
        uint64_t f64[] = {P0, P1, 64, 1};
        CHECK(!fromNative(pedFlagId, f64, 4, 0, false, 1, e));
        CHECK(fromNative(pedFlagId, f64, 4, 0, true, 1, e));
        uint64_t f32[] = {P0, P1, 32, 1};
        CHECK(fromNative(pedFlagId, f32, 4, 0, false, 1, e) && e.kind == PedFlag && e.a == 32 && e.b == 1);
        uint64_t ui[] = {1, 2, 0};
        CHECK(!fromNative(uiSendId, ui, 3, 0, false, 1, e));
        CHECK(fromNative(uiSendId, ui, 3, 0, true, 1, e));
        uint64_t other[] = {0x8C03BE3C, 0, 0, P0, P1};
        CHECK(!fromNative(createId, other, 5, 0, false, 1, e));
        uint64_t keep[] = {keepAction, 0, 0, P0, P1};
        CHECK(fromNative(createId, keep, 5, 0x77, false, 1, e) && e.a == keepAction && e.b == 0x77);
        CHECK(!fromNative(createId, keep, 4, 0, true, 1, e));       // short call
        CHECK(!fromNative(screenId, nullptr, 1, 0, true, 1, e));    // no arguments
        CHECK(!fromNative(0x1234, f32, 4, 0, true, 1, e));          // not watched
        CHECK(wants(screenId) && wants(pedFlagId) && !wants(0x6DEF2C9A2589560Cull));
        CHECK(parseLock("lock=no-pass\n") == "no-pass" && parseLock("lock=full") == "full");
        CHECK(parseLock("lock=none").empty() && parseLock("").empty() && parseLock(nullptr).empty() && parseLock("full").empty());
    }
    // Ring: bounded, never overwrites unread events, reports drops.
    {
        Ring<4> r;
        Event e; e.kind = ScreenOn;
        for (int i = 0; i < 6; ++i) r.capture(e);
        std::array<Event, 4> out;
        uint64_t drops = 0;
        CHECK(r.take(out, drops) == 4 && drops == 2);
        CHECK(r.take(out, drops) == 0 && drops == 0);
    }
    // Landing order: an older or repeated sequence is not a new landing.
    {
        Correlator c;
        Event e;
        CHECK(c.landed(3, 1, 10, e) && e.a == 3);
        CHECK(!c.landed(3, 1, 20, e) && !c.landed(2, 1, 30, e));
        CHECK(c.landed(4, 1, 40, e));
    }
    // Ordinary B release with the informational no-pass lock, then a recast and a second release.
    {
        Sim s("no-pass");
        s.catchScreen();
        CHECK(s.corr.overlay);
        s.wait(1500);
        s.wait(66, 0x2000);  // B down
        s.releaseFrame();
        s.wait(100, 0);       // B up, overlay drops on the next frame
        CHECK(!s.corr.overlay);
        s.controlReturn();
        s.catchScreen();
        s.wait(900, 0x2000);
        s.releaseFrame();
        s.controlReturn();
        CHECK(s.log.find("deadbeef") == std::string::npos && s.log.find("DEADBEEF") == std::string::npos);
        CHECK(s.log.find("overlay-on") != std::string::npos && s.log.find("overlay-off") != std::string::npos);
        s.save("release");
    }
    // No lock configured: no overlay at all.
    {
        Sim s;
        s.catchScreen(); s.wait(500, 0x2000); s.releaseFrame(); s.controlReturn();
        CHECK(s.log.find("overlay-on") == std::string::npos);
        s.save("release-nolock");
    }
    // A then B: an A press on the vanilla screen changes nothing, B releases.
    {
        Sim s("full");
        s.catchScreen(); s.wait(300, 0x1000); s.wait(100); s.wait(100, 0x2000); s.releaseFrame(); s.controlReturn();
        s.save("a-then-b");
    }
    // Negative controls: none of these may be a stow.
    {
        Sim s; s.catchScreen(); s.wait(800); s.screen(false); s.tick(); s.call(clearId, {P0, P1, 0, 0}); s.wait(4000); s.save("task-clear");
    }
    {
        Sim s; s.catchScreen(); s.wait(800); s.screen(false); s.tick(); s.call(destroyId, {0x40}); s.call(noLongerNeededId, {0x40}); s.wait(2000); s.save("despawn");
    }
    {
        Sim s; s.catchScreen(); s.wait(800); s.screen(false); s.wait(12000); s.save("screen-close");
    }
    {
        Sim s; s.catchScreen(); s.wait(60000); s.save("elapsed");
    }
    {
        // The dinner Keep flag without a game Keep prompt (e.g. another script) is not a stow.
        Sim s; s.catchScreen(); s.wait(800); s.flag(missionKeepFlag, true); s.screen(false); s.wait(4000); s.save("keep-flag-only");
    }
    {
        // A game Keep prompt and the flag, but on another ped: not a stow, and a release for that ped is flagged.
        Sim s; s.catchScreen(); s.call(createId, {keepAction, 0, 0, P0, P1, 0, 0, 1, 0, 0, 0}, 0x52); s.wait(400);
        s.flag(missionKeepFlag, true, O0, O1); s.flag(releaseFlag, true, O0, O1); s.screen(false); s.wait(4000); s.save("other-ped");
    }
    {
        // Duplicate close and a screen with no fresh landing.
        Sim s; s.wait(100); s.screen(true); s.throwBack(); s.tick(); s.wait(300); s.screen(false); s.screen(false); s.tick(); s.wait(500);
        s.save("duplicate-close");
    }
    // A second Throw Back for another ped never rebinds the screen ped.
    {
        Sim s; s.catchScreen(); s.throwBack(O0, O1); s.tick();
        CHECK(s.corr.ped0 == P0 && s.corr.ped1 == P1);
        s.flag(releaseFlag, true); s.tick();
        CHECK(s.log.find("prompt landing=1 screen=1 ped=other-ped a=7fbdc842") != std::string::npos);
        CHECK(s.log.find("flag landing=1 screen=1 ped=screen-ped a=20 b=1") != std::string::npos);
        s.save("conflicting-throw-back");
    }
    // Synthetic positive control (a mission-shaped stow). Only replay logic is exercised; no live claim.
    {
        Sim s; s.catchScreen(); s.call(createId, {keepAction, 0, 0, P0, P1, 0, 0, 1, 0, 0, 0}, 0x52);
        s.call(callbackId, {0x52, 0x9}); s.wait(1000, 0x1000); s.flag(missionKeepFlag, true); s.screen(false); s.wait(3000);
        s.save("synthetic-stow");
    }
    // Ring overflow inside one tick is reported, not hidden.
    {
        Sim s; s.catchScreen();
        for (int i = 0; i < 80; ++i) s.flag(releaseFlag, (i & 1) != 0);
        s.tick();
        CHECK(s.log.find(" dropped ") != std::string::npos);
        s.save("overflow");
    }
    if (failures) { std::cerr << failures << " failures\n"; return 1; }
    std::cout << "keep trial observer: ok\n";
    return 0;
}
