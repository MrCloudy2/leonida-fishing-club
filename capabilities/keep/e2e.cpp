// End-to-end: the native controller against the real Lua authority (serve.lua) over a
// synthetic two-file transport with write failures, a paused reader, damaged and repeated
// acknowledgements. POSIX only. Usage: e2e <path to serve.lua>
#include "keep.h"
#include <cassert>
#include <cstdio>
#include <string>
#include <sys/wait.h>
#include <unistd.h>
#include <vector>

using namespace keepack;

namespace {
const char* serve = nullptr;
const Ref ped{0x11, 0x22};
const std::string S = "4242", KEY = "7EFE132328B8A025";

struct Lua {
    FILE* in = nullptr;
    FILE* out = nullptr;
    pid_t pid = 0;
    Lua() {
        int down[2], up[2];
        assert(!pipe(down) && !pipe(up));
        pid = fork();
        assert(pid >= 0);
        if (!pid) {
            dup2(down[0], 0);
            dup2(up[1], 1);
            close(down[1]);
            close(up[0]);
            execlp("lua5.4", "lua5.4", serve, (char*)nullptr);
            _exit(127);
        }
        close(down[0]);
        close(up[1]);
        in = fdopen(down[1], "w");
        out = fdopen(up[0], "r");
    }
    ~Lua() {
        std::fputs("QUIT\n", in);
        std::fclose(in);
        std::fclose(out);
        waitpid(pid, nullptr, 0);
    }
    std::string ask(const std::string& cmd) {
        std::fprintf(in, "%s\n", cmd.c_str());
        std::fflush(in);
        char buf[512];
        if (!std::fgets(buf, sizeof buf, out)) { std::fprintf(stderr, "lua server stopped at %s\n", cmd.c_str()); std::abort(); }
        std::string r(buf);
        while (!r.empty() && r.back() == '\n') r.pop_back();
        assert(r.rfind("ERR", 0) != 0);
        return r;
    }
};

struct Sim {
    Lua lua;
    Controller c{S};
    uint64_t now = 1000, latestSeq = 0, latestMs = 0, bound = 0;
    std::string request, ack;
    bool failWrites = false, luaPaused = false, damage = false, repeat = false;
    std::vector<Out> fx;
    explicit Sim(const std::string& init) { ack = lua.ask("INIT " + S + " g1 " + init); }
    void step(uint64_t ms = 50) {
        now += ms;
        lua.ask("TIME " + std::to_string(now));
        lua.ask("TICK");
        c.tick(now);
        std::string line;
        if (c.outgoing(now, line)) {
            if (!failWrites) request = line;
            c.written(now, !failWrites);
        }
        if (!luaPaused && !request.empty()) {
            auto r = lua.ask("REQ " + request);
            if (r != "NONE") ack = r;
        }
        if (!ack.empty()) {
            if (damage) c.deliver(now, ack.substr(0, ack.size() / 2));
            c.deliver(now, ack);
            if (repeat) c.deliver(now, ack);
        }
        for (auto& o : c.take()) fx.push_back(o);
    }
    void steps(int n) { for (int i = 0; i < n; ++i) step(); }
    void land(uint64_t seq) {
        lua.ask("LAND " + std::to_string(seq) + " " + KEY + " 24");
        latestSeq = seq;
        latestMs = now;
        steps(90);  // the catch screen appears about 4.7 s after the landing
    }
    void open() {
        bound = landingFor(now, latestSeq, latestMs, bound);
        c.screenOpened(now, ped, ped, bound);
        steps(4);
    }
    void press() {
        c.pad(now, false, false);
        c.pad(now, true, false);
        step();
        c.pad(now, false, false);
    }
    bool release() { return c.releaseRequest(now, ped); }
    int count(Effect e) const {
        int n = 0;
        for (auto& o : fx) n += o.effect == e;
        return n;
    }
    std::string state() { return lua.ask("STATE"); }
};

void keepWithStow() {
    Sim s("6 1 jason free 11.22");
    s.land(1);
    s.open();
    assert(s.c.state() == State::Ready && s.count(Effect::ShowActive) == 1);
    s.press();
    s.steps(2);
    assert(s.c.state() == State::Closing && s.count(Effect::InjectB) == 1);
    s.c.screenClosed(s.now);
    assert(s.release());
    s.steps(20);
    assert(s.c.state() == State::Holding && s.state() == "COOLER 0 - REVIEW 0");
    s.c.stowEvidence(s.now, ped, 1);
    s.repeat = true;
    s.steps(4);
    assert(s.c.state() == State::Committed);
    assert(s.state() == "COOLER 1 native:4242:1:true REVIEW 0");
    std::puts("keep e2e: A, confirmation, hold and stow commit once OK");
}

void failedWritesThenPhone() {
    Sim s("6 1 jason free 11.22");
    s.failWrites = true;
    s.land(1);
    s.open();
    s.steps(40);
    assert(s.c.state() == State::Vanilla && s.count(Effect::ShowActive) == 0);
    s.press();
    assert(!s.release() && s.count(Effect::InjectB) == 0);
    auto t = s.lua.ask("PHONE 4242-100-1");
    assert(t.rfind("TICKET ", 0) == 0);
    assert(s.lua.ask("PHONEKEEP " + t.substr(7)) == "OK");
    assert(s.state() == "COOLER 1 phone:4242:1:true REVIEW 0");
    std::puts("keep e2e: failed writes stay vanilla, phone fallback keeps once OK");
}

void bAndAPlusB() {
    Sim s("6 1 jason free 11.22");
    s.land(1);
    s.open();
    s.luaPaused = true;
    s.press();
    s.c.pad(s.now, false, true);  // B before Lua answers
    assert(!s.release());
    s.luaPaused = false;
    s.steps(4);
    assert(s.c.state() == State::Released && s.count(Effect::InjectB) == 0);
    assert(s.lua.ask("PHONE 4242-1-1") == "NO released");
    assert(s.state() == "COOLER 0 - REVIEW 0");
    std::puts("keep e2e: A+B releases, phone cannot keep a released fish OK");
}

void delayedLua() {
    Sim s("6 1 jason free 11.22");
    s.land(1);
    s.open();
    s.luaPaused = true;
    s.press();
    s.steps(40);  // no answer within the confirmation window
    assert(s.c.state() == State::Cancelled && s.count(Effect::InjectB) == 0);
    s.luaPaused = false;
    s.steps(4);
    assert(!s.release());
    assert(s.lua.ask("PHONE 4242-1-1").rfind("TICKET", 0) == 0);  // slot free again
    assert(s.state() == "COOLER 0 - REVIEW 0");
    std::puts("keep e2e: delayed acknowledgement cancels before touching anything OK");
}

void reloadWhileHolding() {
    Sim s("6 1 jason free 11.22");
    s.land(1);
    s.open();
    s.press();
    s.steps(2);
    assert(s.release());
    s.ack = s.lua.ask("RELOAD g2");
    s.steps(6);
    assert(s.c.state() == State::Quarantined && s.c.reason() == "lua-reload");
    s.c.stowEvidence(s.now, ped, 1);  // too late: no commit without a grant
    s.steps(4);
    assert(s.state() == "COOLER 0 - REVIEW 1");
    std::puts("keep e2e: Lua reload during the hold quarantines OK");
}

void orderings() {
    {
        Sim s("6 1 jason free 11.22");
        s.land(1);
        auto t = s.lua.ask("PHONE 4242-1-1");
        assert(s.lua.ask("PHONEKEEP " + t.substr(7)) == "OK");
        s.open();
        assert(s.c.state() == State::Vanilla && s.c.reason() == "kept");
        s.press();
        assert(!s.release() && s.state() == "COOLER 1 phone:4242:1:true REVIEW 0");
    }
    {
        Sim s("6 1 jason free 11.22");
        s.land(1);
        auto t = s.lua.ask("PHONE 4242-1-1");
        s.open();
        s.press();
        s.steps(2);
        assert(s.c.state() == State::Closing);
        assert(s.lua.ask("PHONEKEEP " + t.substr(7)) == "NO busy");
        assert(s.release());
        s.c.stowEvidence(s.now, ped, 1);
        s.steps(4);
        assert(s.state() == "COOLER 1 native:4242:1:true REVIEW 0");
    }
    std::puts("keep e2e: phone-first and native-first orderings keep once OK");
}

void lockedAndVanilla() {
    for (int cap : {6, 9, 12}) {
        Sim s(std::to_string(cap) + " 1 jason free 11.22");
        for (int i = 1; i <= cap; ++i) {
            s.lua.ask("LAND " + std::to_string(i) + " " + KEY + " 24");
            auto t = s.lua.ask("PHONE 4242-1-" + std::to_string(i));
            assert(s.lua.ask("PHONEKEEP " + t.substr(7)) == "OK");
        }
        s.land(cap + 1);
        s.open();
        assert(s.c.state() == State::Locked && s.fx.back().effect == Effect::ShowLocked && s.fx.back().text == "full");
        s.press();
        assert(!s.release() && s.count(Effect::InjectB) == 0);
        assert(s.state().rfind("COOLER " + std::to_string(cap) + " ", 0) == 0);
    }
    for (auto ctx : {"6 1 - free 11.22", "6 1 jason - 11.22", "6 1 jason mission 11.22", "6 1 jason free 33.44"}) {
        Sim s(ctx);
        s.land(1);
        s.open();
        assert(s.c.state() == State::Vanilla && s.count(Effect::ShowActive) == 0 && s.count(Effect::ShowLocked) == 0);
        s.press();
        assert(!s.release() && s.count(Effect::InjectB) == 0);
    }
    std::puts("keep e2e: full at 6/9/12 locked, unknown owner/mission and wrong player vanilla OK");
}

void noStowAndDamage() {
    Sim s("6 1 jason free 11.22");
    s.damage = true;
    s.repeat = true;
    s.land(1);
    s.open();
    s.press();
    s.steps(2);
    assert(s.release());
    s.steps(220);  // hold ended by the adapter's task clear; no stow evidence
    assert(s.c.state() == State::Quarantined && s.c.reason() == "no-stow");
    assert(s.state() == "COOLER 0 - REVIEW 1");
    std::puts("keep e2e: missing stow evidence quarantines, damaged and repeated acks ignored OK");
}

void secondCatch() {
    Sim s("6 1 jason free 11.22");
    s.land(1);
    s.open();
    assert(!s.release());  // B: vanilla release
    s.steps(4);
    s.c.screenClosed(s.now);
    s.land(2);  // an identical fish
    s.open();
    assert(s.c.state() == State::Ready);
    s.press();
    s.steps(2);
    assert(s.release());
    s.c.stowEvidence(s.now, ped, 2);
    s.steps(4);
    assert(s.state() == "COOLER 1 native:4242:2:true REVIEW 0");
    s.c.screenOpened(s.now, ped, ped, landingFor(s.now, 2, s.latestMs, 2));
    s.steps(4);
    assert(s.c.state() == State::Vanilla && s.c.reason() == "no-landing");
    std::puts("keep e2e: release then identical second catch, no rebinding OK");
}
// Review finding 5, end to end: screen off, then the release request in the same frame.
void closeThenRelease() {
    {
        Sim s("6 1 jason free 11.22");
        s.land(1);
        s.open();
        s.c.screenClosed(s.now);
        assert(!s.release());
        s.steps(20);
        assert(s.c.state() == State::Released);
        assert(s.lua.ask("PHONE 4242-1-1") == "NO released");
        assert(s.state() == "COOLER 0 - REVIEW 0");
    }
    {  // the exit cancel is delivered and acknowledged before the release arrives
        Sim s("6 1 jason free 11.22");
        s.land(1);
        s.open();
        s.c.screenClosed(s.now);
        s.steps(20);
        assert(s.c.state() == State::Cancelled && !s.c.busy());
        assert(!s.release());
        s.steps(4);
        assert(s.c.state() == State::Released);
        assert(s.lua.ask("PHONE 4242-1-1") == "NO released");
        assert(s.state() == "COOLER 0 - REVIEW 0");
    }
    {  // a stale release for the first landing cannot touch the second
        Sim s("6 1 jason free 11.22");
        s.land(1);
        s.open();
        s.c.screenClosed(s.now);
        assert(!s.release());
        s.steps(4);
        const auto oldRelease = s.request;
        s.land(2);
        s.open();
        assert(s.c.state() == State::Ready);
        assert(s.lua.ask("REQ " + oldRelease) == "NONE");  // replayed line, old nonce
        s.press();
        s.steps(2);
        assert(s.release());
        s.c.stowEvidence(s.now, ped, 2);
        s.steps(4);
        assert(s.state() == "COOLER 1 native:4242:2:true REVIEW 0");
        assert(s.lua.ask("PHONE 4242-9-9") == "NO kept");
    }
    std::puts("keep e2e: close before release, delivered exit cancel and stale release OK");
}
}  // namespace

int main(int argc, char** argv) {
    assert(argc == 2);
    serve = argv[1];
    keepWithStow();
    failedWritesThenPhone();
    bAndAPlusB();
    delayedLua();
    reloadWhileHolding();
    orderings();
    lockedAndVanilla();
    noStowAndDamage();
    secondCatch();
    closeThenRelease();
}
