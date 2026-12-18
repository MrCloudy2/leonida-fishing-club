// LOOP1 fight readout. Read-only port of the F02 probe (capabilities/reeling/trial.cpp,
// research/fight-trials.md) onto the trial DLL's script fiber. No setters, hooks or input.
// Rod +0x98 tension (0..1, rod shake above the 0.5 tunable), +0x94 per-burst pull, rod flags
// +0x2C (bit 3 struggle, bit 1 line broken per EasyFishing's comments), line length through
// the task's own getter. Build 1794606036 only, behind the same FNV-1a fingerprints.
VH_API BOOL giveItemCount(Ped ped, uint32_t itemKey, int count);   // trial spawn.cpp (prepare.py)
namespace fight {
using Bytes=const unsigned char*;
Bytes image;
std::wstring output,journal,lurePath;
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
struct Row { int phase=-1; unsigned rod=0; float tension=NAN,pull=NAN,f9c=NAN,line=NAN,input=NAN; };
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
    vhLog("Trip lure grant: %s",giveItemCount(ped,0x4F815757u,1)?"submitted":"refused");
}
void tick() {
    const auto now=GetTickCount64();
    lure(now);
    if(fault || now<next) return;
    next=now+50;   // 20 Hz: the readout follows a 12 s struggle cycle and 0.5 s tension releases
    Row r;
    if(!sample(r)) { vhLog("Trip fight readout stopped: fault"); fault=true; return; }
    char line[192];
    snprintf(line,sizeof line,"%llu %llu %d %u %.3f %.4f %.4f %.3f %.3f\n",tripClose::session,now,
             r.phase,r.rod,r.tension,r.pull,r.f9c,r.line,r.input);
    const bool active=r.phase>=8 && r.phase<=13;
    if(active) lastFight=now;
    if(active || now-lastFight<3000) {
        write(output,line);
        // Bounded private trace for per-species difficulty: about 3 h of hooked play at 10 Hz.
        if(r.phase>=9 && rows<100000 && (rows++&1)==0) {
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
    vhLog("Trip fight readout ready");
    scriptRegister(reinterpret_cast<HMODULE>(&__ImageBase),[]{for(;;){tick();scriptWait(0);}});
}
}
