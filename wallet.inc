// Adapted from ACDevkit/Kerosene src/wallet.cpp (see Kerosene-LICENSE).
// Only request a positive credit from the story inventory. No quantity writes.
namespace rewards {
struct Check {unsigned rva; unsigned char bytes[12];};
static constexpr Check checks[]={
    {0x050AB0D0, {0x48, 0x83, 0xEC, 0x28, 0xE8, 0x17, 0x00, 0x00, 0x00, 0x48, 0x85, 0xC0}},
    {0x00129270, {0x48, 0x89, 0xD0, 0x48, 0x85, 0xD2, 0x74, 0x0A, 0x89, 0xCA, 0x48, 0x89}},
    {0x00B7CA10, {0x48, 0x85, 0xC9, 0x74, 0x10, 0xBA, 0x83, 0x70, 0x40, 0x7C, 0x41, 0xB8}},
    {0x011FC930, {0x4D, 0x85, 0xC9, 0x0F, 0x8F, 0xA7, 0x7E, 0xCC, 0x01, 0x8B, 0x05, 0x41}},
};
struct Purse {uint64_t ptr,query; int64_t cash;};
bool supported() {
    __try {
        auto b=gameBase();
        if(!b || getGameVersion()!=1794606036) return false;
        auto nt=(IMAGE_NT_HEADERS64*)(b+((IMAGE_DOS_HEADER*)b)->e_lfanew);
        if(nt->OptionalHeader.SizeOfImage!=0x0B06D000) return false;
        for(auto& c:checks) if(memcmp(b+c.rva,c.bytes,12)) return false;
        return true;
    } __except(EXCEPTION_EXECUTE_HANDLER){return false;}
}
enum class Result {blocked,submitted,uncertain,ready};
Result accessStory(Purse& p,int amount,int expected) {
    __try {
        auto b=gameBase();
        auto player=*(uint8_t**)(b+0x0AB56E38);
        if(!player) return Result::blocked;
        auto handle=*(uint32_t*)(player+0x9C);
        if(!handle) return Result::blocked;
        auto inv=((uint8_t*(*)(uint32_t))(b+checks[0].rva))(handle);
        if(!inv || !((uint32_t(*)(uint32_t,uint64_t))(b+checks[1].rva))(
            *(uint32_t*)(inv+12),*(uint64_t*)(inv+16))) return Result::blocked;
        p.ptr=uint64_t(inv);
        p.query=*(uint64_t*)(inv+0x198);
        p.cash=((int64_t(*)(uint64_t))(b+checks[2].rva))(p.ptr);
        if(!p.query || p.cash<0 || p.cash>20000) return Result::blocked;
        if(!amount) return Result::ready;
        if(p.cash!=expected || amount<1 || amount>20000-p.cash) return Result::blocked;
        auto none=*(uint32_t*)(b+0x0AB3CD80);
        uint32_t tx=none;
        uint8_t flags=0;
        using Credit=void(*)(uint64_t,uint32_t*,uint32_t,int64_t,uint32_t,const uint8_t*);
        ((Credit)(b+checks[3].rva))(p.query,&tx,0x7C407083,amount,0xBC9403C8,&flags);
        return tx==none ? Result::uncertain : Result::submitted;
    } __except(EXCEPTION_EXECUTE_HANDLER){ return Result::uncertain; }
}
void tick(uint64_t session) {
    static const auto dir=vhDir()+L"\\scripts\\Club\\";
    static const bool ok=supported();
    static uint64_t next=0, deadline=0, seen=0;
    static int amount=0,before=0;
    static Purse original{};
    static const char* status=nullptr;
    auto now=GetTickCount64();
    if(now<next) return;
    next=now+250;
    if(deadline){
        Purse current{};
        if(accessStory(current,0,0)!=Result::ready || current.ptr!=original.ptr || current.query!=original.query)
            status="review";
        else if(current.cash==before+amount) status="paid";
        else if(now>=deadline || current.cash!=before) status="review";
        else return;
        deadline=0;
    }
    if(!status){
        FILE* file=nullptr;
        if(_wfopen_s(&file,(dir+L"club.txt").c_str(),L"rb")) return;
        char line[256];
        unsigned long long run=0,id=0,stamp=0;
        int balance=0,value=0,pending=0;
        bool request=fgets(line,sizeof line,file) &&
            sscanf_s(line,"v1 %*s %*d %*d %d",&pending)==1 &&
            fgets(line,sizeof line,file) && fgets(line,sizeof line,file) &&
            sscanf_s(line,"claim %llu %llu %d %d %llu",&run,&id,&value,&balance,&stamp)==5;
        fclose(file);
        if(!request || run!=session || id<=seen) return;
        seen=id;
        before=balance;
        amount=value;
        status="blocked";
        if(ok && now-stamp<5000 && amount>0 && amount<=pending && amount<=20000){
            auto r=accessStory(original,amount,before);
            if(r==Result::submitted){ deadline=now+5000; status=nullptr; return; }
            if(r==Result::uncertain) status="review";
        }
    }
    auto tmp=dir+L"receipt.tmp";
    FILE* file=nullptr;
    if(_wfopen_s(&file,tmp.c_str(),L"wb")) return;
    bool wrote=fprintf(file,"%llu %llu %d %d %s\n",session,seen,amount,before,status)>0;
    if(fclose(file) || !wrote || !MoveFileExW(tmp.c_str(),(dir+L"receipt.txt").c_str(),MOVEFILE_REPLACE_EXISTING|MOVEFILE_WRITE_THROUGH)) return;
    vhLog("Club claim %llu: %s ($%d, initial $%d)",seen,status,amount,before);
    status=nullptr;
}
}
