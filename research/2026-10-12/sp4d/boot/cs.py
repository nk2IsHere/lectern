"""cs.py <va>... : print C strings at VAs; cs.py -f <text>... : find VAs of strings"""
import sys
sys.path.insert(0,'/Users/nk2/Desktop/mcsm/research/2026-10-10/visual')
from pe import PE
p=PE('/Users/nk2/Desktop/mcsm/s1/GameApp.exe')
if sys.argv[1]=='-f':
    for s in sys.argv[2:]:
        for off in p.find_all(b'\0'+s.encode()+b'\0'):
            print(repr(s), hex(p.off2va(off+1)))
else:
    for a in sys.argv[1:]:
        va=int(a,16); off=p.va2off(va)
        e=p.b.find(b'\0',off,off+400)
        print(a, repr(p.b[off:e].decode('latin1')))
