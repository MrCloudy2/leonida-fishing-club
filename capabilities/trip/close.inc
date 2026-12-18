// Disposable E01-style animation skip. No item or wallet writes. Only the script
// fiber reads an acknowledgement, after Lua has read back its practice keep.
extern "C" std::atomic<uint64_t> tripBackUntil;
extern "C" void scriptRegister(HMODULE,void(*)());
extern "C" void scriptWait(DWORD);
extern "C" IMAGE_DOS_HEADER __ImageBase;
extern "C" void nativeInit(uint64_t);
extern "C" void nativePush64(uint64_t);
extern "C" uint64_t* nativeCall();
namespace tripClose {
constexpr uint64_t create=0x80354D9FD1E3C19Full, screen=0x17C0A88F751A05B8ull,
    flag=0x0F456975F69039B3ull, clear=0x834CDF67555CB075ull;
std::atomic<bool> enabled{false};
std::atomic<uint64_t> sequence{0};
uint64_t session, ped[2], opened, until, nextRead, handled;
bool finish;
std::wstring path;
bool owns(uint64_t id) { return enabled && (id==create || id==screen || id==flag); }

// The fishing script and tick run on the script thread. A normal release always passes.
void observe(NativeContext* c,Slot* s) {
    auto a=c->args;
    if(a && s->id==flag && c->argc>=4 && a[0]==ped[0] && a[1]==ped[1]
        && uint32_t(a[2])==32 && uint32_t(a[3])==1 && GetTickCount64()<until) {
        finish=true;
        tripBackUntil=until=0;
        return;
    }
    if(a && s->id==create && c->argc>=5 && uint32_t(a[0])==0x7FBDC842) {
        ped[0]=a[3]; ped[1]=a[4];
        opened=GetTickCount64();
        finish=false;
        tripBackUntil=until=0;
    }
    if(a && s->id==screen && c->argc && uint32_t(a[0])==0) opened=0;
    s->orig(c);
}
void tick() {
    const auto now=GetTickCount64();
    if(finish) {
        finish=false;
        nativeInit(clear);
        for(auto v:{ped[0],ped[1],uint64_t(0),uint64_t(0)}) nativePush64(v);
        nativeCall();
        vhLog("Trip: ended practice hold, fault %d",nativeLastFault());
    }
    if(!opened || now-opened>90000 || now<nextRead || !sequence || handled==sequence) return;
    nextRead=now+100;
    FILE* f=nullptr;
    if(_wfopen_s(&f,path.c_str(),L"rb") || !f) return;
    unsigned long long run=0,id=0,stamp=0;
    int count=fscanf_s(f,"%llu %llu %llu",&run,&id,&stamp);
    fclose(f);
    if(count!=3 || run!=session || id!=sequence || stamp<opened || stamp>now || now-stamp>500) return;
    handled=id;
    if(padButtonsRaw()&0x2000) return;
    until=now+500;
    tripBackUntil=now+150;
    vhLog("Trip: closing confirmed practice landing %llu",id);
}
void start(const std::wstring& dir,uint64_t run) {
    if(GetFileAttributesW((dir+L"trip.on").c_str())==INVALID_FILE_ATTRIBUTES) return;
    for(auto id:{create,screen,flag}) {
        auto slot=slotOf(id);
        if(!slot || MH_QueueEnableHook(slot->target)!=MH_OK) return;
    }
    session=run;
    path=dir+L"trip-close.txt";
    enabled=true;
    scriptRegister(reinterpret_cast<HMODULE>(&__ImageBase),[]{for(;;){tick();scriptWait(0);}});
    vhLog("Trip: practice animation skip ready");
}
}
