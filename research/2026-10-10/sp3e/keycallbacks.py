"""List (property key string -> member callback) registrations in a GameApp.exe address range:
pattern `push <key string>` ... `mov dword ptr [ebp - X], <callback in .text>` before the next key.
Usage: keycallbacks.py <full_text.asm> <start-hex> <end-hex>"""
import re, sys
sys.path.insert(0, '/Users/nk2/Desktop/mcsm/research/2026-10-10/visual')
from pe import PE
p = PE('/Users/nk2/Desktop/mcsm/s1/GameApp.exe')
def cs(v):
    o = p.va2off(v)
    if o is None or o >= len(p.b): return None
    e = p.b.find(b'\0', o); s = p.b[o:e]
    return s.decode('latin1') if 1 < len(s) < 80 and all(32 <= c < 127 for c in s) else None
a0, a1 = int(sys.argv[2], 16), int(sys.argv[3], 16)
pat = re.compile(r'^\s*([0-9a-f]+):\s*\t(.*)$')
key = None
with open(sys.argv[1]) as f:
    for line in f:
        m = pat.match(line)
        if not m: continue
        a = int(m.group(1), 16)
        if a < a0: continue
        if a >= a1: break
        ins = re.sub(r'\s*<\.text\+0x[0-9a-f]+>', '', m.group(2)).replace('\t', ' ')
        mm = re.match(r'push (0x[0-9a-f]+)$', ins)
        if mm and cs(int(mm.group(1), 16)) and cs(int(mm.group(1), 16)) != "MethodOptimizedImpl":
            if key: print('%x %-45s (no callback)' % key)
            key = (a, cs(int(mm.group(1), 16))); continue
        mm = re.match(r'mov dword ptr \[e\w\w (?:-|\+) 0x[0-9a-f]+\], (0x[0-9a-f]+)$', ins)
        if mm and key:
            v = int(mm.group(1), 16)
            if 0x401000 <= v < 0xb80000:
                print('%x %-45s %x' % (key[0], key[1], v)); key = None
