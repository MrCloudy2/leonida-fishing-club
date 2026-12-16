from pathlib import Path
src=Path('../vicehook/src/trace.cpp').read_text()
def edit(old,new):
    global src
    assert src.count(old)==1,old
    src=src.replace(old,new)
edit('#include "core.h"', '#include "core.h"\n#include "landing.h"')
edit('    bool on = false;', '    std::atomic<bool> on{false};')
edit('void traceEntry(', '#include "observer.inc"\nvoid traceEntry(')
edit('    if (!g_find.empty()) {\n        uint64_t args', '''    if (clubId(s->id) && !s->on.load()) return observeClub(ctx,s);
    if (!g_find.empty()) {
        uint64_t args''')
edit('size_t traced() {','#include "bridge.inc"\nsize_t traced() {')
edit('void traceTick() {','void traceTick() {\n    clubTick();')
edit('if (s->on) MH_QueueDisableHook(s->target), s->on = false;', 'if (s->on) { if (!clubId(s->id) || !clubActive) MH_QueueDisableHook(s->target); s->on = false; }')
edit('if (s->on) { MH_QueueDisableHook(s->target); on.push_back(s); }', 'if (s->on) { if (!clubId(s->id) || !clubActive) MH_QueueDisableHook(s->target); on.push_back(s); }')
Path('trace.cpp').write_text(src)
# Select MinHook's own portable memcpy implementation for clang-cl.
p=Path('../minhook/src/trampoline.c')
Path('trampoline.c').write_text(p.read_text().replace('#ifndef _MSC_VER','#if 1'))
overlay=Path('../vicehook/src/overlay.cpp').read_text()
assert 'GetTickCount64() + kToastMs' in overlay
Path('overlay.cpp').write_text(overlay.replace('GetTickCount64() + kToastMs','GetTickCount64() + (strstr(utf8, " oz | ") ? 15000 : kToastMs)'))
