"""Recover MCSM S1 effect-parameter descriptors (buffer members and samplers) from the straight-line
registration function in GameApp.exe (starts 0x663490). Emulates mov/movq into [ebp-x] temporaries and
global stores, then prints each 0x18-byte record: name, type, a, b, offset (floats).
Usage: paramtable.py <full_text.asm> [start-hex] [end-hex]"""
import re, sys
sys.path.insert(0, '/Users/nk2/Desktop/mcsm/research/2026-10-10/visual')
from pe import PE
p = PE('/Users/nk2/Desktop/mcsm/s1/GameApp.exe')
def cs(v):
    o = p.va2off(v)
    if o is None: return None
    e = p.b.find(b'\0', o); s = p.b[o:e]
    return s.decode('latin1') if 1 < len(s) < 80 and all(32 <= c < 127 for c in s) else None
start = int(sys.argv[2], 16) if len(sys.argv) > 2 else 0x663490
end = int(sys.argv[3], 16) if len(sys.argv) > 3 else 0x666000
pat = re.compile(r'^\s*([0-9a-f]+):\s*\t(.*)$')
regs, stk, mem = {}, {}, {}
def val(x):
    x = x.strip()
    if x in regs: return regs[x]
    if re.match(r'^-?0x[0-9a-f]+$|^-?\d+$', x): return int(x, 0) & 0xffffffff
    return None
with open(sys.argv[1]) as f:
    for line in f:
        m = pat.match(line)
        if not m: continue
        a = int(m.group(1), 16)
        if a < start: continue
        if a >= end: break
        ins = re.sub(r'\s*<\.text\+0x[0-9a-f]+>', '', m.group(2)).replace('\t', ' ').strip()
        if ins.startswith('ret'): break
        mm = re.match(r'xor (e\w\w), \1$', ins)
        if mm: regs[mm.group(1)] = 0; continue
        mm = re.match(r'mov (e\w\w), (.+)$', ins)
        if mm: regs[mm.group(1)] = val(mm.group(2)); continue
        mm = re.match(r'mov dword ptr \[ebp - (0x[0-9a-f]+)\], (.+)$', ins)
        if mm: stk[-int(mm.group(1), 16)] = val(mm.group(2)); continue
        mm = re.match(r'movq xmm0, qword ptr \[ebp - (0x[0-9a-f]+)\]$', ins)
        if mm: o = -int(mm.group(1), 16); regs['xmm0'] = (stk.get(o), stk.get(o + 4)); continue
        mm = re.match(r'movq qword ptr \[(0x[0-9a-f]+)\], xmm0$', ins)
        if mm: g = int(mm.group(1), 16); mem[g], mem[g + 4] = regs['xmm0']; continue
        mm = re.match(r'mov dword ptr \[(0x[0-9a-f]+)\], (.+)$', ins)
        if mm: mem[int(mm.group(1), 16)] = val(mm.group(2)); continue
names = sorted(g for g, v in mem.items() if v and cs(v) and (cs(v).startswith(('s', 'Buffer', 'Sampler'))))
for g in names:
    rec = [mem.get(g + 4 * k) for k in range(6)]
    print('%#x %-34s type=%s a=%s b=%s off=%s' % (g, cs(rec[0]), rec[2], rec[3], rec[4],
          rec[5] if rec[5] is None or rec[5] < 0x10000 else hex(rec[5])))
others = sorted(g for g in mem if not any(n <= g < n + 0x18 for n in names))
print('# other stores:', ' '.join('%#x=%s' % (g, mem[g]) for g in others[:400]))
