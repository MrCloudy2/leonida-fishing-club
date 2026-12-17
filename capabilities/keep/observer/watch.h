#pragma once
// E01d passive Keep observer: the portable core. Pure C++17, no Windows, game or file access.
//
// ViceHook 0.13's nativeWatch calls a watcher after each game-script call to a native, on whichever game worker
// thread made it, possibly several at once. Collector::watch() is the only function a watcher calls. It reads
// two atomics, copies a few argument cells into a lock-free bounded ring and returns. It never allocates, blocks,
// calls a native or touches a file. Collector::drain() runs on the plugin's script fiber. It turns the ring into
// E01B1 log lines through the unchanged E01b Correlator, so trial/replay.py classifies both sources the same way.
//
// Loss is never silent. A full ring counts drops, and the next drain writes "<ms> dropped <n>", which makes the
// segment not intact. A watcher still in flight when the collector stops counts as a drop as well. A failed
// registration shows as observers k/10 in the header.
#include "../trial/observer.h"
#include <atomic>
#include <cstdint>
#include <string>
#include <vector>

namespace keepwatch {
using namespace ::keeptrial;

// Bounded multi-producer, single-consumer ring (per-slot sequence numbers). push() never waits: when the slot it
// would take is still unread it gives up and counts a drop. N must be a power of two.
template <size_t N> class Ring {
    static_assert(N && !(N & (N - 1)), "power of two");
    struct Slot {
        std::atomic<uint64_t> seq;
        Event e;
    };
    Slot slots_[N];
    alignas(64) std::atomic<uint64_t> head_{0};  // next ticket for producers
    alignas(64) uint64_t tail_ = 0;              // consumer only
    alignas(64) std::atomic<uint64_t> dropped_{0};

public:
    Ring() { for (size_t i = 0; i < N; ++i) slots_[i].seq.store(i, std::memory_order_relaxed); }
    bool push(const Event& e) {
        uint64_t pos = head_.load(std::memory_order_relaxed);
        for (;;) {
            Slot& s = slots_[pos & (N - 1)];
            const uint64_t seq = s.seq.load(std::memory_order_acquire);
            const int64_t diff = int64_t(seq) - int64_t(pos);
            if (diff == 0) {
                if (head_.compare_exchange_weak(pos, pos + 1, std::memory_order_relaxed)) {
                    s.e = e;
                    s.seq.store(pos + 1, std::memory_order_release);
                    return true;
                }
            } else if (diff < 0) {
                dropped_.fetch_add(1, std::memory_order_relaxed);  // full: never overwrite unread evidence
                return false;
            } else {
                pos = head_.load(std::memory_order_relaxed);
            }
        }
    }
    // Consumer: the oldest published event. A claimed but unpublished slot stops the batch (it shows next drain).
    bool pop(Event& out) {
        Slot& s = slots_[tail_ & (N - 1)];
        if (s.seq.load(std::memory_order_acquire) != tail_ + 1) return false;
        out = s.e;
        s.seq.store(tail_ + N, std::memory_order_release);
        ++tail_;
        return true;
    }
    uint64_t takeDrops() { return dropped_.exchange(0, std::memory_order_relaxed); }
    void addDrops(uint64_t n) { dropped_.fetch_add(n, std::memory_order_relaxed); }
};

// The Club landing journal (mods/scripts/Club/landings.txt): "<session>\n" then "<seq> <MODEL> <lb> <tag>" rows.
// Only a journal of this process session counts. A stale file from an earlier process gives nothing.
struct Journal {
    uint64_t seq = 0, model = 0;
};
inline bool parseJournal(const std::string& text, uint64_t session, Journal& out) {
    out = Journal{};
    size_t eol = text.find('\n');
    if (eol == std::string::npos || eol == 0 || eol > 20) return false;
    for (size_t i = 0; i < eol; ++i) if (text[i] < '0' || text[i] > '9') return false;
    if (text.compare(0, eol, std::to_string(session)) != 0) return false;
    size_t at = eol + 1;
    while (at < text.size()) {
        size_t end = text.find('\n', at);
        if (end == std::string::npos) break;  // a torn last row is ignored
        unsigned long long seq = 0, model = 0;
        char lb[32];
        unsigned tag = 0;
        const std::string row = text.substr(at, end - at);
        if (std::sscanf(row.c_str(), "%llu %llx %31s %u", &seq, &model, lb, &tag) == 4 && seq > out.seq) {
            out.seq = seq;
            out.model = model;
        }
        at = end + 1;
    }
    return out.seq > 0;
}

// Flow sample for the diagnostic line: the story runner held (a mission in progress) or not, or unknown.
enum class Flow : uint8_t { Unknown, Free, Held };

class Collector {
public:
    static constexpr size_t kRing = 4096, kBatch = 512, kLogCap = 8u << 20;
    explicit Collector(uint64_t session = 0) { corr_.session = session; }

    // Watcher threads. Copies and returns.
    void watch(uint64_t id, const uint64_t* args, int argc, const uint64_t* ret, uint64_t nowMs) {
        inflight_.fetch_add(1, std::memory_order_acq_rel);
        if (enabled_.load(std::memory_order_acquire) && args && argc >= 1 && argc <= 32) {
            if (id == screenId) {
                if (uint32_t(args[0])) hotOpen_.store(true, std::memory_order_relaxed);
                else { hotOpen_.store(false, std::memory_order_relaxed); hotUntil_.store(nowMs + 10000, std::memory_order_relaxed); }
            }
            const bool window = hotOpen_.load(std::memory_order_relaxed) || nowMs < hotUntil_.load(std::memory_order_relaxed);
            Event e;
            if (fromNative(id, args, argc, ret ? ret[0] : 0, window, nowMs, e)) ring_.push(e);
        }
        inflight_.fetch_sub(1, std::memory_order_acq_rel);
    }

    // Script fiber: start a segment. registered is how many of the ten natives accepted the watcher.
    std::string start(int registered, uint64_t session) {
        corr_ = Correlator{};
        corr_.session = session;
        hotOpen_.store(false, std::memory_order_relaxed);
        hotUntil_.store(0, std::memory_order_relaxed);
        flow_ = Flow::Unknown;
        started_ = true;
        enabled_.store(registered == int(sizeof watched / sizeof watched[0]), std::memory_order_release);
        char head[160];
        std::snprintf(head, sizeof head, "E01B1 session=%llx observers=%d/%d lock=none source=watch\n",
                      (unsigned long long)session, registered, int(sizeof watched / sizeof watched[0]));
        return head;
    }
    bool enabled() const { return enabled_.load(std::memory_order_acquire); }

    // Script fiber, once a frame. journal: the latest landing of this session (0 if none). pad: raw buttons.
    std::string drain(uint64_t nowMs, const Journal& journal, uint16_t pad, Flow flow) {
        if (!enabled()) return std::string();  // incomplete registration or stopped: the header says why
        return flush(nowMs, journal, pad, flow);
    }

    // Script fiber, from the unload handler or before a reload: stop accepting, then drain what was published.
    // Anything a watcher was still copying is counted as lost rather than assumed complete.
    std::string stop(uint64_t nowMs) {
        const bool was = enabled_.exchange(false, std::memory_order_acq_rel);
        const int busy = inflight_.load(std::memory_order_acquire);
        if (busy > 0) ring_.addDrops(uint64_t(busy));
        std::string out = was ? flush(nowMs, Journal{}, corr_.padWas, flow_, kRing) : std::string();
        started_ = false;
        return out;
    }
    uint64_t landing() const { return corr_.landing; }
    size_t logged() const { return logged_; }

private:
    std::string flush(uint64_t nowMs, const Journal& journal, uint16_t pad, Flow flow, size_t limit = kBatch) {
        std::string out;
        if (!started_) return out;
        std::vector<Event> extra;
        if (journal.seq) {
            Event e;
            if (corr_.landed(journal.seq, journal.model, nowMs, e)) out += corr_.line(e) + "\n";
        }
        Event e;
        size_t n = 0;
        while (n < limit && ring_.pop(e)) { out += corr_.line(e) + "\n"; ++n; }
        corr_.pad(pad, nowMs, extra);
        for (const auto& x : extra) out += corr_.line(x) + "\n";
        if (flow != flow_) {
            // Diagnostic only: replay never derives mission status or a keep from it.
            flow_ = flow;
            char buf[96];
            std::snprintf(buf, sizeof buf, "%llu flow landing=%llu screen=0 ped=- a=%x b=0\n",
                          (unsigned long long)nowMs, (unsigned long long)corr_.landing, unsigned(flow));
            out += buf;
        }
        if (const uint64_t d = ring_.takeDrops()) out += std::to_string(nowMs) + " dropped " + std::to_string(d) + "\n";
        return cap(out);
    }

    // The log stops at kLogCap. Its last line says so, as a drop, so the segment reads as not intact.
    std::string cap(std::string& out) {
        if (out.empty() || full_) return std::string();
        if (logged_ + out.size() + 64 > kLogCap) {
            full_ = true;
            out = "0 dropped 1\n";
        }
        logged_ += out.size();
        return out;
    }
    Ring<kRing> ring_;
    Correlator corr_;
    std::atomic<bool> enabled_{false}, hotOpen_{false};
    std::atomic<uint64_t> hotUntil_{0};
    std::atomic<int> inflight_{0};
    bool started_ = false, full_ = false;
    Flow flow_ = Flow::Unknown;
    size_t logged_ = 0;
};

}  // namespace keepwatch
