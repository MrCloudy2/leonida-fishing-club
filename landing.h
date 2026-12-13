#pragma once
#include <array>
#include <cmath>
#include <cstdint>
#include <cstring>

namespace club {
constexpr uint64_t modelId=0x6DEF2C9A2589560Cull, boneId=0x3893EDB145357016ull, weightId=0x214712413F4F66B0ull;
struct Ref {
    uint64_t a=0,b=0;
    bool operator==(const Ref& x) const { return a==x.a && b==x.b; }
};
struct Landing { uint64_t seq=0, model=0; float lb=0; uint32_t tag=0; };
struct Tracker {
    struct Entry { Ref ref; uint64_t model=0, last=0, bone=0, landed=0; };
    // Associative buckets keep callbacks allocation-free. Both entity cells matter.
    std::array<std::array<Entry,8>,512> cache{};
    std::array<Landing,32> recent{};
    uint64_t sequence=0;
    Entry& lookup(Ref ref, uint64_t now) {
        auto& bucket=cache[((ref.b*0x9E3779B97F4A7C15ull) >> 55)];
        Entry* oldest=&bucket[0];
        for(auto& e:bucket) {
            if(e.ref==ref) return e;
            if(e.last < oldest->last) oldest=&e;
        }
        *oldest=Entry{ref,0,now};
        return *oldest;
    }
    void observe(uint64_t id,const uint64_t* args,int n,uint64_t result,uint64_t now) {
        if(n<2 || !args || !(args[0]|args[1])) return;
        auto& e=lookup({args[0],args[1]},now);
        if(id==modelId && result) {
            if(e.model && result!=e.model) {e.landed=0; e.bone=0;}
            e.model=result;
            e.last=now;
        } else if(id==boneId && n==3 && uint32_t(args[2])==1079470075u) {
            e.bone=now;
        } else if(id==weightId && n==4 && e.bone && now-e.bone<=250 && e.model &&
                  now-e.last<=300000 && (!e.landed || now-e.landed>10000)) {
            float pounds;
            std::memcpy(&pounds,&args[3],sizeof pounds);
            if(!std::isfinite(pounds) || pounds<=0) return;
            e.bone=0;
            e.landed=now;
            ++sequence;
            recent[(sequence-1)%recent.size()]={sequence,e.model,pounds,uint32_t(args[2])};
        }
    }
};
}
