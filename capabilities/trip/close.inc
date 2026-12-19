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
uint64_t session, generation, lastLanding;
struct Screen {
    uint64_t landing, ped[2], opened, deadline, nextRead, sent, until;
    bool armed, finish, skipped;
    // LOOP2: 0 Store (club keep), 4 Poach (black market keep, own label), 1 nothing to keep: no
    // prompt at all. 2 and 3 are the earlier two-button modes (X only, A only), kept readable.
    unsigned locked;
    uint32_t label;
    char request[192];
};
Screen active{};
std::wstring path,offerPath,inputPath;
uint64_t storePrompt, promptGeneration;
uint64_t call(uint64_t id,std::initializer_list<uint64_t> args) {
    nativeInit(id);
    for(auto v:args) nativePush64(v);
    auto result=nativeCall();
    return result && !nativeLastFault()?result[0]:0;
}
void removeStore() {
    if(!storePrompt) return;
    call(0x00F6E2618E1D85F7ull,{storePrompt});
    storePrompt=0;
}

// Observers only disarm. The script fiber removes the old native prompt, even
// if a second screen was created before that fiber got a turn.
void cancel() {
    tripBackUntil=0;
    active={};
}
bool current(uint64_t now) {
    return active.landing && active.landing==sequence.load() &&
        now-active.opened<90000 && (!active.deadline || now<active.deadline);
}
bool owns(uint64_t id) { return enabled && (id==create || id==screen || id==flag); }

void observe(NativeContext* c,Slot* s) {
    auto a=c->args;
    if(s->id==flag) snap::flag(a,c->argc);
    if(a && s->id==create && c->argc>=5 && uint32_t(a[0])==0x7FBDC842) {
        cancel();
        ++generation;
        const auto id=sequence.load();
        // One binding per journal landing. A reopened screen needs a new landing.
        if(id>lastLanding && (a[3] || a[4])) {
            lastLanding=active.landing=id;
            active.ped[0]=a[3]; active.ped[1]=a[4];
            active.opened=GetTickCount64();
        }
    } else if(a && s->id==screen && c->argc && uint32_t(a[0])==0) {
        cancel();
    } else if(a && s->id==flag && c->argc>=4 && active.landing &&
              uint32_t(a[2])==32 && uint32_t(a[3])==1 &&
              a[0]==active.ped[0] && a[1]==active.ped[1]) {
        const auto now=GetTickCount64();
        if(current(now) && now<active.until && !active.finish && !(padButtonsRaw()&0x2000)) {
            active.finish=true;
            tripBackUntil=0;
            return;
        }
        cancel();
    }
    s->orig(c);
}

void showStore(uint64_t now) {
    FILE* f=nullptr;
    if(_wfopen_s(&f,offerPath.c_str(),L"rb") || !f) return;
    unsigned long long run=0,id=0,end=0,locked=0,label=0;
    int n=fscanf_s(f,"%llu %llu %llu %llu %llu",&run,&id,&end,&locked,&label);
    fclose(f);
    if((n!=4 && n!=5) || run!=session || id!=active.landing || end<=now ||
       end>now+90000 || end+10000<active.opened+90000) return;
    active.deadline=end;
    active.locked=locked<=4?unsigned(locked):1u;
    active.label=label<=0xFFFFFFFFull?uint32_t(label):0u;
    if(active.locked==1) {
        // Nothing the player may keep: leave the game's own screen alone (throw back only).
        active.skipped=true;
        vhLog("Trip: no keep prompt for landing %llu",id);
        return;
    }
    promptGeneration=generation;
    storePrompt=uint32_t(call(create,{0x1837D675,0,0,active.ped[0],active.ped[1],0,0,1,0,0,0}));
    if(!storePrompt) return;
    // Store, or the mod's own Poach text label for an illegal keep (set by Lua via vh.text_label).
    call(0x6377BDA09140EF83ull,{storePrompt,(active.locked==4 && active.label)?active.label:0x487E79D9u});
    call(0x48226A6B6C29437Cull,{storePrompt,0x0176E28B});
    call(0x48226A6B6C29437Cull,{storePrompt,0x82F8D523});
    if(active.locked==1) call(0x5CFF2D77BF7C43F5ull,{storePrompt});
    vhLog("Trip: %s prompt %llu locked %llu",active.locked==4?"Poach":"Store",id,locked);
}

void tick() {
    const auto now=GetTickCount64();
    if(storePrompt && promptGeneration!=generation) removeStore();
    if(!active.landing) { removeStore(); return; }
    const unsigned buttons=padButtonsRaw() & 0x7000;
    if(!current(now) || (buttons&0x2000)) {
        cancel(); removeStore(); return;
    }
    if(active.until) {
        if(now>=active.until) { cancel(); return; }
        if(active.finish) {
            const auto first=active.ped[0], second=active.ped[1];
            cancel();
            call(clear,{first,second,0,0});
            vhLog("Trip: ended practice hold, fault %d",nativeLastFault());
        }
        return;
    }
    if(active.sent) {
        if(now-active.sent>500) { cancel(); removeStore(); return; }
        FILE* f=nullptr;
        if(_wfopen_s(&f,path.c_str(),L"rb") || !f) return;
        char reply[sizeof active.request]{};
        const auto size=fread(reply,1,sizeof reply,f);
        fclose(f);
        // Lua echoes the entire one-shot request only after the ledger commit.
        if(size!=strlen(active.request) || memcmp(reply,active.request,size)) return;
        removeStore();
        if(!current(now)) return;
        tripBackUntil=active.until=now+150;
        vhLog("Trip: closing confirmed practice landing %llu",active.landing);
        return;
    }
    if(!storePrompt && !active.skipped && now>=active.nextRead) {
        active.nextRead=now+100;
        showStore(now);
    }
    if(!storePrompt || active.locked==1) return;
    if(!buttons) { active.armed=true; return; }
    if(!active.armed) return;
    active.armed=false;
    if(buttons!=0x1000 && buttons!=0x4000) return;
    if((buttons==0x1000 && active.locked==2) || (buttons==0x4000 && active.locked==3)) return;
    // One keep per mode: either prompt button stores (club) or poaches (black market).
    const unsigned legal=active.locked==0?1u:active.locked==4?0u:(buttons==0x1000?1u:0u);
    snprintf(active.request,sizeof active.request,"%llu %llu %llu %u %llu %llu %llu\n",
        (unsigned long long)session,(unsigned long long)active.landing,(unsigned long long)now,
        legal,(unsigned long long)generation,
        (unsigned long long)active.ped[0],(unsigned long long)active.ped[1]);
    FILE* f=nullptr;
    if(_wfopen_s(&f,inputPath.c_str(),L"wb") || !f) return;
    const bool written=fputs(active.request,f)>=0;
    if(fclose(f)==0 && written) active.sent=now;
}
void start(const std::wstring& dir,uint64_t run) {
    if(GetFileAttributesW((dir+L"trip.on").c_str())==INVALID_FILE_ATTRIBUTES) return;
    for(auto id:{create,screen,flag}) {
        auto slot=slotOf(id);
        if(!slot || MH_QueueEnableHook(slot->target)!=MH_OK) return;
    }
    session=run;
    offerPath=dir+L"trip-offer.txt";
    inputPath=dir+L"trip-input.txt";
    path=dir+L"trip-close.txt";
    enabled=true;
    scriptRegister(reinterpret_cast<HMODULE>(&__ImageBase),[]{for(;;){tick();scriptWait(0);}});
    vhLog("Trip: practice animation skip ready");
}
}
