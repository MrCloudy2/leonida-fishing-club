// Disposable Xbox 1.0.2.1 trial. No VFS, game file changes, text detours or second loader.
// Alert calling conventions and guards from VISE (MIT, see NOTICE.md). The manager's
// count, array and handle were checked against this build's update implementation.
#include "main.h"
#include "page.h"
#include <cstdio>
#include <cstring>

namespace {
using namespace storefront;
HMODULE module;
struct Alerts {
    unsigned char* image{};
    void* owner{};
    bool fault{};
    static constexpr unsigned manager=0x53d54b0, push=0x23598b0, replace=0x2359a50, remove=0x2358900;
    template<size_t N> bool check(unsigned offset,const char (&bytes)[N]) {
        char data[N-1];
        return memRead(image+offset,data,sizeof data) && !memcmp(data,bytes,sizeof data);
    }
    bool bind() {
        size_t size=0;
        image=static_cast<unsigned char*>(getGameImage(&size));
        return getHookVersion()==0x000D00 && getGameVersion()==1794606036 && image && size>manager+8 &&
            check(manager,"\x48\x8b\x05\x41\xf9\xa4\x04\xc3") &&
            check(push,"\x41\x57\x41\x56\x41\x54\x56\x57\x55\x53\x48\x83\xec\x50") &&
            check(replace,"\x48\x83\xec\x28\x4c\x89\x4c\x24\x20\x45\x31\xc9") &&
            check(0x23599f1,"\x41\x8b\x47\x14\x48\x85\xc0\x74\x3e\x4d\x8b\x77\x18\x4d\x39\x26") &&
            check(remove,"\x41\x57\x41\x56\x56\x57\x53\x48\x83\xec\x20");
    }
    void* get() {
        return reinterpret_cast<void*(*)()>(image+manager)();
    }
    bool owns(uint64_t h) {
        struct { uint32_t count; } list{};
        void* first=nullptr;
        uint64_t entry{};
        return !fault && owner && owner==get() &&
            memRead(static_cast<char*>(owner)+20,&list,sizeof list) && list.count==1 &&
            memRead(static_cast<char*>(owner)+24,&first,sizeof first) && first &&
            memRead(first,&entry,sizeof entry) && entry==h;
    }
    uint64_t show(const char* body) {
        if (fault) return 0;
        __try {
            owner=get();
            uint32_t count=0;
            if (!owner || !memRead(static_cast<char*>(owner)+20,&count,sizeof count) || count) return 0;
            // Stock default heading, no title button actions. Supplier owns A/B and D-pad.
            static const uint32_t buttons[6]{};
            using Push=uint64_t(*)(void*,uint32_t,const char*,const void*,uint8_t,uint32_t);
            auto h=reinterpret_cast<Push>(image+push)(owner,0x7f7a6ad6,body,buttons,0,0);
            if (h) logLine("Club page: native alert requested");
            return h;
        } __except(EXCEPTION_EXECUTE_HANDLER) { fault=true; logLine("Club page: push fault"); return 0; }
    }
    bool update(uint64_t h,const char* body) {
        __try {
            using Update=void(*)(void*,uint64_t,uint32_t,const char*);
            reinterpret_cast<Update>(image+replace)(owner,h,0x7f7a6ad6,body);
            return true;
        } __except(EXCEPTION_EXECUTE_HANDLER) { fault=true; logLine("Club page: update fault"); return false; }
    }
    void erase(uint64_t h) {
        __try {
            if (owner && owner==get()) {
                reinterpret_cast<void(*)(void*,uint64_t)>(image+remove)(owner,h);
                logLine("Club page: native alert closed");
            }
        } __except(EXCEPTION_EXECUTE_HANDLER) { fault=true; logLine("Club page: close fault"); }
    }
} alerts;
Page<Alerts> page(alerts);
void message(const char*,const char* json,void*) {
    Frame f;
    if (!json || !decode(json,f)) return;
    bool ok=page.present(f,GetTickCount64());
    if (f.body.empty()) return;
    char answer[160];
    std::snprintf(answer,sizeof answer,"\"%s:%llu:%llu:%s\"",f.id.c_str(),f.generation,f.revision,ok?"ok":"blocked");
    eventEmit("Club.Page.reply.v1",answer);
}
void unload() { page.close(); }
void run() {
    if (alerts.bind() && eventSubscribe(module,"Club.Page.v1",message,nullptr))
        logLine("Club page: native alert bridge ready");
    else logLine("Club page: unsupported host");
    for (;;) { page.tick(GetTickCount64()); scriptWait(0); }
}
}
BOOL APIENTRY DllMain(HMODULE m,DWORD why,LPVOID) {
    if (why==DLL_PROCESS_ATTACH) {
        module=m;
        DisableThreadLibraryCalls(m);
        unloadHandlerRegister(m,unload);
        scriptRegister(m,run);
    } else if (why==DLL_PROCESS_DETACH) scriptUnregister(m);
    return TRUE;
}
