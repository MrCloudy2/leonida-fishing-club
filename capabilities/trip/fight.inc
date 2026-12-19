// LOOP1 fight readout. Read-only port of the F02 probe (capabilities/reeling/trial.cpp,
// research/fight-trials.md) onto the trial DLL's script fiber. No setters or input; the snap probe
// (snap.inc) only observes the tension setter after the game handler ran.
// Rod +0x98 tension (0..1, rod shake above the 0.5 tunable), +0x94 per-burst pull, rod flags
// +0x2C (bit 3 struggle, bit 1 line broken per EasyFishing's comments), line length through
// the task's own getter. Build 1794606036 only, behind the same FNV-1a fingerprints.
VH_API BOOL giveItem(Ped ped, uint32_t itemKey, int count);   // upstream spawn.cpp, 0.14+ (count fixed in 0.17)
namespace fight {
using Bytes=const unsigned char*;
Bytes image;
std::wstring output,journal,lurePath,spawnPath,spawnLog;
std::string recent[24]; unsigned recentAt;
uint64_t spawnRows;
uint64_t lureNext,lureSeen;
bool fault;
uint64_t next,lastFight,rows;
bool supported() {
    image=reinterpret_cast<Bytes>(gameBase());
    if(!image || getGameVersion()!=1794606036) return false;
    __try {
        auto dos=reinterpret_cast<const IMAGE_DOS_HEADER*>(image);
        auto pe=reinterpret_cast<const IMAGE_NT_HEADERS64*>(image+dos->e_lfanew);
        if(pe->Signature!=IMAGE_NT_SIGNATURE || pe->OptionalHeader.SizeOfImage!=0xb06d000) return false;
        struct Check { unsigned rva,size,hash; };
        constexpr Check checks[]={
            {0x4ab25f0,127,0xb5a8b0a0},{0x31fd00,60,0x85820ce1},
            {0x526e340,49,0x1a8f4758},{0x4a83160,65,0x9293d2ba},
            {0x2c5eab0,54,0x76b6677f},{0x2c66800,8,0xa487e7e9},
            {0x2c66750,31,0x19f1650a},{0x2553d60,114,0x69d377b0},
            {0x4aa2480,101,0x918dce5d},{0x4aa2353,290,0xdf6772cf},{0x2c6be17,56,0x18f94c8d}
        };
        for(auto c:checks) {
            unsigned h=2166136261u;
            for(unsigned i=0;i<c.size;++i) h=(h^image[c.rva+i])*16777619u;
            if(h!=c.hash) { vhLog("Trip fight readout: check failed rva=0x%x",c.rva); return false; }
        }
    } __except(EXCEPTION_EXECUTE_HANDLER) { return false; }
    return true;
}
template<class T> T at(Bytes base,unsigned offset) { T v; std::memcpy(&v,base+offset,sizeof v); return v; }
struct Row { int phase=-1; unsigned rod=0; float tension=NAN,pull=NAN,f9c=NAN,line=NAN,input=NAN,peak=-1; int lx=0,ly=0,rt=0;
             unsigned lureMode=2; uint64_t lureKey=0; };
// Per hooked fight, for the snap log: tension-seconds, seconds above the 0.5 shake mark.
struct Strain { uint64_t last; double area,over; float peak; int phase; } strain{};
bool sample(Row& r) {
    nativeInit(0x6471F11FF69D8A77ull);   // PLAYER_PED_ID
    auto res=nativeCall();
    if(nativeLastFault() || !res) return false;
    alignas(16) uint64_t player[2]={res[0],res[1]};
    if(!player[0]) return true;
    __try {
        auto ped=reinterpret_cast<Bytes(*)(void*)>(uintptr_t(image)+0x526e340)(player);
        if(!ped) return true;
        auto task=reinterpret_cast<Bytes(*)(Bytes)>(uintptr_t(image)+0x31fd00)(ped);
        if(!task) return true;
        r.phase=(at<unsigned>(task,0xd0)>>18)&127;
        if(r.phase<8 || r.phase>13) return true;
        auto rod=reinterpret_cast<Bytes(*)(Bytes)>(uintptr_t(image)+0x2c5eab0)(task);
        if(!rod) return true;
        r.rod=at<unsigned>(rod,0x2c);
        r.pull=at<float>(rod,0x94);
        r.tension=at<float>(rod,0x98);
        r.f9c=at<float>(rod,0x9c);
        r.line=reinterpret_cast<float(*)(unsigned)>(uintptr_t(image)+0x2553d60)(at<unsigned>(rod,0x54));
        // Equipped lure (static research, captures only): the fishing program applies the lure to
        // the rod as mode +0x30 and a 64-bit key, +0x38 for mode 0 (the six lures), +0x40 for mode 1.
        r.lureMode=at<unsigned>(rod,0x30);
        if(r.lureMode<=1) r.lureKey=at<uint64_t>(rod,r.lureMode?0x40:0x38);
    } __except(EXCEPTION_EXECUTE_HANDLER) { fault=true; return false; }
    alignas(16) float out[4]={NAN};
    nativeInit(0x790A5E6474E3089Full);   // _GET_FISHING_REEL_INPUT (player, float*)
    nativePush64(player[0]); nativePush64(player[1]); nativePush64(uint64_t(out));
    nativeCall();
    if(!nativeLastFault()) r.input=out[0];
    VhPad pad{};
    if(getPadState(&pad)) { r.lx=pad.thumbLX; r.ly=pad.thumbLY; r.rt=pad.rightTrigger; }
    return true;
}
void write(const std::wstring& path,const char* text) {
    auto tmp=path+L".tmp";
    FILE* f=nullptr;
    if(_wfopen_s(&f,tmp.c_str(),L"wb") || !f) return;
    bool ok=fputs(text,f)>=0;
    if(!fclose(f) && ok) MoveFileExW(tmp.c_str(),path.c_str(),MOVEFILE_REPLACE_EXISTING);
}
// One large saltwater lure per fresh Lua request ("session stamp"), on this script fiber.
void lure(uint64_t now) {
    if(now<lureNext) return;
    lureNext=now+500;
    FILE* f=nullptr;
    if(_wfopen_s(&f,lurePath.c_str(),L"rb") || !f) return;
    unsigned long long run=0,stamp=0;
    const bool ok=fscanf_s(f,"%llu %llu",&run,&stamp)==2;
    fclose(f);
    if(!ok || run!=tripClose::session || stamp<=lureSeen || now<stamp || now-stamp>5000) return;
    lureSeen=stamp;
    nativeInit(0x6471F11FF69D8A77ull);
    auto res=nativeCall();
    if(nativeLastFault() || !res || !res[0]) return vhLog("Trip lure grant: no player");
    Ped ped{res[0],res[1]};
    vhLog("Trip lure grant: %s",giveItem(ped,0x145128D1u,1)?"submitted":"refused");
}
// Snap probe (snap.inc): every rod flag call the fishing script makes while hooked, with the
// script's own tension at that moment, and a summary when the hooked phase ends.
void probe(const Row& r,uint64_t now) {
    snap::live=r.phase>=8 && r.phase<=13;
    static bool told;
    if(snap::calls && !told) {
        told=true;
        vhLog("Trip fight probe: tension setter argc %u raw 0x%llx",snap::firstArgc.load(),
              (unsigned long long)snap::firstRaw.load());
    }
    for(uint32_t t=snap::tail.load();t!=snap::head.load();snap::tail=++t) {
        const auto& f=snap::ring[t%32];
        vhLog("Trip fight flag %llu=%llu argc %u tension %.3f peak %.3f line %.1f input %.2f stick %d,%d ms %llu",
              (unsigned long long)f.bit,(unsigned long long)f.on,f.argc,snap::asFloat(f.tension),
              strain.peak,r.line,r.input,r.lx,r.ly,(unsigned long long)(now-f.ms));
    }
    if(r.phase==9) {
        const float t=r.peak>=0?r.peak:r.tension;
        if(strain.phase!=9) strain={now,0,0,0,9};
        const double dt=(now-strain.last)/1000.0;
        if(t==t) { strain.area+=t*dt; if(t>0.5f) strain.over+=dt; if(t>strain.peak) strain.peak=t; }
        strain.last=now;
    } else if(strain.phase==9) {
        vhLog("Trip fight end: phase %d rod %u strain %.2f over-0.5 %.1fs peak %.3f line %.1f input %.2f stick %d,%d",
              r.phase,r.rod,strain.area,strain.over,strain.peak,r.line,r.input,r.lx,r.ly);
        strain.phase=r.phase;
    }
}
// Fish the script spawned around the lure: the 24 latest for the Lua readout, and a bounded
// private journal for the spawn map ("session ms model x y z").
void drainSpawns() {
    bool fresh=false;
    std::string log;
    for(uint32_t t=snap::spawnTail.load();t!=snap::spawnHead.load();snap::spawnTail=++t) {
        const auto& e=snap::spawns[t%64];
        char line[128];
        snprintf(line,sizeof line,"%llu %llu %016llX %.1f %.1f %.1f\n",tripClose::session,e.ms,e.model,e.x,e.y,e.z);
        recent[recentAt++%24]=line;
        if(spawnRows<200000) { log+=line; ++spawnRows; }
        fresh=true;
    }
    if(!fresh) return;
    std::string all;
    for(unsigned i=0;i<24;i++) all+=recent[(recentAt+i)%24];
    write(spawnPath,all.c_str());
    FILE* f=nullptr;
    if(!log.empty() && !_wfopen_s(&f,spawnLog.c_str(),L"ab") && f) { fputs(log.c_str(),f); fclose(f); }
}
void tick() {
    const auto now=GetTickCount64();
    lure(now);
    drainSpawns();
    if(fault || now<next) return;
    next=now+50;   // 20 Hz: the readout follows a 12 s struggle cycle and 0.5 s tension releases
    Row r;
    if(!sample(r)) { vhLog("Trip fight readout stopped: fault"); fault=true; return; }
    if(snap::enabled) {
        const uint32_t bits=snap::peakBits.exchange(0);
        if(bits) r.peak=snap::asFloat(bits);
        probe(r,now);
    }
    static unsigned lastMode=~0u; static uint64_t lastKey;
    if(r.phase>=8 && (r.lureMode!=lastMode || r.lureKey!=lastKey)) {
        lastMode=r.lureMode; lastKey=r.lureKey;
        vhLog("Trip lure on rod: mode %u key %016llX",r.lureMode,(unsigned long long)r.lureKey);
    }
    char line[288];
    snprintf(line,sizeof line,"%llu %llu %d %u %.3f %.4f %.4f %.3f %.3f %.3f %d %d %d %u %016llX\n",tripClose::session,now,
             r.phase,r.rod,r.tension,r.pull,r.f9c,r.line,r.input,r.peak,r.lx,r.ly,r.rt,r.lureMode,(unsigned long long)r.lureKey);
    const bool active=r.phase>=7 && r.phase<=13;
    if(active) lastFight=now;
    if(active || now-lastFight<3000) {
        write(output,line);
        // Bounded private trace for per-species difficulty: about 3 h of hooked play at 10 Hz.
        // From phase 7 on, so the bite and hook-set windows are timed too.
        if(r.phase>=7 && rows<100000 && (rows++&1)==0) {
            FILE* f=nullptr;
            if(!_wfopen_s(&f,journal.c_str(),L"ab") && f) { fputs(line,f); fclose(f); }
        }
    }
}
void start(const std::wstring& dir) {
    if(!tripClose::enabled) return;
    if(!supported()) { vhLog("Trip fight readout unavailable: build or fingerprints"); return; }
    output=dir+L"fight.txt";
    journal=dir+L"fight-log.txt";
    lurePath=dir+L"lure-request.txt";
    spawnPath=dir+L"spawns.txt";
    spawnLog=dir+L"spawn-log.txt";
    snap::fishModels=sonar::species;
    if(auto create=slotOf(snap::createPed); create && !snap::fishModels.empty())
        snap::spawnOn=MH_QueueEnableHook(create->target)==MH_OK;
    vhLog("Trip spawn watch %s, %zu species",snap::spawnOn?"on":"unavailable",snap::fishModels.size());
    auto slot=slotOf(snap::tension);
    snap::enabled=slot && MH_QueueEnableHook(slot->target)==MH_OK;
    vhLog("Trip fight readout ready, snap probe %s",snap::enabled?"on":"unavailable");
    scriptRegister(reinterpret_cast<HMODULE>(&__ImageBase),[]{for(;;){tick();scriptWait(0);}});
}
}
