"""List string immediates (in code order) in a GameApp.exe file-offset window: recovers the order in
which effect features / effects are registered. Usage: fxreg.py GameApp.exe <startoff> <endoff>"""
import struct, sys
sys.path.insert(0, '/Users/nk2/Desktop/mcsm/research/2026-10-10/visual')
from pe import PE
p = PE(sys.argv[1]); a, b = int(sys.argv[2], 16), int(sys.argv[3], 16)
rd = p.sec('.rdata')
lo, hi = p.imagebase + rd[1], p.imagebase + rd[1] + rd[2]
last = None
i = a
while i < b:
    w = struct.unpack_from('<I', p.b, i)[0]
    if lo <= w < hi:
        o = p.va2off(w)
        e = p.b.find(b'\0', o)
        s = p.b[o:e]
        if 2 <= len(s) < 80 and all(32 <= c < 127 for c in s) and (o == 0 or p.b[o-1] == 0):
            print(hex(i), s.decode()); i += 4; continue
    i += 1
