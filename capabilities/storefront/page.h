#pragma once
#include <charconv>
#include <cstdint>
#include <string>
#include <string_view>

// Club.Page.v1 carries a single JSON string. Deliberately narrow wire alphabet:
// no escapes, markup, paths, prices as commands or callbacks into the ledger.
namespace storefront {
using Text = std::string_view;
using Tick = uint64_t;
constexpr Tick lease = 400;
struct Frame {
    std::string id, body;
    Tick generation{}, revision{}, sent{};
};

inline bool decode(Text wire, Frame& out) {
    if (wire.size()<3 || wire.size()>2048 || wire.front()!='"' || wire.back()!='"') return false;
    wire.remove_prefix(1);
    wire.remove_suffix(1);
    auto end=wire.find(':');
    if (!end || end>32 || wire.find_first_not_of("abcdefghijklmnopqrstuvwxyz_0123456789")!=end) return false;
    out.id=wire.substr(0,end);
    wire.remove_prefix(end+1);
    for (auto dest : {&out.generation,&out.revision,&out.sent}) {
        auto sep=wire.find(':');
        if (!sep || sep>19) return false;
        auto n=std::from_chars(wire.data(),wire.data()+sep,*dest);
        if (n.ec!=std::errc{} || n.ptr!=wire.data()+sep || !*dest) return false;
        wire.remove_prefix(sep+1);
    }
    out.body.clear();
    for (unsigned char c:wire) {
        if (c<32 || c>126 || c=='"' || c=='\\' || c=='~') return false;
        out.body+=c=='|' ? '\n' : char(c);
    }
    return true;
}

// The script-thread host supplies show, update, owns (sole page) and erase.
// An expired or closed generation cannot resurrect a cached quote.
template<class Host> class Page {
    Host& host;
    Frame current{};
    uint64_t handle{};
    Tick retired{};
public:
    explicit Page(Host& h):host(h){}
    void close() {
        if (handle) {
            retired=current.generation;
            host.erase(handle);
            handle=0;
        }
    }
    void tick(Tick now) {
        if (handle && (now<current.sent || now-current.sent>=lease || !host.owns(handle))) close();
    }
    bool present(const Frame& f, Tick now) {
        tick(now);
        if (now<f.sent || now-f.sent>=lease || f.generation<=retired) return false;
        if (handle) {
            if (current.id!=f.id || current.generation!=f.generation ||
                current.revision>f.revision || current.sent>f.sent) return false;
            if (f.body.empty()) { close(); return false; }
            if (current.revision==f.revision && current.body!=f.body) return false;
            if (current.body!=f.body && !host.update(handle,f.body.c_str())) { close(); return false; }
        } else {
            if (f.body.empty()) { retired=f.generation; return false; }
            handle=host.show(f.body.c_str());
            if (!handle) return false;
        }
        current=f;
        if (!host.owns(handle)) { close(); return false; }
        return true;
    }
};
}
