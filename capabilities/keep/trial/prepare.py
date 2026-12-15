"""E01b trial build preparation. Run from the build's out/ directory, like the root prepare.py.

Applies the root prepare.py unchanged, then writes trial copies of observer.inc and bridge.inc into
out/ (quoted includes resolve beside trace.cpp first) that add the passive keep trial. The shared
files in the repository root are not modified.
"""
import runpy
import sys
from pathlib import Path

here = Path(__file__).resolve().parent
root = here.parent.parent.parent
runpy.run_path(str(root / 'prepare.py'), run_name='__main__')


def edit(text, old, new):
    assert text.count(old) == 1, old
    return text.replace(old, new)


trace = Path('trace.cpp').read_text()
trace = edit(trace, '#include "landing.h"', '#include "landing.h"\n#include "observer.h"')
Path('trace.cpp').write_text(trace)

observer = (root / 'observer.inc').read_text()
observer = edit(observer, 'std::atomic<bool> clubActive{false};\n',
                'std::atomic<bool> clubActive{false};\n#include "adapter.inc"\n')
observer = edit(observer, 'bool clubId(uint64_t id) {\n    return ',
                'bool clubId(uint64_t id) {\n    return ::keeptrial::wants(id) || ')
observer = edit(observer, 'void observeClub(NativeContext* ctx, Slot* s) {\n',
                'void observeClub(NativeContext* ctx, Slot* s) {\n'
                '    if(::keeptrial::wants(s->id)) return keeptrialLive::observe(ctx,s);\n')
Path('observer.inc').write_text(observer)

bridge = (root / 'bridge.inc').read_text()
bridge = edit(bridge, '        prompt::start(dir);\n', '        prompt::start(dir);\n        keeptrialLive::start(dir,session);\n')
bridge = edit(bridge, '    prompt::flush(seq);\n', '    prompt::flush(seq);\n    keeptrialLive::tick(seq);\n')
Path('bridge.inc').write_text(bridge)
sys.stdout.write('prepared E01b trial sources\n')
