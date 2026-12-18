// LOOP1 fight readout. Read-only port of the F02 probe (capabilities/reeling/trial.cpp,
// research/fight-trials.md) onto the trial DLL's script fiber. No setters or input; the snap probe
// (snap.inc) only observes the tension setter after the game handler ran.
// Rod +0x98 tension (0..1, rod shake above the 0.5 tunable), +0x94 per-burst pull, rod flags
// +0x2C (bit 3 struggle, bit 1 line broken per EasyFishing's comments), line length through
// the task's own getter. Build 1794606036 only, behind the same FNV-1a fingerprints.
VH_API BOOL giveItemCount(Ped ped, uint32_t itemKey, int count);   // trial spawn.cpp (prepare.py)
}   // trace.cpp includes this inside its anonymous namespace; the trace entry point is global
std::string traceFindStart(const std::vector<std::string>& values);
namespace {
namespace fight {
using Bytes=const unsigned char*;
Bytes image;
std::wstring output,journal,lurePath,spawnPath,spawnLog;
std::string recent[24]; unsigned recentAt;
uint64_t spawnRows;
uint64_t lureNext,lureSeen;
bool fault,traceArmed;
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
struct Row { int phase=-1; unsigned rod=0; float tension=NAN,pull=NAN,f9c=NAN,line=NAN,input=NAN,peak=-1; int lx=0,ly=0,rt=0; };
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
// The game's unlock table (research/fish/README.md, "Large lure"). UNLOCK_IS_UNLOCKED (0x1500390)
// reads the manager at image 0xA922F90 and asks 0x93E950 (manager, hash), which takes the
// manager's own lock, for a pointer to the unlock's flag byte: bit 0x2 unlocked, 0x4 visible.
// Both functions are fingerprinted. Returns the flag byte before the change, or -1.
int unlockItem(unsigned hash) {
    struct Check { unsigned rva,size,hash; };
    constexpr Check checks[]={{0x1500390,0x40,0xc477838b},{0x93e950,0x30,0x6c268412}};
    __try {
        for(auto c:checks) {
            unsigned h=2166136261u;
            for(unsigned i=0;i<c.size;++i) h=(h^image[c.rva+i])*16777619u;
            if(h!=c.hash) { vhLog("Trip unlock: check failed rva=0x%x",c.rva); return -1; }
        }
        auto mgr=*reinterpret_cast<void* const*>(image+0xA922F90);
        if(!mgr) { vhLog("Trip unlock: no unlock manager"); return -1; }
        auto find=reinterpret_cast<unsigned char*(*)(void*,unsigned)>(uintptr_t(image)+0x93e950);
        unsigned char* flags=find(mgr,hash);
        if(!flags) { vhLog("Trip unlock: 0x%08X not in the unlock table",hash); return -1; }
        const int before=*flags;
        *flags=static_cast<unsigned char>(before|6);
        vhLog("Trip unlock: 0x%08X flags 0x%02x -> 0x%02x",hash,before,*flags);
        return before;
    } __except(EXCEPTION_EXECUTE_HANDLER) { vhLog("Trip unlock: fault"); return -1; }
}
// One large saltwater lure per fresh Lua request ("session stamp"), on this script fiber:
// its unlock first, then one item through the give task.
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
    unlockItem(0x145128D1u);
    vhLog("Trip lure grant: %s",giveItemCount(ped,0x145128D1u,1)?"submitted":"refused");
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
// Species research: one background pass over the game's readable memory for the Club fish model
// keys. Groups of keys within 1 KB are dumped (hex, region-relative offsets) to memscan.txt, to
// find the tables the fishing script picks species from. Read only, private file, once per run.
std::wstring scanPath,scanDir;
bool scanArmed,scanBusy;
uint64_t scanLast;
float scanAt[3];
struct ScanState { const uint64_t* keys; size_t count; FILE* out; uintptr_t base; size_t hits,groups; };
bool isKey(const ScanState& st,uint64_t v) { return std::binary_search(st.keys,st.keys+st.count,v); }
// No C++ objects here: __try needs a frame without unwinding.
void scanRegion(ScanState& st,const unsigned char* p,size_t n,DWORD prot,DWORD type) {
    __try {
        size_t last=SIZE_MAX;
        for(size_t i=0;i+8<=n && st.groups<400;i+=8) {
            uint64_t v; std::memcpy(&v,p+i,8);
            if(!isKey(st,v)) continue;
            ++st.hits;
            if(last!=SIZE_MAX && i-last<1024) continue;   // one dump per cluster
            // Distinct keys in the next 1 KB; a lone key is usually a ped instance.
            uint64_t seen[64]; size_t distinct=0;
            for(size_t j=i;j+8<=n && j<i+1024;j+=8) {
                uint64_t w; std::memcpy(&w,p+j,8);
                if(!isKey(st,w)) continue;
                bool dup=false;
                for(size_t k=0;k<distinct;k++) if(seen[k]==w) { dup=true; break; }
                if(!dup && distinct<64) seen[distinct++]=w;
            }
            if(distinct<3) continue;
            last=i; ++st.groups;
            const uintptr_t addr=uintptr_t(p+i);
            const bool inImage=addr>=st.base && addr<st.base+0xb06d000;
            fprintf(st.out,"group %zu keys %zu %s+0x%llx prot %lx type %lx\n",st.groups,distinct,inImage?"image":"region",
                (unsigned long long)(inImage?addr-st.base:i),prot,type);
            const size_t from=i>=256?i-256:0, to=n<i+1280?n:i+1280;
            for(size_t j=from;j<to;j+=16) {
                fprintf(st.out,"%+6lld ",(long long)j-(long long)i);
                for(size_t k=j;k<j+16 && k<to;k++) fprintf(st.out,"%02x",p[k]);
                fputc('\n',st.out);
            }
        }
    } __except(EXCEPTION_EXECUTE_HANDLER) {}
}
DWORD WINAPI memscan(void*) {
    std::vector<uint64_t> keys(sonar::species.begin(),sonar::species.end());
    std::sort(keys.begin(),keys.end());
    FILE* out=nullptr;
    if(_wfopen_s(&out,scanPath.c_str(),L"wb") || !out) { scanBusy=false; return 0; }
    const auto start=GetTickCount64();
    fprintf(out,"player %.1f %.1f %.1f\n",scanAt[0],scanAt[1],scanAt[2]);
    ScanState st{keys.data(),keys.size(),out,uintptr_t(image),0,0};
    MEMORY_BASIC_INFORMATION mbi{};
    size_t regions=0;
    const DWORD rw=PAGE_READONLY|PAGE_READWRITE|PAGE_WRITECOPY|PAGE_EXECUTE_READ|PAGE_EXECUTE_READWRITE;
    for(uintptr_t at=0x10000; at<0x7FFFFFFF0000ull && st.groups<400 && VirtualQuery((void*)at,&mbi,sizeof mbi);
        at=uintptr_t(mbi.BaseAddress)+mbi.RegionSize) {
        if(mbi.State!=MEM_COMMIT || !(mbi.Protect&rw) || (mbi.Protect&PAGE_GUARD) || mbi.RegionSize>(1ull<<31)) continue;
        ++regions;
        scanRegion(st,reinterpret_cast<const unsigned char*>(mbi.BaseAddress),mbi.RegionSize,mbi.Protect,mbi.Type);
    }
    fprintf(out,"end regions %zu hits %zu groups %zu ms %llu\n",regions,st.hits,st.groups,(unsigned long long)(GetTickCount64()-start));
    fclose(out);
    vhLog("Trip memscan: %zu groups, %zu key hits, %zu regions at %.0f %.0f",st.groups,st.hits,regions,scanAt[0],scanAt[1]);
    scanBusy=false;
    return 0;
}
// Species research: for the first fish spawns of a run, log the call stack as image RVAs and
// dump 4 KB of code around each image frame (codedump.txt), to find the species picker.
std::wstring codePath;
unsigned stacksLogged;
void dumpCode(FILE* f,uintptr_t a,uintptr_t base) {
    __try {
        for(uintptr_t j=a-2048;j<a+2048;j+=32) {
            fprintf(f,"%llx ",(unsigned long long)(j-base));
            for(uintptr_t q=j;q<j+32;q++) fprintf(f,"%02x",*reinterpret_cast<const unsigned char*>(q));
            fputc('\n',f);
        }
    } __except(EXCEPTION_EXECUTE_HANDLER) { fprintf(f,"unreadable\n"); }
}
void traceSpawn(const snap::Spawn& e) {
    if(stacksLogged>=3) return;
    ++stacksLogged;
    const auto base=uintptr_t(image);
    std::string text="Trip spawn stack";
    FILE* f=nullptr;
    if(stacksLogged==1) _wfopen_s(&f,codePath.c_str(),L"wb");
    for(unsigned k=0;k<e.depth;k++) {
        const auto a=uintptr_t(e.frames[k]);
        char b[40];
        if(a>=base && a<base+0xb06d000) {
            snprintf(b,sizeof b," +0x%llx",(unsigned long long)(a-base));
            if(f) {
                fprintf(f,"frame %u rva 0x%llx\n",k,(unsigned long long)(a-base));
                dumpCode(f,a,base);
            }
        } else snprintf(b,sizeof b," ext:%llx",(unsigned long long)a);
        text+=b;
    }
    if(f) fclose(f);
    vhLog("%s",text.c_str());
}
// Species research, armed by a private lookup.on beside the Club: hook the engine's model
// registry lookup (key -> archetype, 0x1400BF810, 293 callers) and record, per distinct call
// chain, how often a fish key went through it. The ambient fish spawner is one of those chains.
// Records are written to lookup-stacks.txt every 10 s. The game function always runs unchanged.
namespace lookup {
constexpr uintptr_t rva=0xbf810;
constexpr unsigned char prologue[16]={0x56,0x57,0x55,0x53,0x48,0x85,0xc9,0x74,0x4b,0x44,0x8b,0x15,0xb4,0x64,0x61,0x07};
using Fn=void*(*)(uint64_t,void*,uint64_t);
Fn orig;
struct Rec { uint64_t sig, model; void* frames[14]; uint16_t depth; std::atomic<uint32_t> count; };
Rec recs[512];
std::atomic<uint32_t> used{0}, dropped{0}, budget{0};
std::atomic<uint64_t> second{0};
SRWLOCK lock=SRWLOCK_INIT;
void record(uint64_t key) {
    // At most 400 stack captures a second.
    const uint64_t s=GetTickCount64()/1000;
    if(second.exchange(s)!=s) budget=0;
    if(budget.fetch_add(1)>=400) return;
    void* f[15];
    const uint16_t d=RtlCaptureStackBackTrace(2,15,f,nullptr);
    uint64_t sig=key*0x9E3779B97F4A7C15ull;
    for(unsigned i=0;i<d && i<14;i++) sig=(sig^uint64_t(f[i]))*0x100000001B3ull;
    AcquireSRWLockExclusive(&lock);
    const uint32_t n=used.load();
    for(uint32_t i=0;i<n;i++) if(recs[i].sig==sig) { recs[i].count++; ReleaseSRWLockExclusive(&lock); return; }
    if(n<512) {
        auto& r=recs[n]; r.sig=sig; r.model=key; r.depth=d<14?d:14;
        for(unsigned i=0;i<r.depth;i++) r.frames[i]=f[i];
        r.count=1; used=n+1;
    } else dropped++;
    ReleaseSRWLockExclusive(&lock);
}
void* hook(uint64_t key,void* out,uint64_t flags) {
    if(snap::fishModels.count(key)) record(key);
    return orig(key,out,flags);
}
std::wstring path;
uint64_t nextDump;
void dump(uint64_t now) {
    if(!orig || now<nextDump) return;
    nextDump=now+10000;
    const auto base=uintptr_t(image);
    std::string text;
    AcquireSRWLockShared(&lock);
    for(uint32_t i=0;i<used.load();i++) {
        const auto& r=recs[i];
        char b[64];
        snprintf(b,sizeof b,"%u %016llX",r.count.load(),(unsigned long long)r.model);
        text+=b;
        for(unsigned k=0;k<r.depth;k++) {
            const auto a=uintptr_t(r.frames[k]);
            if(a>=base && a<base+0xb06d000) snprintf(b,sizeof b," +%llx",(unsigned long long)(a-base));
            else snprintf(b,sizeof b," x");
            text+=b;
        }
        text+="\n";
    }
    ReleaseSRWLockShared(&lock);
    char tail[64]; snprintf(tail,sizeof tail,"dropped %u\n",dropped.load()); text+=tail;
    write(path,text.c_str());
}
void start(const std::wstring& dir) {
    if(GetFileAttributesW((dir+L"lookup.on").c_str())==INVALID_FILE_ATTRIBUTES || snap::fishModels.empty()) return;
    auto target=reinterpret_cast<unsigned char*>(uintptr_t(image)+rva);
    if(std::memcmp(target,prologue,sizeof prologue)) { vhLog("Trip lookup probe: prologue mismatch"); return; }
    path=dir+L"lookup-stacks.txt";
    if(MH_CreateHook(target,reinterpret_cast<void*>(&hook),reinterpret_cast<void**>(&orig))!=MH_OK
       || MH_QueueEnableHook(target)!=MH_OK) { orig=nullptr; vhLog("Trip lookup probe: hook failed"); return; }
    vhLog("Trip lookup probe on");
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
        traceSpawn(e);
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
    lookup::dump(now);
    if(fault || now<next) return;
    next=now+50;   // 20 Hz: the readout follows a 12 s struggle cycle and 0.5 s tension releases
    Row r;
    if(!sample(r)) { vhLog("Trip fight readout stopped: fault"); fault=true; return; }
    // Species research: with a private trace-find.txt (fish model ids) beside the Club, start
    // ViceHook's "trace find" once, when the first lure goes out, so the bite and spawn natives
    // that touch a fish model are logged to ViceTrace.log. It stays on until exit (6,000 lines).
    // One scan per cast, at most every 2 minutes, 8 s after the lure lands (spawns are running).
    static uint64_t castAt;
    if(r.phase==8 && !castAt) castAt=now;
    if(r.phase!=8) castAt=0;
    if(scanArmed && !scanBusy && castAt && now-castAt>8000 && (!scanLast || now-scanLast>120000)) {
        nativeInit(0x6471F11FF69D8A77ull);
        auto res=nativeCall();
        if(!nativeLastFault() && res && res[0]) {
            nativeInit(0x6C660BB25792A0F9ull); nativePush64(res[0]); nativePush64(res[1]); nativePush64(1);
            if(auto c=nativeCall(); c && !nativeLastFault()) std::memcpy(scanAt,c,sizeof scanAt);
        }
        scanLast=now; scanBusy=true;
        scanPath=scanDir+L"memscan-"+std::to_wstring(now/1000)+L".txt";
        if(HANDLE h=CreateThread(nullptr,0,memscan,nullptr,0,nullptr)) CloseHandle(h); else scanBusy=false;
    }
    if(traceArmed && r.phase==8) {
        traceArmed=false;
        vhLog("Trip species trace: %s",::traceFindStart({"@scripts\\Club\\trace-find.txt"}).c_str());
    }
    if(snap::enabled) {
        const uint32_t bits=snap::peakBits.exchange(0);
        if(bits) r.peak=snap::asFloat(bits);
        probe(r,now);
    }
    char line[256];
    snprintf(line,sizeof line,"%llu %llu %d %u %.3f %.4f %.4f %.3f %.3f %.3f %d %d %d\n",tripClose::session,now,
             r.phase,r.rod,r.tension,r.pull,r.f9c,r.line,r.input,r.peak,r.lx,r.ly,r.rt);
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
    traceArmed=GetFileAttributesW((dir+L"trace-find.txt").c_str())!=INVALID_FILE_ATTRIBUTES;
    scanDir=dir;
    scanArmed=GetFileAttributesW((dir+L"memscan.on").c_str())!=INVALID_FILE_ATTRIBUTES;
    spawnPath=dir+L"spawns.txt";
    codePath=dir+L"codedump.txt";
    spawnLog=dir+L"spawn-log.txt";
    snap::fishModels=sonar::species;
    if(auto create=slotOf(snap::createPed); create && !snap::fishModels.empty())
        snap::spawnOn=MH_QueueEnableHook(create->target)==MH_OK;
    vhLog("Trip spawn watch %s, %zu species",snap::spawnOn?"on":"unavailable",snap::fishModels.size());
    lookup::start(dir);
    auto slot=slotOf(snap::tension);
    snap::enabled=slot && MH_QueueEnableHook(slot->target)==MH_OK;
    vhLog("Trip fight readout ready, snap probe %s",snap::enabled?"on":"unavailable");
    scriptRegister(reinterpret_cast<HMODULE>(&__ImageBase),[]{for(;;){tick();scriptWait(0);}});
}
}
