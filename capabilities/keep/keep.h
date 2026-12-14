#pragma once
// Keep acknowledgement on the native side (E01a). Pure C++17: no game, Windows or file access.
//
// The controller decides what the catch-screen adapter may do. It never touches the release
// until the Lua authority (authority.lua) returns a "confirmed" acknowledgement that matches
// the session, landing, screen, player and request nonce. It commits only on stow evidence
// reported by the adapter, cancels while nothing has been touched, and quarantines once it
// has interfered and the outcome is unknown. Transport is the caller's: outgoing() yields a
// line to write, written() reports whether the write succeeded, deliver() takes an ack line.
//
// Threading: releaseRequest() is meant for the native observer. It only reads and writes
// fields of this object (no allocation besides the effect queue, no I/O). The adapter must
// serialize all calls with one lock that it never holds across file I/O.
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <string>
#include <vector>

namespace keepack {

constexpr const char* version = "KEEP1";

inline std::string checksum(const std::string& text) {
    uint32_t h = 2166136261u;
    for (unsigned char c : text) h = (h ^ c) * 16777619u;
    char out[9];
    std::snprintf(out, sizeof out, "%08x", h);
    return out;
}

struct Ref {
    uint64_t a = 0, b = 0;
    bool valid() const { return a || b; }
    bool operator==(const Ref& o) const { return a == o.a && b == o.b; }
    bool operator!=(const Ref& o) const { return !(*this == o); }
    std::string token() const {
        char out[40];
        std::snprintf(out, sizeof out, "%llx.%llx", (unsigned long long)a, (unsigned long long)b);
        return out;
    }
};

enum class Kind { Open, Confirm, Cancel, Stowed, Unsure };
inline const char* name(Kind k) {
    switch (k) {
    case Kind::Open: return "OPEN";
    case Kind::Confirm: return "CONFIRM";
    case Kind::Cancel: return "CANCEL";
    case Kind::Stowed: return "STOWED";
    default: return "UNSURE";
    }
}

inline std::vector<std::string> split(const std::string& line) {
    std::vector<std::string> out;
    size_t at = 0;
    while (at <= line.size()) {
        size_t end = line.find(' ', at);
        if (end == std::string::npos) end = line.size();
        out.push_back(line.substr(at, end - at));
        at = end + 1;
    }
    return out;
}
inline bool digits(const std::string& s, size_t max) {
    if (s.empty() || s.size() > max) return false;
    for (char c : s) if (c < '0' || c > '9') return false;
    return true;
}
inline bool word(const std::string& s) {
    if (s.empty() || s.size() > 32) return false;
    for (char c : s) if (!((c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == '-')) return false;
    return true;
}
inline bool alnum(const std::string& s) {
    if (s.empty() || s.size() > 32) return false;
    for (char c : s)
        if (!((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9'))) return false;
    return true;
}

inline std::string encodeRequest(Kind k, const std::string& session, uint64_t seq, uint64_t screen,
                                 const std::string& player, uint64_t nonce, const std::string& arg) {
    std::string body = std::string(version) + " " + name(k) + " " + session + " " + std::to_string(seq) + " " +
                       std::to_string(screen) + " " + player + " " + std::to_string(nonce) + " " +
                       (arg.empty() ? "-" : arg);
    return body + " " + checksum(body);
}

struct Ack {
    bool hello = false;
    std::string session, player, gen, status, reason;
    uint64_t seq = 0, screen = 0, nonce = 0;
};

inline std::string encodeAck(bool hello, const std::string& session, uint64_t seq, uint64_t screen,
                             const std::string& player, uint64_t nonce, const std::string& gen,
                             const std::string& status, const std::string& reason) {
    std::string body = std::string(version) + (hello ? " HELLO " : " ACK ") + session + " " + std::to_string(seq) +
                       " " + std::to_string(screen) + " " + player + " " + std::to_string(nonce) + " " + gen + " " +
                       status + " " + (reason.empty() ? "-" : reason);
    return body + " " + checksum(body);
}

// Strict parser: exact field count, token shapes and checksum. Anything else is ignored.
inline bool parseAck(std::string line, Ack& out) {
    while (!line.empty() && (line.back() == '\n' || line.back() == '\r')) line.pop_back();
    if (line.size() > 240) return false;
    auto f = split(line);
    if (f.size() != 11 || f[0] != version || (f[1] != "ACK" && f[1] != "HELLO")) return false;
    if (checksum(line.substr(0, line.size() - f[10].size() - 1)) != f[10]) return false;
    if (!digits(f[2], 20) || !digits(f[3], 15) || !digits(f[4], 15) || !digits(f[6], 15) || !alnum(f[7]) ||
        !word(f[8]) || !(f[9] == "-" || word(f[9])) || f[5].empty() || f[5].size() > 33)
        return false;
    Ack a;
    a.hello = f[1] == "HELLO";
    a.session = f[2];
    a.seq = std::stoull(f[3]);
    a.screen = std::stoull(f[4]);
    a.player = f[5];
    a.nonce = std::stoull(f[6]);
    a.gen = f[7];
    a.status = f[8];
    a.reason = f[9];
    out = a;
    return true;
}

// The landing a catch screen belongs to: the newest landing, recent enough and not yet
// bound to an earlier screen. 0 means unknown, and the screen stays vanilla.
inline uint64_t landingFor(uint64_t now, uint64_t latestSeq, uint64_t latestMs, uint64_t lastBound,
                           uint64_t windowMs = 15000) {
    if (!latestSeq || latestSeq == lastBound || now < latestMs || now - latestMs > windowMs) return 0;
    return latestSeq;
}

enum class State { Idle, Opening, Ready, Locked, Vanilla, Confirming, Exiting, Closing, Holding, Committing,
                   Committed, Released, Cancelled, Quarantined };
inline const char* name(State s) {
    static const char* names[] = {"idle", "opening", "ready", "locked", "vanilla", "confirming", "exiting",
                                  "closing", "holding", "committing", "committed", "released", "cancelled",
                                  "quarantined"};
    return names[int(s)];
}

enum class Effect { ShowActive, ShowLocked, Hide, InjectB, StopInject, EndHold, Log };
struct Out {
    Effect effect;
    std::string text;
};

struct Timing {
    uint64_t openMs = 1500;     // no ack to OPEN: stay vanilla
    uint64_t confirmMs = 1500;  // no ack to CONFIRM: cancel before touching anything
    uint64_t exitMs = 500;      // after the screen closes, a release for this ped may still follow
    uint64_t closeMs = 1000;    // injected B must lead to this ped's release request
    uint64_t stowMs = 10000;    // stow evidence after the hold ends, else quarantine
    uint64_t retryMs = 250;     // resend an unacknowledged message (same nonce)
    uint64_t giveUpMs = 30000;  // stop resending a final message
};

class Controller {
public:
    // nonceBase: pass a process clock (e.g. GetTickCount64) so a controller created again in the
    // same process never reuses nonces that Lua has already seen.
    explicit Controller(std::string session, Timing timing = {}, uint64_t nonceBase = 0)
        : session_(std::move(session)), t_(timing), nonceCounter_(nonceBase) {}

    State state() const { return state_; }
    const std::string& reason() const { return reason_; }
    uint64_t screen() const { return screen_; }
    bool busy() const { return pending_ || interfering() || state_ == State::Exiting; }

    std::vector<Out> take() {
        std::vector<Out> out;
        out.swap(effects_);
        return out;
    }

    // The fishing script made Throw Back for ped. landing from landingFor().
    void screenOpened(uint64_t now, Ref ped, Ref player, uint64_t landing) {
        expire(now);
        if (busy()) {
            ++screen_;
            stale_ = true;  // events of this unbound screen must not touch the older state
            log("screen while busy stays vanilla");
            return;
        }
        ++screen_;
        stale_ = false;
        ped_ = ped;
        landing_ = landing;
        gen_.clear();
        open_ = true;
        aWasDown_ = true;  // A held from the catch itself does not count
        bSeen_ = false;
        reason_.clear();
        if (!ped.valid() || ped != player) return vanilla("wrong-player");
        if (!landing) return vanilla("no-landing");
        state_ = State::Opening;
        deadline_ = now + t_.openMs;
        send(now, Kind::Open, "-");
    }

    // The fishing script also made its own Keep prompt: a mission screen.
    void missionEvidence(uint64_t now) {
        expire(now);
        if (stale_) return;
        if (interfering()) return log("mission evidence after confirmation ignored");
        if (state_ == State::Opening || state_ == State::Ready || state_ == State::Locked ||
            state_ == State::Confirming || state_ == State::Exiting) {
            const bool reserved = state_ != State::Locked;
            hidePrompt();
            state_ = State::Vanilla;
            reason_ = "mission";
            if (reserved) send(now, Kind::Cancel, "mission");
        }
    }

    // The game closes the screen before it asks for the release in the same frame, so an exit
    // is decided only when no release for this ped follows within exitMs.
    void screenClosed(uint64_t now) {
        expire(now);
        if (stale_) return;
        open_ = false;
        switch (state_) {
        case State::Opening:
        case State::Ready:
        case State::Confirming:
            hidePrompt();
            state_ = State::Exiting;
            deadline_ = now + t_.exitMs;
            break;
        case State::Locked:
        case State::Vanilla:
            hidePrompt();
            break;
        default:
            break;  // Closing: the release request follows the close in the same frame
        }
    }

    // Raw pad state, sampled on the script fiber.
    void pad(uint64_t now, bool a, bool b) {
        expire(now);
        const bool edge = a && !aWasDown_;
        aWasDown_ = a;
        if (stale_) return;
        if (state_ == State::Confirming && b) {
            bSeen_ = true;  // A+B: B wins, nothing touched yet
            hidePrompt();
            finish(State::Released, "a-and-b");
            send(now, Kind::Cancel, "release");
            return;
        }
        if (!edge) return;
        if (state_ == State::Locked) return log("A ignored: " + reason_);
        if (state_ != State::Ready || b) return;
        state_ = State::Confirming;
        deadline_ = now + t_.confirmMs;
        send(now, Kind::Confirm, "-");
    }

    // Observer: the script asks to release the fish for ped. true holds the request back.
    bool releaseRequest(uint64_t now, Ref ped) {
        if (ped != ped_ || !ped.valid() || stale_) return false;
        if (state_ == State::Closing && now > deadline_) {
            // Too late to be ours: the fish goes back as in vanilla and nothing was held.
            effects_.push_back({Effect::StopInject, ""});
            finish(State::Released, "late-release");
            send(now, Kind::Cancel, "release");
            return false;
        }
        if (state_ == State::Closing) {
            state_ = State::Holding;
            deadline_ = now + t_.stowMs;
            effects_.push_back({Effect::EndHold, ""});
            return true;
        }
        expire(now);
        // Before any interference a release is the player's B, also after a cancel was sent.
        if (state_ == State::Opening || state_ == State::Ready || state_ == State::Confirming ||
            state_ == State::Exiting || state_ == State::Cancelled) {
            hidePrompt();
            finish(State::Released, "b");
            send(now, Kind::Cancel, "release");
        } else if (state_ == State::Locked || state_ == State::Vanilla) {
            hidePrompt();
        }
        return false;
    }

    // Positive evidence that this ped stowed this landing. Never a timer or a task clear.
    void stowEvidence(uint64_t now, Ref ped, uint64_t landing) {
        expire(now);  // late evidence after the stow window does not commit
        if (state_ != State::Holding || ped != ped_ || landing != landing_) return log("stow evidence ignored");
        state_ = State::Committing;
        send(now, Kind::Stowed, "-");
    }

    void deliver(uint64_t now, const std::string& line) {
        expire(now);  // an answer after its deadline finds the request already superseded
        Ack a;
        if (!parseAck(line, a) || a.session != session_) return;
        if (!gen_.empty() && a.gen != gen_) {
            gen_ = a.gen;
            return generationChanged(now);
        }
        if (a.hello) {
            if (gen_.empty() && pending_) gen_ = a.gen;
            return;
        }
        if (!pending_ || a.nonce != nonce_ || a.seq != landing_ || a.screen != screen_ || a.player != ped_.token())
            return;
        gen_ = a.gen;
        const Kind kind = kind_;
        pending_ = false;
        if (kind == Kind::Open) return openAnswer(now, a);
        if (kind == Kind::Confirm) return confirmAnswer(now, a);
        if (kind == Kind::Stowed) {
            if (a.status == "committed") finish(State::Committed, "");
            else finish(State::Quarantined, a.reason);
            return;
        }
        if (kind == Kind::Unsure) finish(State::Quarantined, reason_);
        // Cancel: the state was already final.
    }

    void tick(uint64_t now) { expire(now); }

    // Transport. Returns the line to write now, if any.
    bool outgoing(uint64_t now, std::string& line) {
        expire(now);
        if (!pending_ || now < sendAt_) return false;
        line = line_;
        return true;
    }
    void written(uint64_t now, bool ok) {
        sendAt_ = now + t_.retryMs;
        if (!ok) {
            ++failures_;
            log(std::string("write failed: ") + name(kind_));
        }
    }
    int failures() const { return failures_; }

private:
    // Deadlines, applied at the start of every event so no decision depends on tick order.
    void expire(uint64_t now) {
        switch (state_) {
        case State::Opening:
            if (now > deadline_) {
                vanilla("no-ack");
                send(now, Kind::Cancel, "timeout");
            }
            break;
        case State::Confirming:
            if (now > deadline_) {
                hidePrompt();
                finish(State::Cancelled, "no-ack");
                send(now, Kind::Cancel, "timeout");
            }
            break;
        case State::Exiting:
            if (now > deadline_) {
                finish(State::Cancelled, "exit");
                send(now, Kind::Cancel, "exit");
            }
            break;
        case State::Closing:
            if (now > deadline_) {
                effects_.push_back({Effect::StopInject, ""});
                if (open_) {
                    // The injected B did not reach the script. Nothing was held.
                    finish(State::Cancelled, "no-effect");
                    send(now, Kind::Cancel, "no-effect");
                } else {
                    finish(State::Quarantined, "no-release");
                    send(now, Kind::Unsure, "no-release");
                }
            }
            break;
        case State::Holding:
            if (now > deadline_) {
                finish(State::Quarantined, "no-stow");
                send(now, Kind::Unsure, "no-stow");
            }
            break;
        default:
            break;
        }
        if (pending_ && now - first_ > t_.giveUpMs && !(kind_ == Kind::Open || kind_ == Kind::Confirm)) {
            pending_ = false;
            if (kind_ == Kind::Stowed || kind_ == Kind::Unsure) finish(State::Quarantined, "unacknowledged");
            log(std::string("gave up on ") + name(kind_));
        }
    }

    std::string session_, gen_, reason_, line_, arg_;
    Timing t_;
    State state_ = State::Idle;
    Ref ped_;
    uint64_t landing_ = 0, screen_ = 0, nonce_ = 0, deadline_ = 0, sendAt_ = 0, first_ = 0;
    uint64_t nonceCounter_ = 0;
    Kind kind_ = Kind::Open;
    bool pending_ = false, open_ = false, aWasDown_ = true, bSeen_ = false, prompt_ = false, stale_ = false;
    int failures_ = 0;
    std::vector<Out> effects_;

    bool interfering() const {
        return state_ == State::Closing || state_ == State::Holding || state_ == State::Committing;
    }
    void log(const std::string& text) { effects_.push_back({Effect::Log, text}); }
    void hidePrompt() {
        if (prompt_) effects_.push_back({Effect::Hide, ""});
        prompt_ = false;
    }
    void vanilla(const char* why) {
        hidePrompt();
        state_ = State::Vanilla;
        reason_ = why;
    }
    void finish(State s, const std::string& why) {
        state_ = s;
        if (!why.empty()) reason_ = why;
    }
    // One message in flight. A newer one supersedes it under a fresh nonce.
    void send(uint64_t now, Kind k, const std::string& arg) {
        kind_ = k;
        arg_ = arg;
        nonce_ = ++nonceCounter_;
        line_ = encodeRequest(k, session_, landing_, screen_, ped_.token(), nonce_, arg);
        pending_ = true;
        sendAt_ = now;
        first_ = now;
    }

    void openAnswer(uint64_t now, const Ack& a) {
        if (state_ != State::Opening) return;
        if (a.status == "ready" && open_) {
            state_ = State::Ready;
            prompt_ = true;
            effects_.push_back({Effect::ShowActive, ""});
        } else if (a.status == "locked" && open_) {
            state_ = State::Locked;
            reason_ = a.reason;
            prompt_ = true;
            effects_.push_back({Effect::ShowLocked, a.reason});
        } else {
            vanilla(a.reason == "-" ? a.status.c_str() : a.reason.c_str());
            if (a.status == "ready" || a.status == "confirmed") send(now, Kind::Cancel, "exit");
        }
    }
    void confirmAnswer(uint64_t now, const Ack& a) {
        if (state_ != State::Confirming) return;
        if (a.status != "confirmed") {
            if (a.status == "locked") {
                state_ = State::Locked;
                reason_ = a.reason;
                effects_.push_back({Effect::ShowLocked, a.reason});
            } else {
                vanilla(a.reason == "-" ? a.status.c_str() : a.reason.c_str());
            }
            return;
        }
        if (bSeen_ || !open_) {
            finish(State::Cancelled, open_ ? "a-and-b" : "exit");
            send(now, Kind::Cancel, bSeen_ ? "release" : "exit");
            return;
        }
        // Positive, matching acknowledgement: close the screen by the script's own B path
        // and hold back only this ped's release request.
        hidePrompt();
        state_ = State::Closing;
        deadline_ = now + t_.closeMs;
        effects_.push_back({Effect::InjectB, ""});
    }
    void generationChanged(uint64_t now) {
        // The Lua side reloaded and lost its reservations.
        if (interfering()) {
            if (state_ == State::Closing) effects_.push_back({Effect::StopInject, ""});
            finish(State::Quarantined, "lua-reload");
            send(now, Kind::Unsure, "lua-reload");
            return;
        }
        if (state_ == State::Opening) {
            send(now, Kind::Open, "-");
        } else if (state_ == State::Confirming) {
            send(now, Kind::Confirm, "-");
        } else if (state_ == State::Ready) {
            state_ = State::Opening;
            deadline_ = now + t_.openMs;
            send(now, Kind::Open, "-");
        } else if (pending_) {
            const std::string arg = arg_;
            send(now, kind_, arg);
        }
    }
};

}  // namespace keepack
