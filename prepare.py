"""Apply the Club changes to pinned ViceHook 0.18.0 in the build directory."""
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
    # The trial lure grant uses upstream giveItem (0.17+ sends any count the game takes).
