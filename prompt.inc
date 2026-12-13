// Optional test-profile probe. Preserve every native result and sample only game UI arguments.
namespace prompt {
struct Probe { uint64_t id; const char* name; bool returns; };
constexpr Probe probes[]={
    {0x6B5F7DA74ACAD48Bull,"bind",false},
    {0x021F8A118EDEA533ull,"visible",false},
    {0xC59CF2DE75F04B2Full,"enabled",false},
    {0xB2EC30A6FF121772ull,"delete",false},
    {0xE2C0533AD878339Eull,"just",true},
    {0xFF799680DE19F1DCull,"pressed",true},
    {0xBF10F9E81F09A0F9ull,"hold",true},
    {0xE224B6D0A7FBE8EFull,"pad_down",true},
    {0x62C7BE19AF06BFDAull,"pad_up",true},
    {0x6A8DA5B50C5DE432ull,"pad_held",true}
};
std::atomic<bool> enabled{false};
const Probe* find(uint64_t id) {
    for(auto& p:probes) if(p.id==id) return &p;
    return nullptr;
}
struct Event { uint64_t ms; const char* name; unsigned a,b,result; };
std::array<Event,8192> ring{};
std::array<Event,1024> seen{};
size_t count=0;
std::mutex lock;
void record(Event e) {
    std::lock_guard<std::mutex> guard(lock);
    auto& prev=seen[(e.a*31u+e.b*17u+unsigned(e.name[0]))%seen.size()];
    if(prev.name==e.name && prev.a==e.a && prev.b==e.b && prev.result==e.result && e.ms-prev.ms<250) return;
    prev=e;
    ring[count++%ring.size()]=e;
}
void observe(NativeContext* ctx,Slot* s) {
    auto p=find(s->id);
    if(!p || !ctx->args || ctx->argc<1 || ctx->argc>2) return s->orig(ctx);
    unsigned a=unsigned(ctx->args[0]),b=ctx->argc==2?unsigned(ctx->args[1]):0;
    s->orig(ctx);
    unsigned result=p->returns && ctx->ret && ctx->retc>0 ? unsigned(ctx->ret[0]&1) : 0;
    record({GetTickCount64(),p->name,a,b,result});
}
std::wstring path;
void start(const std::wstring& dir) {
    if(GetFileAttributesW((dir+L"prompt.on").c_str())==INVALID_FILE_ATTRIBUTES) return;
    path=dir+L"prompt.log";
    int n=0;
    for(auto& p:probes) {
        auto slot=slotOf(p.id);
        if(slot && MH_QueueEnableHook(slot->target)==MH_OK) ++n;
    }
    enabled=n>0;
    vhLog("Club prompt probe: %d observers queued",n);
}
void flush(uint64_t sequence) {
    if(!enabled) return;
    static uint64_t latest=0,until=0,next=0;
    static size_t read=0,bytes=0;
    static std::array<Event,8192> copy;
    const auto now=GetTickCount64();
    if(bytes>=16*1024*1024) return;
    bool changed=latest!=sequence;
    if(changed) { latest=sequence; until=now+60000; }
    if(!changed && (now>=until || now<next)) return;
    next=now+250;
    size_t n=0;
    {
        std::lock_guard<std::mutex> guard(lock);
        if(count-read>ring.size()) read=count-ring.size();
        while(read<count) {
            auto& e=ring[read++%ring.size()];
            if(e.ms+4000>=now) copy[n++]=e;
        }
    }
    if(!n && !changed) return;
    FILE* f=nullptr;
    if(_wfopen_s(&f,path.c_str(),L"ab")) return;
    if(changed) fprintf(f,"%llu landed %llu 0 0\n",now,sequence);
    for(size_t i=0;i<n;++i) {
        auto& e=copy[i];
        int size=fprintf(f,"%llu %s %u %u %u\n",e.ms,e.name,e.a,e.b,e.result);
        if(size>0) bytes+=size;
    }
    fclose(f);
}
}
