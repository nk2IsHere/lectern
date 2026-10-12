"""Dump NUL-separated printable strings in a VA range of S1 GameApp.exe.
usage: python3 -I strs.py <lo-hex> <len-hex>
Research aid (SP4c executor trace)."""
import sys
sys.path.insert(0, '/Users/nk2/Desktop/mcsm/research/2026-10-10/visual')
from pe import PE
p = PE('/Users/nk2/Desktop/mcsm/s1/GameApp.exe')
lo, n = int(sys.argv[1], 16), int(sys.argv[2], 16)
off = p.va2off(lo)
seg = p.b[off:off + n]
i = 0
while i < len(seg):
    j = seg.find(b'\0', i)
    if j < 0:
        j = len(seg)
    s = seg[i:j]
    if len(s) >= 2 and all(32 <= c < 127 for c in s):
        print('%#x %s' % (lo + i, s.decode()))
    i = j + 1
