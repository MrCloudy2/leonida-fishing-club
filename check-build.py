"""Offline byte checks for the supplied build, using the same guards as both mods."""
import re,struct
from pathlib import Path
src=Path('../mod-dev/research/larp-phone/src/phone_yt/hooks.rs').read_text()
sigs={}
for name,body in re.findall(r'const PROLOGUE_(\w+): \[u8; \d+\] = \[(.*?)\];',src,re.S):
    rva=re.search(r'const RVA_'+name+r': usize = (0x[\da-fA-F_]+);',src)
    if rva:
        sigs[int(rva[1],16)]=bytes(int(x,16) for x in re.findall(r'0x[0-9a-fA-F]{2}',re.sub('//.*','',body)))
for a,s in re.findall(r'\{(0x\w+), \{([^}]+)\}',Path('wallet.inc').read_text()):
    sigs[int(a,16)]=bytes(int(x,16) for x in s.split(','))
assert len(sigs)==16,len(sigs)
for image in [Path('../GTA6.Xbox.v1.0.2.1/game_scarlett_master.exe'),Path('../vodka-test/cache/images/larp-image-b99f876b74d4a77f.dll')]:
    with image.open('rb') as f:
        hdr=f.read(8192)
        pe=struct.unpack_from('<I',hdr,60)[0]
        n,stamp=struct.unpack_from('<HI',hdr,pe+6)
        start=pe+24+struct.unpack_from('<H',hdr,pe+20)[0]
        sections=[struct.unpack_from('<IIII',hdr,start+40*i+8) for i in range(n)]
        print(image.name,stamp,len(sigs),'checks')
        for rva,expected in sigs.items():
            pos=next(p+rva-a for size,a,raw,p in sections if a<=rva<a+raw)
            f.seek(pos)
            assert f.read(len(expected))==expected,hex(rva)
