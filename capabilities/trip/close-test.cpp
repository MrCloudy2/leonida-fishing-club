// Script-thread simulation. No game or SDK required.
#include <cassert>
#include <atomic>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <string>
#include <unordered_set>
using HMODULE=void*;
using DWORD=unsigned;
using IMAGE_DOS_HEADER=int;
struct NativeContext {uint64_t* args; unsigned argc;};
int calls,clears;
struct Slot {uint64_t id; void orig(NativeContext*) { ++calls; } void* target;};
uint64_t clockMs=100;
uint64_t GetTickCount64() {return clockMs;}
int buttons;
int padButtonsRaw() {return buttons;}
int nativeLastFault() {return 0;}
unsigned short RtlCaptureStackBackTrace(unsigned,unsigned,void**,void*) {return 0;}
void vhLog(const char*,...) {}
int GetFileAttributesW(const wchar_t*) {return -1;}
constexpr int INVALID_FILE_ATTRIBUTES=-1,MH_OK=0;
Slot* slotOf(uint64_t) {return nullptr;}
int MH_QueueEnableHook(void*) {return 0;}
std::string ack,offer;
int requests;
int _wfopen_s(FILE** out,const wchar_t* name,const wchar_t* mode) {
    *out=tmpfile(); assert(*out); if(mode[0]==L'w') ++requests;
    fputs((*name==L'o'?offer:ack).c_str(),*out); rewind(*out); return 0;
}
#define fscanf_s fscanf
#include "snap.inc"
#include "close.inc"
std::atomic<uint64_t> tripBackUntil{0};
IMAGE_DOS_HEADER __ImageBase;
void scriptRegister(HMODULE,void(*)()) {}
void scriptWait(DWORD) {}
uint64_t current;
int disabled;
void nativeInit(uint64_t id) {current=id;}
void nativePush64(uint64_t) {}
uint64_t* nativeCall() {static uint64_t value=123;
    if(current==tripClose::clear) ++clears;
    if(current==0x5CFF2D77BF7C43F5ull) ++disabled;
    return &value;}
int main() {
    using namespace tripClose;
    session=7; offerPath=L"offer";
    uint64_t cells[5]{};
    NativeContext ctx{cells,5};
    Slot make{create},release{flag},hide{screen};
    auto open=[&](uint64_t id,uint64_t first=10,uint64_t second=20,int locked=0) {
        sequence=id;
        offer="7 "+std::to_string(id)+" "+std::to_string(clockMs+90000)+" "+std::to_string(locked);
        cells[0]=0x7FBDC842;cells[3]=first;cells[4]=second;
        observe(&ctx,&make);
    };
    auto close=[&] { cells[0]=0;observe(&ctx,&hide); };
    auto passes=[&](uint64_t first=10,uint64_t second=20) {
        const int before=calls;
        cells[0]=first;cells[1]=second;cells[2]=32;cells[3]=1;
        observe(&ctx,&release);
        return calls==before+1;
    };
    auto request=[&](int button=0x1000) {
        int before=requests;
        buttons=button;tick();assert(storePrompt && requests==before);
        buttons=0;tick();buttons=button;tick();tick();
        assert(requests==before+1 && active.sent && !tripBackUntil);
        return std::string(active.request);
    };
    open(2);
    clockMs=600;
    auto stale=request();
    assert(stale=="7 2 600 1 1 10 20\n");
    close();clockMs=610;open(2,11,22);
    clockMs=720;ack="7 2 700";tick();
    assert(!storePrompt && !tripBackUntil && passes(11,22));
    ack=stale;tick();assert(!tripBackUntil && !clears && requests==1);

    // Rebinding without a hide must also retire the old prompt and request.
    open(3);stale=request();open(3);ack=stale;tick();
    assert(!storePrompt && !tripBackUntil && passes());
    open(4);stale=request();close();open(5,11,22);ack=stale;
    auto fresh=request(0x4000);
    for(auto line:{stale,fresh+"extra",std::string("7 5 720 0 4 11 22\n"),
                   std::string("7 5 720 0 6 10 20\n")}) {
        ack=line;tick();assert(!tripBackUntil);
    }
    ack=fresh;tick();assert(tripBackUntil==clockMs+150);
    close();open(5);assert(!tripBackUntil && passes(11,22));tick();assert(!clears);

    open(6);ack=request();buttons=0x2000;tick();
    buttons=0;tick();assert(!tripBackUntil && passes());
    open(7);ack=request();clockMs+=501;tick();assert(!tripBackUntil && passes());
    open(8);ack=request();sequence=9;tick();assert(!tripBackUntil && passes());
    open(9);ack=request();assert(passes());tick();assert(!tripBackUntil);
    open(10);ack=request();tick();assert(!passes());close();open(11);tick();assert(!clears);
    open(12);ack=request();tick();clockMs+=151;assert(passes());tick();assert(!clears);

    const int before=requests;
    open(13,10,20,1);
    // LOOP2: nothing to keep means no prompt at all, and no request on either button.
    for(int b:{0,0x1000,0,0x4000,0}) {buttons=b;tick();}
    assert(disabled==0 && requests==before && !storePrompt && active.skipped && !tripBackUntil);
    buttons=0x2000;tick();assert(!storePrompt && passes());

    open(14);ack=request();tick();buttons=0x2000;
    assert(passes() && !tripBackUntil);tick();assert(!clears);
    open(15);ack=request();tick();assert(!passes());clockMs+=151;
    tick();assert(!clears && !tripBackUntil);

    // Only the requested ped's release is intercepted, once.
    open(16);ack=request();clockMs+=100;tick();
    assert(tripBackUntil==clockMs+150 && !storePrompt);
    assert(passes(11,20) && passes(10,22) && !passes());
    tick();tick();assert(clears==1 && !tripBackUntil && passes());

    // LOOP2: a legal-only refusal (no tag, prohibited) still takes X; an off-book refusal takes A.
    {
        open(30,10,20,2);
        const int r0=requests;
        for(int b:{0,0x1000,0}) {buttons=b;tick();}
        assert(requests==r0 && storePrompt && disabled==0);
        buttons=0x4000;tick();assert(requests==r0+1 && std::string(active.request).find(" 0 ")!=std::string::npos);
        buttons=0;close();
        open(31,10,20,3);
        const int r1=requests;
        for(int b:{0,0x4000,0}) {buttons=b;tick();}
        assert(requests==r1 && storePrompt);
        buttons=0x1000;tick();assert(requests==r1+1);
        buttons=0;close();tick();
    }
    // LOOP2 review: Store (0) keeps for the club on either button, Poach (4) for the black market.
    {
        open(32);
        auto store=request(0x4000);
        assert(store.find(" 1 ")!=std::string::npos);
        buttons=0;close();tick();
        open(33,10,20,4);
        offer+=" 3735928559";
        auto poached=request(0x1000);
        assert(poached.find(" 0 ")!=std::string::npos && active.locked==4 && active.label==3735928559u);
        buttons=0;close();tick();
    }
    // Snap probe: the flag call is recorded only while hooked; tension keeps its peak.
    snap::enabled=true;
    assert(passes() && snap::head==0);
    snap::live=true;
    cells[0]=10;cells[1]=20;cells[2]=2;cells[3]=1;
    const int c0=calls;observe(&ctx,&release);assert(calls==c0+1);
    assert(snap::head==1 && snap::ring[0].bit==2 && snap::ring[0].on==1);
    Slot ten{snap::tension};
    float v=0.47f;uint32_t b;std::memcpy(&b,&v,4);
    cells[2]=b;ctx.argc=3;snap::observe(&ctx,&ten);
    v=0.2f;std::memcpy(&b,&v,4);cells[2]=b;snap::observe(&ctx,&ten);
    assert(snap::asFloat(snap::peakBits)==0.47f && snap::asFloat(snap::lastBits)==0.2f && snap::calls==2);
    puts("Close and snap probe simulation passed");
}
