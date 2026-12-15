// E01b trial adapter. Included by the trial build only (prepare.py in this folder), inside ViceHook's
// trace.cpp after the Club observer state. Opt-in with keep-trial.on beside the Club main.lua.
//
// Passive: observers copy cells into keeptrial::Ring and return the game's own result unchanged.
// No native is called, no ped flag is written, no prompt is created or deleted, no input is injected
// and no release is held. The tick drains the ring, samples the raw pad read-only, draws the optional
// informational lock text with ViceHook's overlay and appends keep-trial.log (private, local).
namespace keeptrialLive {
using namespace ::keeptrial;
Ring<4096> ring;
std::atomic<bool> enabled{false}, hotOpen{false};
std::atomic<uint64_t> hotUntil{0};
Correlator corr;
std::wstring logPath;
size_t logBytes = 0;
constexpr size_t logCap = 8 * 1024 * 1024;

void observe(NativeContext* ctx, Slot* s) {
    const int n = ctx->argc;
    uint64_t args[12]{};
    const bool valid = ctx->args && n >= 1 && n <= 12;
    if (valid) std::memcpy(args, ctx->args, n * sizeof(uint64_t));
    s->orig(ctx);  // the game's call always runs, with its own arguments
    if (!valid || !enabled.load(std::memory_order_relaxed)) return;
    const uint64_t now = GetTickCount64();
    const uint64_t ret = ctx->ret && ctx->retc > 0 ? ctx->ret[0] : 0;
    if (s->id == screenId) {
        if (uint32_t(args[0])) hotOpen = true;
        else { hotOpen = false; hotUntil = now + 10000; }
    }
    const bool window = hotOpen.load(std::memory_order_relaxed) || now < hotUntil.load(std::memory_order_relaxed);
    Event e;
    if (fromNative(s->id, args, n, ret, window, now, e)) ring.capture(e);
}

void append(const std::string& text) {
    if (logBytes >= logCap) return;
    FILE* f = nullptr;
    if (_wfopen_s(&f, logPath.c_str(), L"ab") || !f) return;
    const size_t w = fwrite(text.data(), 1, text.size(), f);
    fclose(f);
    logBytes += w;
}

void start(const std::wstring& dir, uint64_t session) {
    FILE* f = nullptr;
    if (_wfopen_s(&f, (dir + L"keep-trial.on").c_str(), L"rb") || !f) return;
    char first[64]{};
    fread(first, 1, sizeof first - 1, f);
    fclose(f);
    corr.lock = parseLock(first);
    corr.session = session;
    logPath = dir + L"keep-trial.log";
    int queued = 0, wanted = 0;
    for (auto id : watched) {
        ++wanted;
        auto slot = slotOf(id);
        if (!slot) { vhLog("Club keep trial: no observer for %016llX", (unsigned long long)id); continue; }
        auto r = MH_QueueEnableHook(slot->target);
        if (r == MH_OK || r == MH_ERROR_ENABLED) ++queued;
    }
    enabled = queued == wanted;
    char head[160];
    std::snprintf(head, sizeof head, "E01B1 session=%llx observers=%d/%d lock=%s\n",
                  (unsigned long long)session, queued, wanted, corr.lock.empty() ? "none" : corr.lock.c_str());
    append(head);
    vhLog("Club keep trial: %s, %d/%d observers, lock %s", enabled ? "observing" : "unavailable", queued, wanted,
          corr.lock.empty() ? "none" : corr.lock.c_str());
}

// ViceHook tick, called from clubTick with the Club tracker's landing sequence. Never from an observer.
void tick(uint64_t sequence) {
    if (!enabled) return;
    const uint64_t now = GetTickCount64();
    std::vector<Event> extra;
    if (sequence) {
        uint64_t model = 0;
        {
            std::lock_guard<std::mutex> g(fishLock);
            if (sequence > corr.landing) model = fish.recent[(sequence - 1) % fish.recent.size()].model;
        }
        Event e;
        if (corr.landed(sequence, model, now, e)) extra.push_back(e);
    }
    static std::array<Event, 4096> batch;
    uint64_t drops = 0;
    const size_t n = ring.take(batch, drops);
    std::string out;
    for (const auto& e : extra) out += corr.line(e) + "\n";
    for (size_t i = 0; i < n; ++i) out += corr.line(batch[i]) + "\n";
    extra.clear();
    corr.pad(padButtonsRaw(), now, extra);
    const bool show = corr.overlayFrame(now, extra);
    for (const auto& e : extra) out += corr.line(e) + "\n";
    if (drops) out += std::to_string(now) + " dropped " + std::to_string(drops) + "\n";
    if (show) {
        const std::string text = Correlator::overlayText(corr.lock);
        drawRect(0.30f, 0.875f, 0.40f, 0.04f, 0x000000A0u);
        drawText(text.c_str(), 0.50f, 0.882f, 0.022f, 0xFFD27AFFu, 1);
    }
    if (!out.empty()) append(out);
}
}  // namespace keeptrialLive
