"""Recover MCSM effect-type indices: effects are 0x5c-byte records from 0xdec378 (Mesh = 0) in GameApp.exe;
the init code stores name (+0) and .fx file (+4) string pointers, directly or via a register.
Reads objdump -M intel text on stdin."""
import re, sys
sys.path.insert(0, '/Users/nk2/Desktop/mcsm/research/2026-10-10/visual')
from pe import PE
p = PE('/Users/nk2/Desktop/mcsm/s1/GameApp.exe')
rd = p.sec('.rdata'); lo = p.imagebase + rd[1]; hi = lo + rd[2]
def cs(v):
    o = p.va2off(v); e = p.b.index(b'\0', o); s = p.b[o:e]
    return s.decode('latin1') if 1 < len(s) < 80 and all(32 <= c < 127 for c in s) else None
BASE, SZ = 0xdec378, 0x5c
regs = {}
eff = {}
for ln in sys.stdin:
    ins = ' '.join(ln.rstrip().split('\t')[-2:])
    m = re.match(r'mov\s+(e[a-d]x|e[sd]i|ebp|ebx), (0x[0-9a-f]+)$', ins)
    if m:
        v = int(m.group(2), 16); regs[m.group(1)] = cs(v) if lo <= v < hi else None; continue
    m = re.match(r'mov\s+dword ptr \[(0x[0-9a-f]+)\], (0x[0-9a-f]+|e[a-d]x|e[sd]i|ebx)$', ins)
    if m:
        a = int(m.group(1), 16)
        src = m.group(2)
        val = (cs(int(src, 16)) if src.startswith('0x') and lo <= int(src, 16) < hi else None) if src.startswith('0x') else regs.get(src)
        if val and BASE <= a < BASE + SZ * 80:
            i, f = divmod(a - BASE, SZ)
            eff.setdefault(i, {})[f] = val
for i in sorted(eff):
    print(i, eff[i].get(0), eff[i].get(4), {k: v for k, v in eff[i].items() if k not in (0, 4)})
