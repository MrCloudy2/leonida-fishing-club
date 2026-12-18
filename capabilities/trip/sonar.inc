// Sample the existing landing tracker's model observations on a script fiber.
// Seeing a fish in water says nothing about where it first spawned or what will bite.
namespace sonar {
std::wstring output;
std::unordered_set<uint64_t> species;
using Entry=club::Tracker::Entry;
std::array<Entry,16> samples;
size_t count,index;
uint64_t next;
std::string report;
bool fault;
// Every 10 s the snapshot is appended to sonar-log.txt (capped), to map which fish live where.
std::wstring logPath;
uint64_t nextLog;
uint64_t* read(uint64_t id,club::Ref ref,bool coords=false) {
    nativeInit(id);
    nativePush64(ref.a); nativePush64(ref.b);
    if(coords) nativePush64(1);
    auto result=nativeCall();
    if(nativeLastFault()) fault=true;
    return result;
}
void tick() {
    const auto now=GetTickCount64();
    if(fault || now<next) return;
    if(index==0) {
        next=now+1000;
        report=std::to_string(tripClose::session)+" "+std::to_string(now)+"\n";
        // Copy a bounded snapshot. Never invoke a native while holding fishLock.
        auto cache=[] {
            static decltype(fish.cache) snapshot;
            std::lock_guard<std::mutex> lock(fishLock);
            snapshot=fish.cache;
            return &snapshot;
        }();
        count=0;
        for(auto& bucket:*cache) for(auto& e:bucket) {
            if(!e.model || e.landed || now-e.last>30000 || !species.count(e.model)) continue;
            if(count<samples.size()) samples[count++]=e;
        }
    }
    if(index<count) {
        const auto& e=samples[index++];
        if((read(0xD1F0E9882BD42914ull,e.ref)[0]&255) && !fault
           && read(club::modelId,e.ref)[0]==e.model && !fault
           && (read(0x53BB98DC221A3EDAull,e.ref)[0]&255) && !fault) {
            float p[3];
            std::memcpy(p,read(0x6C660BB25792A0F9ull,e.ref,true),sizeof(p));
            if(!fault && std::abs(p[0])<20000 && std::abs(p[1])<20000 && std::abs(p[2])<1000) {
                char line[128];
                snprintf(line,sizeof(line),"%016llX %.2f %.2f %.2f\n",e.model,p[0],p[1],p[2]);
                report+=line;
            }
        }
        if(fault) { vhLog("Trip sonar stopped: native unavailable"); return; }
        if(index<count) { next=now; return; }
    }
    index=0;
    next=now+1000;
    auto tmp=output+L".tmp";
    FILE* f=nullptr;
    if(!_wfopen_s(&f,tmp.c_str(),L"wb") && f) {
        bool ok=fwrite(report.data(),1,report.size(),f)==report.size();
        if(!fclose(f) && ok) MoveFileExW(tmp.c_str(),output.c_str(),MOVEFILE_REPLACE_EXISTING);
    }
    if(now>=nextLog && report.find('\n')+1<report.size()) {
        nextLog=now+10000;
        FILE* l=nullptr;
        if(!_wfopen_s(&l,logPath.c_str(),L"ab") && l) {
            if(_ftelli64(l)<(4ll<<20)) fwrite(report.data(),1,report.size(),l);
            fclose(l);
        }
    }
}
void start(const std::wstring& dir) {
    if(!tripClose::enabled) return;
    FILE* f=nullptr;
    if(_wfopen_s(&f,(dir+L"species.txt").c_str(),L"rb") || !f) return;
    char line[256];
    while(fgets(line,sizeof(line),f)) species.insert(strtoull(line,nullptr,16));
    fclose(f);
    output=dir+L"sonar.txt";
    logPath=dir+L"sonar-log.txt";
    scriptRegister(reinterpret_cast<HMODULE>(&__ImageBase),[]{for(;;){tick();scriptWait(0);}});
}
}
