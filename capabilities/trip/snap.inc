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
constexpr uint64_t createPed=0x84FAC91ED5FE7B56ull;   // VI_CREATE_PED_ASYNC(model, vector, ...)
std::atomic<bool> spawnOn{false};
std::unordered_set<uint64_t> fishModels;   // filled before the hook goes live, then read only
struct Spawn { uint64_t ms, model; float x,y,z; void* frames[16]; unsigned short depth; };
Spawn spawns[64];
std::atomic<uint32_t> spawnHead{0}, spawnTail{0};
bool owns(uint64_t id) { return (enabled && id==tension) || (spawnOn && id==createPed); }
float asFloat(uint32_t bits) { float v; std::memcpy(&v,&bits,4); return v; }
// The fishing script spawns the fish around a cast lure with this call. Fish models only.
void spawned(NativeContext* c) {
    if(!c->args || c->argc<3 || !fishModels.count(c->args[0])) return;
    const uint32_t i=spawnHead.load();
    if(i-spawnTail.load()>=64) return;
    float v[4]; std::memcpy(v,c->args+1,16);
    auto& e=spawns[i%64];
    e={GetTickCount64(),c->args[0],v[0],v[1],v[2]};
    e.depth=RtlCaptureStackBackTrace(1,16,e.frames,nullptr);   // who asked for this fish
    spawnHead=i+1;
}
void observe(NativeContext* c,Slot* s) {
    s->orig(c);
    if(s->id==createPed) return spawned(c);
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
