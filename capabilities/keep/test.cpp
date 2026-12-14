// Native controller tests with a scripted transport. Build: c++ -std=c++17 test.cpp
#include "keep.h"
#include <cassert>
#include <cstdio>
#include <string>
#include <vector>

using namespace keepack;

namespace {
const std::string S = "4242";
const Ref ped{0x11, 0x22}, other{0x33, 0x44};

struct Sent { std::string kind, arg, player; uint64_t seq, screen, nonce; };
Sent parse(const std::string& line) {
    auto f = split(line);
    assert(f.size() == 9 && f[0] == "KEEP1" && checksum(line.substr(0, line.size() - 9)) == f[8]);
    return {f[1], f[7], f[5], std::stoull(f[3]), std::stoull(f[4]), std::stoull(f[6])};
}

// Drives one controller: writes succeed unless `fail` is set, sent lines are recorded.
struct Rig {
    Controller c;
    uint64_t now = 1000;
    bool fail = false;
    std::vector<std::string> wire;
    std::vector<Out> fx;
    std::string gen = "g1";
    explicit Rig(Timing t = {}) : c(S, t) {}
    void step(uint64_t ms = 50) {
        now += ms;
        c.tick(now);
        std::string line;
        if (c.outgoing(now, line)) {
            if (!fail) wire.push_back(line);
            c.written(now, !fail);
        }
        for (auto& o : c.take()) fx.push_back(o);
    }
    Sent last() { assert(!wire.empty()); return parse(wire.back()); }
    std::string ack(const std::string& status, const std::string& reason = "-") {
        auto m = last();
        return encodeAck(false, S, m.seq, m.screen, m.player, m.nonce, gen, status, reason);
    }
    void reply(const std::string& status, const std::string& reason = "-") { c.deliver(now, ack(status, reason)); step(); }
    int count(Effect e) {
        int n = 0;
        for (auto& o : fx) n += o.effect == e;
        return n;
    }
    void open(uint64_t landing = 7) { c.screenOpened(now, ped, ped, landing); step(); }
    void press() { c.pad(now, false, false); c.pad(now, true, false); step(); c.pad(now, false, false); }
};

void happyPath() {
    Rig r;
    r.c.pad(r.now, true, false);  // A held from the catch
    r.open();
    assert(r.c.state() == State::Opening && r.last().kind == "OPEN" && r.last().seq == 7 && r.last().player == "11.22");
    r.reply("ready");
    assert(r.c.state() == State::Ready && r.count(Effect::ShowActive) == 1);
    r.c.pad(r.now, true, false);  // still the held A: no edge
    r.step();
    assert(r.c.state() == State::Ready);
    r.c.pad(r.now, false, false);
    r.press();
    assert(r.c.state() == State::Confirming && r.last().kind == "CONFIRM");
    assert(!r.c.releaseRequest(r.now, other));  // another ped's release is never touched
    assert(r.count(Effect::InjectB) == 0);
    r.reply("confirmed");
    assert(r.c.state() == State::Closing && r.count(Effect::InjectB) == 1 && r.count(Effect::Hide) == 1);
    assert(!r.c.releaseRequest(r.now, other));
    r.c.screenClosed(r.now);
    assert(r.c.releaseRequest(r.now, ped));
    r.step();
    assert(r.c.state() == State::Holding && r.count(Effect::EndHold) == 1);
    // The task clear is not stow evidence: nothing is sent until the adapter reports it.
    for (int i = 0; i < 10; ++i) r.step(100);
    assert(r.c.state() == State::Holding && r.last().kind == "CONFIRM");
    r.c.stowEvidence(r.now, ped, 8);  // wrong landing
    r.c.stowEvidence(r.now, other, 7);  // wrong ped
    assert(r.c.state() == State::Holding);
    r.c.stowEvidence(r.now, ped, 7);
    r.step();
    assert(r.last().kind == "STOWED");
    const auto committed = r.ack("committed");
    r.c.deliver(r.now, committed);
    r.c.deliver(r.now, committed);  // duplicate ack
    assert(r.c.state() == State::Committed && !r.c.busy());
    std::puts("keep native: happy path OK");
}

// Failure case 1 from the prototype (4cc01dd keep.inc, tick on A): the cooler request is
// written without checking the result, "sent" is logged regardless, and the release is held
// and B injected without any answer from Lua. This model keeps that decision order.
struct Prototype {
    bool holdRelease = false, injectedB = false;
    std::string log;
    void pressA(bool writeOk) {
        (void)writeOk;  // the write result was never consulted
        log = "Club keep: sent to the cooler";
        holdRelease = true;
        injectedB = true;
    }
};

void failedWrite() {
    Prototype p;
    p.pressA(false);
    assert(p.holdRelease && p.injectedB && p.log.find("sent") != std::string::npos);  // reproduced: fish lost

    Rig r;
    r.fail = true;  // every write fails
    r.open();
    for (int i = 0; i < 40; ++i) r.step();
    assert(r.c.state() == State::Vanilla && r.c.reason() == "no-ack" && r.c.failures() > 0);
    assert(r.count(Effect::ShowActive) == 0 && r.count(Effect::InjectB) == 0);
    assert(!r.c.releaseRequest(r.now, ped));

    Rig q;
    q.open();
    q.reply("ready");
    q.fail = true;  // CONFIRM cannot be written
    q.press();
    for (int i = 0; i < 40; ++i) q.step();
    assert(q.c.state() == State::Cancelled && q.c.reason() == "no-ack" && q.count(Effect::InjectB) == 0);
    assert(!q.c.releaseRequest(q.now, ped));
    std::puts("keep native: failed write reproduced and contained OK");
}

void delayedAck() {
    Rig r;
    r.open();
    r.reply("ready");
    r.press();
    const auto late = r.ack("confirmed");
    for (int i = 0; i < 40; ++i) r.step();
    assert(r.c.state() == State::Cancelled && r.last().kind == "CANCEL" && r.last().arg == "timeout");
    r.c.deliver(r.now, late);  // stale nonce
    r.step();
    assert(r.count(Effect::InjectB) == 0 && !r.c.releaseRequest(r.now, ped));
    std::puts("keep native: delayed acknowledgement OK");
}

void rejectedAcks() {
    Rig r;
    r.open();
    auto good = r.ack("ready");
    auto m = r.last();
    std::vector<std::string> bad = {
        good.substr(0, good.size() - 3),                                                   // partial
        good.substr(0, good.size() - 1) + (good.back() == '0' ? "1" : "0"),                // checksum
        encodeAck(false, "4243", m.seq, m.screen, m.player, m.nonce, "g1", "ready", "-"),  // other session
        encodeAck(false, S, m.seq + 1, m.screen, m.player, m.nonce, "g1", "ready", "-"),   // other landing
        encodeAck(false, S, m.seq, m.screen + 1, m.player, m.nonce, "g1", "ready", "-"),   // other screen
        encodeAck(false, S, m.seq, m.screen, "33.44", m.nonce, "g1", "ready", "-"),        // other player
        encodeAck(false, S, m.seq, m.screen, m.player, m.nonce + 1, "g1", "ready", "-"),   // other nonce
        good + " extra", "", "KEEP1 ACK", std::string(300, 'x'),
    };
    for (auto& b : bad) r.c.deliver(r.now, b);
    r.step();
    assert(r.c.state() == State::Opening && r.count(Effect::ShowActive) == 0);
    r.c.deliver(r.now, good + "\r\n");
    assert(r.c.state() == State::Ready);
    std::puts("keep native: stale, partial and foreign acknowledgements ignored OK");
}

void wrongPlayerAndLanding() {
    Rig r;
    r.c.screenOpened(r.now, other, ped, 7);
    r.step();
    assert(r.c.state() == State::Vanilla && r.c.reason() == "wrong-player" && r.wire.empty());
    assert(!r.c.releaseRequest(r.now, other));
    r.c.screenOpened(r.now, ped, ped, 0);
    r.step();
    assert(r.c.state() == State::Vanilla && r.c.reason() == "no-landing" && r.wire.empty());
    // Two identical fish are two landings; a second screen never reuses the first binding.
    assert(landingFor(5000, 7, 1000, 6) == 7);
    assert(landingFor(5000, 7, 1000, 7) == 0);
    assert(landingFor(5000, 8, 4000, 7) == 8);
    assert(landingFor(30000, 8, 4000, 7) == 0);
    assert(landingFor(500, 8, 4000, 7) == 0);
    assert(landingFor(5000, 0, 0, 0) == 0);
    Controller later(S, {}, 900000);
    later.screenOpened(1, ped, ped, 7);
    std::string line;
    assert(later.outgoing(1, line) && parse(line).nonce == 900001);
    std::puts("keep native: wrong player and landing binding OK");
}

void releaseCases() {
    {  // B alone
        Rig r;
        r.open();
        r.reply("ready");
        assert(!r.c.releaseRequest(r.now, ped));
        r.step();
        assert(r.c.state() == State::Released && r.last().kind == "CANCEL" && r.last().arg == "release");
        assert(r.count(Effect::Hide) == 1 && r.count(Effect::InjectB) == 0);
    }
    {  // A then B before the answer: B wins
        Rig r;
        r.open();
        r.reply("ready");
        r.press();
        const auto late = r.ack("confirmed");
        r.c.pad(r.now, false, true);
        r.step();
        assert(r.c.state() == State::Released && r.last().arg == "release");
        r.c.deliver(r.now, late);
        assert(!r.c.releaseRequest(r.now, ped) && r.count(Effect::InjectB) == 0);
    }
    {  // A and B together
        Rig r;
        r.open();
        r.reply("ready");
        r.c.pad(r.now, false, false);
        r.c.pad(r.now, true, true);
        r.step();
        assert(r.c.state() == State::Ready && r.last().kind == "OPEN");
    }
    {  // Locked: A ignored, B vanilla
        Rig r;
        r.open();
        r.reply("locked", "full");
        assert(r.c.state() == State::Locked && r.fx.back().effect == Effect::ShowLocked && r.fx.back().text == "full");
        r.press();
        r.step();
        assert(r.last().kind == "OPEN" && r.c.state() == State::Locked);
        assert(!r.c.releaseRequest(r.now, ped));
    }
    {  // Licence expired between OPEN and CONFIRM
        Rig r;
        r.open();
        r.reply("ready");
        r.press();
        r.reply("locked", "licence-1");
        assert(r.c.state() == State::Locked && r.count(Effect::InjectB) == 0 && !r.c.releaseRequest(r.now, ped));
    }
    {  // Vanilla answer: owner or mission unknown
        Rig r;
        r.open();
        r.reply("vanilla", "mission-unknown");
        assert(r.c.state() == State::Vanilla && r.c.reason() == "mission-unknown" && r.count(Effect::ShowActive) == 0);
        r.press();
        r.step();
        assert(r.last().kind == "OPEN" && !r.c.releaseRequest(r.now, ped));
    }
    std::puts("keep native: B, A+B, locked and vanilla answers OK");
}

void screenExit() {
    {
        Rig r;
        r.open();
        r.reply("ready");
        r.press();
        r.c.screenClosed(r.now);
        r.step();
        assert(r.c.state() == State::Exiting && r.last().kind == "CONFIRM");
        r.step(500);
        assert(r.c.state() == State::Cancelled && r.last().arg == "exit");
        r.c.deliver(r.now, r.ack("cancelled"));
        assert(!r.c.busy());
    }
    {  // Confirmed after the screen closed: cancel, touch nothing
        Rig r;
        r.open();
        r.reply("ready");
        r.press();
        auto confirmed = r.ack("confirmed");
        r.c.screenClosed(r.now);
        r.c.deliver(r.now, confirmed);
        r.step(600);
        assert(r.count(Effect::InjectB) == 0 && r.c.state() == State::Cancelled && r.last().arg == "exit");
    }
    {  // Injected B had no effect while the screen stayed open
        Rig r;
        r.open();
        r.reply("ready");
        r.press();
        r.reply("confirmed");
        for (int i = 0; i < 30; ++i) r.step();
        assert(r.c.state() == State::Cancelled && r.c.reason() == "no-effect" && r.count(Effect::StopInject) == 1);
        assert(r.last().kind == "CANCEL");
        assert(!r.c.releaseRequest(r.now, ped));
    }
    {  // Screen closed, release never seen: uncertain
        Rig r;
        r.open();
        r.reply("ready");
        r.press();
        r.reply("confirmed");
        r.c.screenClosed(r.now);
        for (int i = 0; i < 30; ++i) r.step();
        assert(r.c.state() == State::Quarantined && r.last().kind == "UNSURE" && r.last().arg == "no-release");
    }
    {  // Release after the window passes through
        Rig r;
        r.open();
        r.reply("ready");
        r.press();
        r.reply("confirmed");
        r.now += 5000;
        assert(!r.c.releaseRequest(r.now, ped));
        r.step();
        assert(r.c.state() == State::Released && r.last().arg == "release");
    }
    {  // Hold ended, no stow evidence: quarantine, never commit on a timer
        Rig r;
        r.open();
        r.reply("ready");
        r.press();
        r.reply("confirmed");
        assert(r.c.releaseRequest(r.now, ped));
        for (int i = 0; i < 300; ++i) r.step();
        assert(r.c.state() == State::Quarantined && r.last().kind == "UNSURE" && r.last().arg == "no-stow");
        r.reply("quarantined", "no-stow");
        assert(!r.c.busy());
    }
    std::puts("keep native: screen exit, interrupted hold and missing stow OK");
}

void reloadAndMission() {
    {  // Lua reload while holding
        Rig r;
        r.open();
        r.reply("ready");
        r.press();
        r.reply("confirmed");
        assert(r.c.releaseRequest(r.now, ped));
        r.c.deliver(r.now, encodeAck(true, S, 0, 0, "0.0", 0, "g2", "ready", "-"));
        r.step();
        assert(r.c.state() == State::Quarantined && r.c.reason() == "lua-reload" && r.last().kind == "UNSURE");
        r.gen = "g2";
        r.reply("quarantined", "lua-reload");
        assert(!r.c.busy());
    }
    {  // Lua reload before A: ask again
        Rig r;
        r.open();
        r.reply("ready");
        const auto before = r.wire.size();
        r.c.deliver(r.now, encodeAck(true, S, 0, 0, "0.0", 0, "g2", "ready", "-"));
        r.step();
        assert(r.c.state() == State::Opening && r.wire.size() == before + 1 && r.last().kind == "OPEN");
        r.gen = "g2";
        r.reply("denied", "no-offer");
        assert(r.c.state() == State::Vanilla && r.count(Effect::Hide) == 1);
    }
    {  // Mission evidence: the script made its own Keep prompt
        Rig r;
        r.open();
        r.reply("ready");
        r.c.missionEvidence(r.now);
        r.step();
        assert(r.c.state() == State::Vanilla && r.c.reason() == "mission" && r.count(Effect::Hide) == 1);
        assert(r.last().kind == "CANCEL" && r.last().arg == "mission");
        r.press();
        assert(!r.c.releaseRequest(r.now, ped));
    }
    {  // Busy: a new screen while an outcome is outstanding stays vanilla
        Rig r;
        r.open();
        r.reply("ready");
        r.press();
        r.reply("confirmed");
        assert(r.c.releaseRequest(r.now, ped));
        r.c.stowEvidence(r.now, ped, 7);
        r.step();
        r.c.screenOpened(r.now, ped, ped, 8);
        r.step();
        assert(r.c.state() == State::Committing && r.last().kind == "STOWED");
        // Unacknowledged final message: give up into quarantine.
        for (int i = 0; i < 700; ++i) r.step();
        assert(r.c.state() == State::Quarantined && r.c.reason() == "unacknowledged" && !r.c.busy());
    }
    std::puts("keep native: Lua reload, mission evidence and busy screens OK");
}
// Review of c2dcb1e, finding 4: deadlines hold without a tick in between
void deadlinesWithoutTick() {
    {
        Rig r;
        r.open();
        r.reply("ready");
        r.press();
        const auto confirmed = r.ack("confirmed");
        r.now += 5000;
        r.c.deliver(r.now, confirmed);  // first event after the deadline
        assert(r.c.state() == State::Cancelled && r.c.reason() == "no-ack");
        r.step();
        assert(r.count(Effect::InjectB) == 0 && r.last().kind == "CANCEL" && r.last().arg == "timeout");
        assert(!r.c.releaseRequest(r.now, ped));
    }
    {
        Rig r;
        r.open();
        const auto ready = r.ack("ready");
        r.now += 5000;
        r.c.deliver(r.now, ready);
        r.step();
        assert(r.c.state() == State::Vanilla && r.count(Effect::ShowActive) == 0);
    }
    {
        Rig r;
        r.open();
        r.reply("ready");
        r.press();
        r.reply("confirmed");
        assert(r.c.releaseRequest(r.now, ped));
        r.now += 20000;
        r.c.stowEvidence(r.now, ped, 7);  // late evidence, no tick since the hold
        assert(r.c.state() == State::Quarantined && r.c.reason() == "no-stow");
        r.step();
        assert(r.last().kind == "UNSURE");
    }
    std::puts("keep native: deadlines enforced at every event OK");
}

// Finding 5: the game closes the screen, then asks for the release in the same frame
void closeBeforeRelease() {
    {
        Rig r;
        r.open();
        r.reply("ready");
        r.c.screenClosed(r.now);
        assert(!r.c.releaseRequest(r.now, ped));
        r.step();
        assert(r.c.state() == State::Released && r.last().kind == "CANCEL" && r.last().arg == "release");
        r.step(1000);
        assert(r.last().arg == "release");
    }
    {  // The exit cancel was already delivered when the release arrives
        Rig r;
        r.open();
        r.reply("ready");
        r.c.screenClosed(r.now);
        r.step(600);
        assert(r.c.state() == State::Cancelled && r.last().arg == "exit");
        r.reply("cancelled");
        assert(!r.c.busy() && !r.c.releaseRequest(r.now, ped));
        r.step();
        assert(r.c.state() == State::Released && r.last().arg == "release");
    }
    {  // A pressed, screen closed, release: B wins, nothing touched
        Rig r;
        r.open();
        r.reply("ready");
        r.press();
        const auto confirmed = r.ack("confirmed");
        r.c.screenClosed(r.now);
        assert(!r.c.releaseRequest(r.now, ped));
        r.c.deliver(r.now, confirmed);
        r.step();
        assert(r.c.state() == State::Released && r.count(Effect::InjectB) == 0 && r.last().arg == "release");
    }
    {  // An unbound screen while busy cannot move the older state
        Rig r;
        r.open();
        r.reply("ready");
        r.c.screenClosed(r.now);
        r.c.screenOpened(r.now, ped, ped, 8);
        r.c.screenClosed(r.now);
        assert(!r.c.releaseRequest(r.now, ped));
        r.step(600);
        assert(r.c.state() == State::Cancelled && r.last().seq == 7 && r.last().arg == "exit");
    }
    std::puts("keep native: close before release resolves as release OK");
}
}  // namespace

int main() {
    happyPath();
    failedWrite();
    delayedAck();
    rejectedAcks();
    wrongPlayerAndLanding();
    releaseCases();
    screenExit();
    reloadAndMission();
    deadlinesWithoutTick();
    closeBeforeRelease();
}
