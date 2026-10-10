"""Recover the MCSM effect-feature enum: each feature is a 0x28-byte record in a global array,
filled by straight-line code (mov [ebp-0x24], define; mov [ebp-0x20], suffix; movq [rec], xmm0).
Reads objdump -M intel text on stdin; prints index, define, suffix sorted by record address."""
import re, sys, struct
sys.path.insert(0, '/Users/nk2/Desktop/mcsm/research/2026-10-10/visual')
from pe import PE
p = PE('/Users/nk2/Desktop/mcsm/s1/GameApp.exe')
def cstr(va):
    o = p.va2off(va); e = p.b.index(b'\0', o); return p.b[o:e].decode('latin1')
lines = sys.stdin.read().splitlines()
pend = {}
recs = []
for ln in lines:
    m = re.search(r'mov\s+dword ptr \[ebp - (0x24|0x20)\], (0x[0-9a-f]+)$', ln)
    if m:
        pend[m.group(1)] = int(m.group(2), 16); continue
    m = re.search(r'movq\s+qword ptr \[(0x[0-9a-f]+)\], xmm0', ln)
    if m and '0x24' in pend and '0x20' in pend:
        recs.append((int(m.group(1), 16), cstr(pend['0x24']), cstr(pend['0x20'])))
        pend = {}
recs.sort()
base = recs[0][0]
for a, d, s in recs:
    print((a - base) / 0x28, hex(a), d, s)
