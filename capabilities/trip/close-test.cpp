// Script-thread simulation. No game or SDK required.
#include <cassert>
#include <atomic>
#include <cstdint>
#include <cstdio>
#include <string>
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
    session=7;sequence=2;offerPath=L"offer";offer="7 2 90100 0";buttons=0x1000;
    uint64_t cells[]={0x7FBDC842,0,0,10,20};
    NativeContext ctx{cells,5};
    Slot make{create},release{flag},hide{screen};
    observe(&ctx,&make);
    for(auto line:{"","6 2 100","7 1 100","7 2 99","7 2 5000"}) {
        ack=line;tick();assert(!tripBackUntil);clockMs+=100;
    }
    assert(storePrompt && !requests);
    buttons=0;tick();buttons=0x1000;tick();tick();assert(requests==1);
    clockMs=700;ack="7 2 600";tick();assert(tripBackUntil==850);
    cells[0]=11;cells[1]=20;cells[2]=32;cells[3]=1;
    observe(&ctx,&release);assert(calls==2);
    cells[0]=10;observe(&ctx,&release);assert(calls==2);
    tick();tick();assert(clears==1 && !tripBackUntil);
    observe(&ctx,&release);assert(calls==3);
    cells[0]=0;observe(&ctx,&hide);sequence=3;clockMs=800;
    ack="7 3 800";tick();assert(!tripBackUntil && !storePrompt);
    cells[0]=0x7FBDC842;offer="7 3 90800 1";ack="";buttons=0;
    observe(&ctx,&make);tick();assert(storePrompt && disabled==1);
    buttons=0x2000;tick();assert(!storePrompt && requests==1);
}
