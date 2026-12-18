// LOOP1 snap probe. Post-call observer on the fishing script's rod setters, research only:
// 0x73406ED11F4030B6 stores the script's tension at rod +0x98 and 0x0F456975F69039B3 sets
// rod flag bits (bit 1 line broken). The game handler always runs first and unchanged. The
// callback only stores numbers; the fight fiber (fight.inc) does every write and log.
namespace snap {
constexpr uint64_t tension=0x73406ED11F4030B6ull, flags=0x0F456975F69039B3ull;
std::atomic<bool> enabled{false}, live{false};
std::atomic<uint32_t> peakBits{0}, lastBits{0}, firstArgc{0};
std::atomic<uint64_t> calls{0}, firstRaw{0};
struct Flag { uint64_t ms, bit, on; uint32_t argc, tension; };
Flag ring[32];
std::atomic<uint32_t> head{0};
std::atomic<uint32_t> tail{0};
bool owns(uint64_t id) { return enabled && id==tension; }
float asFloat(uint32_t bits) { float v; std::memcpy(&v,&bits,4); return v; }
void observe(NativeContext* c,Slot* s) {
    s->orig(c);
    if(!c->args || c->argc<3) return;
    if(!calls.fetch_add(1)) { firstArgc=uint32_t(c->argc); firstRaw=c->args[2]; }
    const uint32_t bits=uint32_t(c->args[2]);
    lastBits=bits;
    const float v=asFloat(bits);
    uint32_t old=peakBits.load();
    while(v==v && v>asFloat(old) && !peakBits.compare_exchange_weak(old,bits)) {}
}
// Called from tripClose::observe before the game handler, any entity, only while hooked.
void flag(const uint64_t* a,int argc) {
    if(!enabled || !live || !a || argc<4) return;
    const uint32_t i=head.load();
    if(i-tail.load()>=32) return;
    ring[i%32]={GetTickCount64(),a[2],a[3],uint32_t(argc),lastBits.load()};
    head=i+1;
}
}
