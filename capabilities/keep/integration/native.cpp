// E01c: the merged native controller (keep.h) against the adapter (host.lua over keepsale.lua,
// authority, shop, ledger and counter) through real keep-request.txt / keep-ack.txt files in a
// temporary Club folder. POSIX only. Game inputs (screen, pad, release request and stow) are
// scripted here; stow evidence is synthetic and labelled as such.
// Usage, from the repository root: native <walk|test> <empty temporary folder>
#include "../keep.h"
#include <cstdio>
#include <cstdlib>
#include <fstream>
#include <sstream>
#include <string>
#include <sys/wait.h>
#include <unistd.h>
#include <vector>

using namespace keepack;

namespace {
bool narrate = false;
std::string dir;
int failures = 0;
const Ref ped{0x11, 0x22};
const std::string BLUEGILL = "7EFE132328B8A025";

#define CHECK(c)                                                                         \
    do {                                                                                 \
        if (!(c)) {                                                                      \
            std::fprintf(stderr, "FAILED %s:%d %s\n", __FILE__, __LINE__, #c);           \
            std::exit(1);                                                                \
        }                                                                                \
    } while (0)

void say(const std::string& s) {
    if (narrate) { std::printf("%s\n", s.c_str()); std::fflush(stdout); }
}

struct Lua {
    FILE* in = nullptr;
    FILE* out = nullptr;
    pid_t pid = 0;
    Lua() {
        int down[2], up[2];
        CHECK(!pipe(down) && !pipe(up));
        pid = fork();
        CHECK(pid >= 0);
        if (!pid) {
            dup2(down[0], 0);
            dup2(up[1], 1);
            close(down[1]);
            close(up[0]);
            if (!narrate) freopen("/dev/null", "w", stderr);
            execlp("lua5.4", "lua5.4", "capabilities/keep/integration/host.lua", (char*)nullptr);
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
        char buf[1024];
        if (!std::fgets(buf, sizeof buf, out)) { std::fprintf(stderr, "host stopped at %s\n", cmd.c_str()); std::exit(1); }
        std::string r(buf);
        while (!r.empty() && r.back() == '\n') r.pop_back();
        CHECK(r.rfind("ERR", 0) != 0);
        return r;
    }
};

std::string readFile(const std::string& name) {
    std::ifstream f(dir + "/" + name, std::ios::binary);
    if (!f) return "";
    std::stringstream s;
    s << f.rdbuf();
    return s.str();
}
bool writeFile(const std::string& name, const std::string& text) {
    const std::string tmp = dir + "/" + name + ".tmp";
    {
        std::ofstream f(tmp, std::ios::binary | std::ios::trunc);
        if (!f) return false;
        f << text;
        if (!f) return false;
    }
    return std::rename(tmp.c_str(), (dir + "/" + name).c_str()) == 0;
}

// One game process: a native controller with its session, the Lua host for the Club folder.
struct Game {
    Lua& lua;
    std::string session;
    Controller c;
    uint64_t now = 1000, latestSeq = 0, latestMs = 0, bound = 0;
    bool failWrites = false, readAcks = true;
    std::vector<Out> fx;
    Game(Lua& l, std::string s, uint64_t nonceBase = 0) : lua(l), session(s), c(s, Timing{}, nonceBase) {}
    void step(uint64_t ms = 50) {
        now += ms;
        lua.ask("TIME " + std::to_string(now));
        c.tick(now);
        std::string line;
        if (c.outgoing(now, line)) {
            bool ok = !failWrites && writeFile("keep-request.txt", line + "\n");
            c.written(now, ok);
        }
        lua.ask("STEP");
        if (readAcks) {
            std::string ack = readFile("keep-ack.txt");
            while (!ack.empty() && ack.back() == '\n') ack.pop_back();
            if (!ack.empty()) c.deliver(now, ack);
        }
        for (auto& o : c.take()) {
            fx.push_back(o);
            static const char* names[] = {"show Store", "show locked Store", "hide prompt", "inject B",
                                          "stop injecting", "end hold", "log"};
            if (o.effect == Effect::ShowLocked)
                say("  native: Store locked: " + o.text);
            else if (o.effect != Effect::Log)
                say(std::string("  native: ") + names[int(o.effect)]);
        }
    }
    void steps(int n) { for (int i = 0; i < n; ++i) step(); }
    void land(uint64_t seq, int oz) {
        lua.ask("LAND " + std::to_string(seq) + " " + BLUEGILL + " " + std::to_string(oz));
        latestSeq = seq;
        latestMs = now;
        steps(90);  // the catch screen appears about 4.7 s after the landing (E01b)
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
    void pressB() {
        c.pad(now, false, true);
        step();
    }
    int count(Effect e) const {
        int n = 0;
        for (auto& o : fx) n += o.effect == e;
        return n;
    }
    // A, confirmation, injected B, the held release and (optionally) synthetic stow evidence.
    void keepOnScreen(uint64_t seq, int oz, bool stow) {
        const int injected = count(Effect::InjectB);
        press();
        steps(2);
        CHECK(c.state() == State::Closing && count(Effect::InjectB) == injected + 1);
        c.screenClosed(now);
        CHECK(c.releaseRequest(now, ped));
        steps(10);
        CHECK(c.state() == State::Holding);
        if (stow) {
            say("  SYNTHETIC stow evidence for landing " + std::to_string(seq) + " (test input, not a game signal)");
            lua.ask("STOW " + std::to_string(seq) + " " + BLUEGILL + " " + std::to_string(oz));
            c.stowEvidence(now, ped, seq);
        }
        steps(4);
    }
};

std::string field(const std::string& s, int n) {
    std::istringstream in(s);
    std::string w;
    for (int i = 0; i <= n && (in >> w); ++i) {}
    return w;
}

void freshDir() {
    CHECK(std::system(("rm -f '" + dir + "'/*.txt '" + dir + "'/*.tmp").c_str()) == 0);
}

// The one-command walkthrough. Every step also asserts, so it doubles as a test.
void walkthrough() {
    freshDir();
    Lua lua;
    say("== E01c walkthrough · temporary Club folder " + dir);
    say("Synthetic save: 12 landings, $200 Club credit, no pass. Owner, area and counter position are synthetic.");
    lua.ask("INIT " + dir + " 4242 g1 12 200");
    Game g(lua, "4242");
    lua.ask("SHOW");

    say("\n1. Landing 1 without a pass. The catch screen shows a locked Store; B throws it back as in vanilla.");
    g.land(1, 12);
    g.open();
    CHECK(g.c.state() == State::Locked && g.c.reason() == "licence-1");
    g.press();
    CHECK(g.count(Effect::InjectB) == 0);
    g.c.screenClosed(g.now);
    CHECK(!g.c.releaseRequest(g.now, ped));
    g.steps(4);
    say("  phone: " + lua.ask("PHONE"));
    lua.ask("SHOW");

    say("\n2. Buy the Shore pass at the counter.");
    say("  counter: " + lua.ask("BUY 1"));

    say("\n3. Landing 2. Store is active. A, then a confirmed reservation, then B is injected and the release is held.");
    g.land(2, 14);
    g.open();
    CHECK(g.c.state() == State::Ready);
    say("  phone while the screen is open: " + lua.ask("PHONE"));
    g.keepOnScreen(2, 14, true);
    CHECK(g.c.state() == State::Committed);
    say("  native: committed");
    std::string phone = lua.ask("PHONE");
    say("  phone:   " + phone);
    lua.ask("SHOW");
    std::string counter = lua.ask("COUNTER");
    say("  counter: " + counter);
    CHECK(field(phone, 1) == "125" && field(phone, 2) == "4242:2");
    CHECK(field(counter, 1) == field(phone, 1) && field(counter, 2) == field(phone, 2));

    say("\n4. Sell it at the counter.");
    std::string sold = lua.ask("SELL 4242:2");
    say("  counter: " + sold);
    CHECK(sold.find("Sold 1 fish") != std::string::npos && sold.find("r:4242:2") != std::string::npos);
    say("  ledger:  " + lua.ask("STATE"));

    say("\n5. Landing 3 kept, then the game restarts with both keep files still on disk.");
    g.land(3, 20);
    g.open();
    g.keepOnScreen(3, 20, true);
    CHECK(g.c.state() == State::Committed);
    std::string before = lua.ask("STATE");
    lua.ask("RESTART 5151 g2");
    Game h(lua, "5151");
    h.steps(10);
    CHECK(h.c.state() == State::Idle);
    std::string after = lua.ask("STATE");
    say("  before restart: " + before);
    say("  after restart:  " + after);
    CHECK(field(before, 1) == field(after, 1) && field(before, 2) == field(after, 2));
    std::string p2 = lua.ask("PHONE");
    say("  phone:   " + p2);
    lua.ask("SHOW");
    std::string c2 = lua.ask("COUNTER");
    say("  counter: " + c2);
    CHECK(field(p2, 1) == field(c2, 1) && field(p2, 2) == field(c2, 2) && field(p2, 2) == "4242:3");
    say("\nWalkthrough complete. Stow evidence above was synthetic: no live stow signal exists yet (bridge.py).");
}

// Each case asserts on the controller's effects and on the ledger read back from disk.
void cases() {
    auto start = [](Lua& lua, Game& g, bool pass) {
        (void)g;
        if (pass) CHECK(lua.ask("BUY 1").rfind("RESULT", 0) == 0);
    };
    {   // B release: vanilla, ledger unchanged, phone refused.
        freshDir(); Lua lua; lua.ask("INIT " + dir + " 4242 g1 12 200"); Game g(lua, "4242"); start(lua, g, true);
        std::string before = readFile("club.txt");
        g.land(1, 12); g.open();
        lua.ask("STOW 1 " + BLUEGILL + " 12");
        g.pressB();
        g.c.screenClosed(g.now);
        CHECK(!g.c.releaseRequest(g.now, ped));
        g.steps(10);
        CHECK(g.c.state() == State::Released && g.count(Effect::InjectB) == 0);
        std::string why = lua.ask("PHONEKEEP");
        CHECK(why == "NO released" && readFile("club.txt") == before);
        std::puts("ok  native B release stays vanilla and is final for the phone");
    }
    {   // A+B before the answer: release, late confirmation ignored.
        freshDir(); Lua lua; lua.ask("INIT " + dir + " 4242 g1 12 200"); Game g(lua, "4242"); start(lua, g, true);
        g.land(1, 12); g.open();
        g.c.pad(g.now, true, true);
        g.c.screenClosed(g.now);
        CHECK(!g.c.releaseRequest(g.now, ped));
        g.steps(20);
        CHECK(g.count(Effect::InjectB) == 0 && lua.ask("STATE").find("LEDGER 125 - ") == 0);
        std::puts("ok  native A+B releases without interference");
    }
    {   // Missed acknowledgements: Lua cannot write the ack for a while, then recovers.
        freshDir(); Lua lua; lua.ask("INIT " + dir + " 4242 g1 12 200"); Game g(lua, "4242"); start(lua, g, true);
        g.land(1, 12); g.open();
        lua.ask("FAILACK on");
        g.press();
        g.steps(10);  // under the 1.5 s confirmation timeout
        lua.ask("FAILACK off");
        g.steps(2);
        CHECK(g.c.state() == State::Closing);
        g.c.screenClosed(g.now);
        CHECK(g.c.releaseRequest(g.now, ped));
        lua.ask("STOW 1 " + BLUEGILL + " 12");
        g.c.stowEvidence(g.now, ped, 1);
        g.readAcks = false;
        g.steps(20);  // STOWED resent with the same nonce while acks are not read
        g.readAcks = true;
        g.steps(3);
        CHECK(g.c.state() == State::Committed && lua.ask("STATE") == "LEDGER 125 4242:1 REVIEW 0");
        std::puts("ok  native missed acknowledgements retry the same nonce and commit once");
    }
    {   // Confirmation never acknowledged: cancel before touching the game.
        freshDir(); Lua lua; lua.ask("INIT " + dir + " 4242 g1 12 200"); Game g(lua, "4242"); start(lua, g, true);
        g.land(1, 12); g.open();
        lua.ask("FAILACK on");
        g.press();
        g.steps(40);
        CHECK(g.c.state() == State::Cancelled && g.count(Effect::InjectB) == 0);
        lua.ask("FAILACK off");
        g.steps(10);
        CHECK(lua.ask("STATE") == "LEDGER 125 - REVIEW 0");
        std::puts("ok  native unanswered confirmation cancels without interference");
    }
    {   // Failed request writes: vanilla throughout.
        freshDir(); Lua lua; lua.ask("INIT " + dir + " 4242 g1 12 200"); Game g(lua, "4242"); start(lua, g, true);
        g.failWrites = true;
        g.land(1, 12); g.open(); g.steps(40);
        CHECK(g.c.state() == State::Vanilla && g.count(Effect::ShowActive) == 0);
        std::puts("ok  native failed request writes stay vanilla");
    }
    {   // No stow evidence after the hold: native quarantines, the ledger is unchanged.
        freshDir(); Lua lua; lua.ask("INIT " + dir + " 4242 g1 12 200"); Game g(lua, "4242"); start(lua, g, true);
        std::string before = readFile("club.txt");
        g.land(1, 12); g.open();
        g.keepOnScreen(1, 12, false);
        g.steps(220);
        CHECK(g.c.state() == State::Quarantined && readFile("club.txt") == before);
        CHECK(lua.ask("STATE") == "LEDGER 125 - REVIEW 1");
        std::puts("ok  native hold without stow evidence quarantines, cooler unchanged");
    }
    {   // Stale stow: the native side has evidence, the Lua side has none for that fish.
        freshDir(); Lua lua; lua.ask("INIT " + dir + " 4242 g1 12 200"); Game g(lua, "4242"); start(lua, g, true);
        g.land(1, 12); g.open();
        g.press(); g.steps(2);
        g.c.screenClosed(g.now);
        CHECK(g.c.releaseRequest(g.now, ped));
        lua.ask("STOW 1 " + BLUEGILL + " 13");  // a different weight: not this fish
        g.c.stowEvidence(g.now, ped, 1);
        g.steps(6);
        CHECK(g.c.state() == State::Quarantined && lua.ask("STATE") == "LEDGER 125 - REVIEW 1");
        std::puts("ok  native stow without matching ledger evidence quarantines");
    }
    {   // Lua reload during the hold: native quarantines.
        freshDir(); Lua lua; lua.ask("INIT " + dir + " 4242 g1 12 200"); Game g(lua, "4242"); start(lua, g, true);
        g.land(1, 12); g.open();
        g.press(); g.steps(2);
        g.c.screenClosed(g.now);
        CHECK(g.c.releaseRequest(g.now, ped));
        lua.ask("RELOAD g2");
        g.steps(6);
        CHECK(g.c.state() == State::Quarantined && lua.ask("STATE").find("LEDGER 125 - ") == 0);
        std::puts("ok  native Lua reload during the hold quarantines");
    }
    {   // Competing phone action while the native screen is confirming.
        freshDir(); Lua lua; lua.ask("INIT " + dir + " 4242 g1 12 200"); Game g(lua, "4242"); start(lua, g, true);
        g.land(1, 12);
        lua.ask("STOW 1 " + BLUEGILL + " 12");
        g.open();
        g.press(); g.steps(1);
        CHECK(lua.ask("PHONEKEEP") == "NO busy");
        g.steps(1);
        g.c.screenClosed(g.now);
        CHECK(g.c.releaseRequest(g.now, ped));
        g.c.stowEvidence(g.now, ped, 1);
        g.steps(4);
        CHECK(g.c.state() == State::Committed && lua.ask("PHONEKEEP") == "NO kept");
        CHECK(lua.ask("STATE") == "LEDGER 125 4242:1 REVIEW 0");
        // Phone first on the next landing: the native prompt then refuses.
        g.land(2, 14);
        lua.ask("STOW 2 " + BLUEGILL + " 14");
        CHECK(lua.ask("PHONEKEEP") == "OK");
        g.open();
        CHECK(g.c.state() == State::Vanilla && g.count(Effect::InjectB) == 1);
        CHECK(lua.ask("STATE") == "LEDGER 125 4242:1,4242:2 REVIEW 0");
        std::puts("ok  native and phone decide one reservation: one keep per landing");
    }
    {   // Mission and unknown area: vanilla, locked with a reason.
        freshDir(); Lua lua; lua.ask("INIT " + dir + " 4242 g1 12 200"); Game g(lua, "4242"); start(lua, g, true);
        lua.ask("MISSION mission");
        g.land(1, 12); g.open();
        CHECK(g.c.state() == State::Vanilla && g.count(Effect::ShowActive) == 0 && g.count(Effect::ShowLocked) == 0);
        lua.ask("MISSION free");
        lua.ask("AREA -");
        g.land(2, 12); g.open();
        CHECK(g.c.state() == State::Locked && g.c.reason() == "area-unknown");
        g.c.screenClosed(g.now); g.steps(20);
        lua.ask("AREA yes");
        lua.ask("MINUTE 20000");
        g.land(3, 12); g.open();
        CHECK(g.c.state() == State::Locked && g.c.reason() == "pass-expired");
        std::puts("ok  native mission vanilla, unknown area and expired pass locked with reasons");
    }
    {   // Owner change between confirmation and stow: quarantined, ledger untouched.
        freshDir(); Lua lua; lua.ask("INIT " + dir + " 4242 g1 12 200"); Game g(lua, "4242"); start(lua, g, true);
        std::string before = readFile("club.txt");
        g.land(1, 12); g.open();
        g.press(); g.steps(2);
        g.c.screenClosed(g.now);
        CHECK(g.c.releaseRequest(g.now, ped));
        lua.ask("OWNER other");
        lua.ask("STOW 1 " + BLUEGILL + " 12");
        g.c.stowEvidence(g.now, ped, 1);
        g.steps(6);
        CHECK(g.c.state() == State::Quarantined && readFile("club.txt") == before);
        std::puts("ok  native owner change before the stow quarantines");
    }
    {   // Restart with stale files from the old session; the new session keeps normally.
        freshDir(); Lua lua; lua.ask("INIT " + dir + " 4242 g1 12 200"); Game g(lua, "4242"); start(lua, g, true);
        g.land(1, 12); g.open(); g.press(); g.steps(2);
        CHECK(g.c.state() == State::Closing);
        lua.ask("RESTART 6161 g2");  // the game process died with a confirmed request on disk
        Game h(lua, "6161");
        h.steps(10);
        CHECK(lua.ask("STATE") == "LEDGER 125 - REVIEW 0");
        h.land(1, 12); h.open();
        h.keepOnScreen(1, 12, true);
        CHECK(h.c.state() == State::Committed && lua.ask("STATE") == "LEDGER 125 6161:1 REVIEW 0");
        std::puts("ok  native restart ignores old files, new session keeps once");
    }
}
}  // namespace

int main(int argc, char** argv) {
    if (argc != 3) { std::fprintf(stderr, "usage: native <walk|test> <temporary folder>\n"); return 2; }
    dir = argv[2];
    if (std::string(argv[1]) == "walk") {
        narrate = true;
        walkthrough();
    } else {
        walkthrough();
        std::puts("ok  native walkthrough (silent)");
        cases();
    }
    return failures;
}
