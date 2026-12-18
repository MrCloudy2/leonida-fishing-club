#include "wallet.inc"
#ifdef CLUB_TRIP
#include "capabilities/trip/sonar.inc"
#include "capabilities/trip/fight.inc"
#endif
void clubTick() {
    static bool started=false;
    static uint64_t session=0, saved=0, retry=0;
    static std::wstring path;
    if(!started) {
        started=true;
        const auto dir=vhDir()+L"\\scripts\\Club\\";
        if(GetFileAttributesW((dir+L"main.lua").c_str())==INVALID_FILE_ATTRIBUTES) return;
        if(getGameVersion()!=1794606036) {vhLog("Fishing Club: unsupported game build"); return;}
        FILETIME made{},end{},kernel{},user{};
        session=GetCurrentProcessId();
        if(GetProcessTimes(GetCurrentProcess(),&made,&end,&kernel,&user))
            session^=(uint64_t(made.dwHighDateTime)<<32)|made.dwLowDateTime;
        path=dir+L"landings.txt";
        Slot* targets[]={slotOf(club::modelId),slotOf(club::boneId),slotOf(club::weightId)};
        for(auto s:targets) if(!s) {vhLog("Fishing Club: missing observer"); return;}
        for(auto s:targets) {
            if(MH_QueueEnableHook(s->target)!=MH_OK) {vhLog("Fishing Club: observer unavailable"); return;}
        }
        prompt::start(dir);
#ifdef CLUB_TRIP
        tripClose::start(dir,session);
        sonar::start(dir);
        fight::start(dir);
#endif
        if(MH_ApplyQueued()!=MH_OK) {vhLog("Fishing Club: observer unavailable"); return;}
        clubActive=true;
        vhLog("Club story wallet: %s",rewards::supported()?"supported":"disabled");
        vhLog("Fishing Club: automatic landings ready");
    }
    if(!clubActive || GetTickCount64()<retry) return;
    rewards::tick(session);
    std::array<club::Landing,32> copy;
    uint64_t seq;
    {
        std::lock_guard<std::mutex> lock(fishLock);
        seq=fish.sequence;
        if(seq!=saved) copy=fish.recent;
    }
    prompt::flush(seq);
    if(seq==saved) return;
    const auto temp=path+L".tmp";
    bool ok=false;
    FILE* f=nullptr;
    if(_wfopen_s(&f,temp.c_str(),L"wb")==0) {
        bool written=fprintf(f,"%llu\n",session)>0;
        for(uint64_t i=seq>copy.size()?seq-copy.size():0;i<seq;i++) {
            const auto& row=copy[i%copy.size()];
            written &= fprintf(f,"%llu %016llX %.9g %u\n",row.seq,row.model,double(row.lb),row.tag)>0;
        }
        ok=fclose(f)==0 && written && MoveFileExW(temp.c_str(),path.c_str(),MOVEFILE_REPLACE_EXISTING);
    }
    if(ok) {
        saved=seq;
#ifdef CLUB_TRIP
        tripClose::sequence=seq;
#endif
        const auto& last=copy[(seq-1)%copy.size()];
        vhLog("Fishing Club: #%llu model %016llX %.6f lb",seq,last.model,double(last.lb));
    } else {
        vhLog("Fishing Club: retrying landing journal write");
        retry=GetTickCount64()+1000;
    }
}
