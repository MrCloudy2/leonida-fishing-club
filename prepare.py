"""Apply the Club changes to pinned ViceHook 0.13.0 in the build directory."""
from pathlib import Path


def edit(text, old, new, count=1):
    if text.count(old) != count:
        raise ValueError(f"Expected {count} occurrences of {old!r} in pinned source")
    return text.replace(old, new)


src = Path('../vicehook/src')
trace = (src / 'trace.cpp').read_text()
trace = edit(trace, '#include "core.h"', '#include "core.h"\n#include "landing.h"')
trace = edit(trace, 'void traced(', '#include "observer.inc"\nvoid traced(')
# Inside traced(), after save holds and inside nativeWatch's dispatch. Explicit
# console tracing still takes precedence. Upstream now owns the atomic on flag.
trace = edit(trace, '    if (!s->on) return s->orig(ctx);',
             '    if (!s->on && clubActive && clubId(s->id)) return observeClub(ctx, s);\n'
             '    if (!s->on) return s->orig(ctx);')
trace = edit(trace, 'size_t traced() {', '#include "bridge.inc"\nsize_t traced() {')
trace = edit(trace, '    releaseHeldSaves();', '    releaseHeldSaves();\n    clubTick();')
# Both traceStop paths and watchersDrop must leave Club-owned slots enabled.
trace = edit(trace, ') MH_QueueDisableHook(s->target);',
             ' && !(clubActive && clubId(s->id))) MH_QueueDisableHook(s->target);', 3)
Path('trace.cpp').write_text(trace)

# Preserve the upstream delayed start when the overlay is hidden.
overlay = edit((src / 'overlay.cpp').read_text(), 'g_toasts[i].until = now + kToastMs;',
               'g_toasts[i].until = now + (g_toasts[i].text.find(L" oz | ") != std::wstring::npos ? 15000 : kToastMs);')
Path('overlay.cpp').write_text(overlay)

# Select MinHook's own portable memcpy implementation for clang-cl.
trampoline = Path('../minhook/src/trampoline.c').read_text()
Path('trampoline.c').write_text(edit(trampoline, '#ifndef _MSC_VER', '#if 1', 2))

# Private practice build only. A bounded pulse on pad 1 follows a durable keep.
import os
if os.getenv('CLUB_TRIP') == '1':
    inp = (src / 'input.cpp').read_text()
    inp = inp.replace('namespace {', 'extern "C" { std::atomic<uint64_t> tripBackUntil{0}; }\nnamespace {', 1)
    nav = '    if (r == ERROR_SUCCESS && state && blocked(VH_BLOCK_PAD_NAV)) state->Gamepad.wButtons &= ~kPadNav;'
    Path('input.cpp').write_text(edit(inp, nav, nav + '\n    if (r == ERROR_SUCCESS && state && !slot && GetTickCount64() < tripBackUntil.load()) state->Gamepad.wButtons |= XINPUT_GAMEPAD_B;'))
    # Trial only: give an inventory item with an explicit count (Kerosene's vspawn::giveItem block:
    # count, -1, reason "DEFAULT", 1). giveWeapon's mode 2 gives a lure nothing.
    sp = (src / 'spawn.cpp').read_text()
    tail = '    vhLog("%s: gave 0x%08X", what, weaponKey);\n    return TRUE;\n}\n'
    Path('spawn.cpp').write_text(edit(sp, tail, tail + """
VH_API BOOL giveItemCount(Ped ped, uint32_t itemKey, int count) {
    const char* what = "giveItemCount";
    if (!itemKey || count < 1 || count > 99 || !ready(what)) return FALSE;
    uint32_t token = tokenFor(kGiveTask);
    if (!token) return vhLog("%s: no give task type in this script program", what), FALSE;
    uint32_t req[12] = {};
    req[4] = itemKey, req[6] = uint32_t(count), req[7] = 0xFFFFFFFF, req[9] = 0xE4DF46D5, req[10] = 1;
    uint64_t cells[10] = {};
    memcpy(&cells[0], &ped, sizeof(Entity));
    memcpy(&cells[2], req, sizeof(req));
    cells[9] = token;
    nativeInit(kGiveItem);
    for (uint64_t c : cells) nativePush64(c);
    if (!finish(nativeCall()[0], nullptr, what)) return FALSE;
    vhLog("%s: gave %d of 0x%08X", what, count, itemKey);
    return TRUE;
}
"""))
