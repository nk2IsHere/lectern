"""String/immediate xrefs into the S1 GameApp.exe .text listing.
Usage: xref.py str "<exact C string>" ...   -> VA of each string + every listing line that names it
       xref.py imm 0x<hex> ...              -> every listing line containing that hex literal"""
import re, struct, sys
sys.path.insert(0, '/Users/nk2/Desktop/mcsm/research/2026-10-10/visual')
from pe import PE
LST = '/Volumes/external/mcsm-data/research/2026-10-10/anim-translation/full_text.asm'
p = PE('/Users/nk2/Desktop/mcsm/s1/GameApp.exe')
mode, args = sys.argv[1], sys.argv[2:]
targets = {}
if mode == 'str':
    for s in args:
        for off in p.find_all(s.encode() + b'\0'):
            if off > 0 and p.b[off - 1] != 0: continue
            v = p.off2va(off); targets['0x%x' % v] = s
else:
    for a in args: targets[a.lower()] = a
print('# targets', targets)
pat = re.compile('|'.join(re.escape(t) + r'\b' for t in targets))
with open(LST, 'rb') as f:
    for raw in f:
        ln = raw.decode('latin1')
        m = pat.search(ln)
        if m: print(targets[m.group(0)], '|', re.sub(r'\s*<\.text\+0x[0-9a-f]+>', '', ln.strip()).replace('\t', ' '))
