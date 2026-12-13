"""Feed actual recorded VM arguments through the C++ detector, then the Lua mod."""
import re, subprocess, tempfile
from pathlib import Path
base=Path(__file__).resolve().parent
debug=base.parent/'larp-debug'
trace=next(p for p in (debug/'club-install/parked-probe/ViceTrace.log',debug/'runtime/mods/ViceTrace.log') if p.exists()).read_text()
cases=[]
for part in trace.split('trace on: GET_ENTITY_MODEL')[1:]:
    part=part.split('trace off:')[0]
    models={}
    bones=set()
    for hit in re.finditer(r'thread (\d+)  (\w+)\(entity ([a-f0-9]+):([a-f0-9]+)(.*?)\)(?: -> (\S+))?',part):
        thread,fn,a,b,args,ret=hit.groups()
        key=(thread,a,b)
        if fn=='GET_ENTITY_MODEL': models[key]=ret
        if fn=='GET_ENTITY_BONE_INDEX_BY_NAME' and args==', 1079470075': bones.add(key)
        if fn=='_0x214712413F4F66B0' and key in bones and key in models:
            _,tag,weight=args.split(', ')
            cases.append((a,b,models[key],int(tag),float(weight)))
assert len(cases)>=7
with tempfile.TemporaryDirectory() as d:
    code=['''#include "landing.h"
#include <cstdio>
using namespace club;
int main(){Tracker t;
''']
    for i,(a,b,model,tag,weight) in enumerate(cases,1):
        code.append(f'''{{uint64_t x[]={{0x{a}ull,0x{b}ull,1079470075,0}}; float w={weight}f;
        t.observe(modelId,x,2,{model}ull,{i*30000});
        t.observe(boneId,x,3,22,{i*30000+500});
        x[2]=uint32_t({tag}); std::memcpy(&x[3],&w,4);
        t.observe(weightId,x,4,0,{i*30000+501});
        auto row=t.recent[(t.sequence-1)%32];
        if(row.seq!={i}) return 1;
        printf("%llu %016llX %.9g %u\\n",(unsigned long long)row.seq,(unsigned long long)row.model,double(row.lb),row.tag);}}
        ''')
    code.append('}')
    exe=Path(d)/'simulate'
    subprocess.run(['clang++','-std=c++17','-I',str(base),'-x','c++','-','-o',str(exe)],input=''.join(code),text=True,check=True)
    records=subprocess.check_output([exe],text=True)
    lua=(base/'test.lua').read_text().split('loadClub()\ntick()')[0]
    lua+='loadClub()\nfiles["landings.txt"]=[=[111\n'+records+']=]\ntick()\n'
    lua+='for _,msg in ipairs(notifications) do print(msg) end\nassert(#notifications=='+str(len(cases))+')\n'
    subprocess.run(['lua5.4','-'],cwd=base,input=lua,text=True,check=True)
