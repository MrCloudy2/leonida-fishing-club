#include "page.h"
#include <cassert>
#include <cstdio>
using namespace storefront;
struct Sim {
    bool busy{}, gone{}, fail{};
    int shown{}, updates{}, removed{};
    uint64_t show(const char*) { if(busy) return 0; ++shown; return 42; }
    bool owns(uint64_t h) { return !busy && !gone && h==42; }
    bool update(uint64_t h,const char*) { assert(owns(h)); ++updates; return !fail; }
    void erase(uint64_t h) { assert(h==42); ++removed; }
};
int main(){
    Frame f;
    for (auto s:{"null","{}","\"a:0:1:4:hi\"","\"a:1:1:4:~bad\"","\"a:1x:1:4:hi\"",
                 "\"../x:1:1:4:q\"","\"x:1:1:4:\\n\""}) assert(!decode(s,f));
    assert(decode("\"key_lento:10:1:100:First|Second\"",f) && f.body=="First\nSecond");
    Sim host;
    Page<Sim> p(host);
    host.busy=true;
    assert(!p.present(f,100));
    host.busy=false;
    assert(!p.present(f,99) && p.present(f,102) && p.present(f,103));
    Frame other={"marina","Other",11,1,104};
    assert(!p.present(other,105));
    auto newer=f;
    newer.body="Review"; assert(!p.present(newer,105));
    newer.revision++;
    assert(p.present(newer,105) && !p.present(f,106));
    assert(host.shown==1 && host.updates==1);
    host.busy=true;
    p.tick(110); p.close();
    host.busy=false;
    assert(host.removed==1 && !p.present(newer,112));
    assert(p.present(other,113));
    p.tick(504);
    assert(host.removed==2 && !p.present(other,505));
    f.generation=700; f.sent=700;
    assert(p.present(f,720));
    host.fail=true;
    f.revision++; f.body="new";
    assert(!p.present(f,730) && host.removed==3);
    f.generation=f.sent=800;
    assert(p.present(f,800));
    f.body="";
    assert(!p.present(f,801) && host.removed==4);
    puts("Native page host simulation: wire, ownership, replay, timeout, update failure and close OK");
}
