#include "marker.h"
#include "test_shop.h"
#include <cassert>
#include <cstring>
#include <cstdio>

using m01::Point;
struct Session {
    int generation;
    bool valid() const { return generation > 0; }
    bool operator!=(Session other) const { return generation != other.generation; }
};
struct Stub {
    bool ready = true, live = false, claimed = false, stuck = false;
    int session = 1, result = 42, adds = 0, writes = 0;
    Point point{};
    bool available() { return ready; }
    bool claim() { if (claimed) return false; return claimed = true; }
    void release() { claimed = false; }
    Session player() { return {session}; }
    Point origin(Session) { return {10,20,3}; }
    m01::Look style{};
    int add(Point p, m01::Look look) { style=look; ++adds; point=p; live=result>0; return result; }
    bool exists(int id) { assert(id==42); return live; }
    Point position(int id) { assert(exists(id)); return point; }
    void sprite(int id, m01::Look look) { assert(look==style); assert(exists(id)); ++writes; }
    bool move(int id, Point p) { assert(exists(id)); ++writes; point=p; return true; }
    void remove(int id) { assert(exists(id)); ++writes; live=stuck; }
};
using Probe = m01::Marker<Stub>;
int main() {
    Stub g;
    Probe m(g);
    auto expect = [&](char key, const char* text) { assert(!strcmp(m.command(key), text)); };
    g.ready=false; expect('c',"unavailable");
    g.ready=true; g.session=0; expect('c',"no player"); assert(!g.adds);
    g.session=1;
    g.result=0; expect('c',"creation failed");
    g.result=-1; expect('c',"creation failed"); assert(!g.claimed && !g.writes);
    g.result=42;
    for (int i=1; i<=2; ++i) {
        expect(i==1 ? 'c' : 'b',"created"); expect('c',"already created");
        assert(g.adds==2*i+1 && g.point.x==42 && g.point.y==20);
        Probe reload(g);
        assert(!strcmp(reload.command('c'),"ownership uncertain; restart"));
        expect('m',"moved"); assert(g.point.y==52);
        expect('h',"hidden; removed"); assert(!g.live && g.claimed);
        expect('c',"hidden"); expect('h',"hidden");
        expect('s',"created"); assert(g.live && g.point.y==52);
        assert(g.style==(i==1 ? m01::Look::Objective : m01::Look::StoreBoat));
        expect('s',"already visible");
        expect('d',"removed"); expect('d',"empty"); assert(!g.live && !g.claimed);
    }
    expect('c',"created"); expect('h',"hidden; removed");
    g.result=0; expect('s',"creation failed"); expect('p',"hidden");
    expect('d',"disposed hidden"); assert(!g.live && !g.claimed);
    for (int fault=0; fault<4; ++fault) {
        Stub bad;
        Probe probe(bad);
        probe.command('c');
        if (fault==0) ++bad.session;
        if (fault==1) bad.live=false;
        if (fault==2) ++bad.point.z;
        if (fault==3) bad.stuck=true;
        assert(!strcmp(probe.command('d'),"ownership uncertain; restart"));
        probe.command('h'); probe.command('c'); probe.command('d');
        assert(bad.claimed && bad.adds==1 && bad.writes==1+(fault==3));
    }
    puts("M01 marker lifecycle OK");
    m02test::run();
}
