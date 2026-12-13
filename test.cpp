#include "landing.h"
#include <cassert>
#include <cstdio>
using namespace club;
int main() {
    Tracker t;
    uint64_t fish[]={11,22,1079470075u,0};
    uint64_t weight[]={11,22,2061388351u,0};
    float pounds=6.82703f;
    std::memcpy(&weight[3],&pounds,4);
    t.observe(modelId,fish,2,0xC141C11066A12B8Full,1000);
    for(int i=1;i<=2000;i++){
        uint64_t other[]={222,uint64_t(i)};
        t.observe(modelId,other,2,1234,1001);
    }
    t.observe(weightId,weight,4,0,5000);
    assert(!t.sequence);
    t.observe(boneId,fish,3,23,8000);
    t.observe(weightId,weight,4,0,9000);
    assert(!t.sequence);
    t.observe(boneId,fish,3,23,10000);
    weight[0]++;
    t.observe(weightId,weight,4,0,10001);
    assert(!t.sequence);
    weight[0]--;
    t.observe(weightId,weight,4,0,10002);
    assert(t.sequence==1 && t.recent[0].model==0xC141C11066A12B8Full && t.recent[0].lb==pounds);
    t.observe(boneId,fish,3,23,10003);
    t.observe(weightId,weight,4,0,10004);
    assert(t.sequence==1);
    for(int i=1;i<=60;i++){
        fish[1]=weight[1]=10000+i;
        t.observe(modelId,fish,2,0x55583DCC6F7F4F4Dull,11000+i);
        t.observe(boneId,fish,3,21,12000+i);
        t.observe(weightId,weight,4,0,12000+i);
    }
    assert(t.sequence==61 && t.recent[60%32].seq==61);
    puts("Native replay OK");
}
