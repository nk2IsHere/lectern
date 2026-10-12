"""xref.py <va>...: find dword references (data) to a VA in the PE image, and push imm refs in the listing."""
import sys, struct
sys.path.insert(0,'/Users/nk2/Desktop/mcsm/research/2026-10-10/visual')
from pe import PE
p=PE('/Users/nk2/Desktop/mcsm/s1/GameApp.exe')
for a in sys.argv[1:]:
    va=int(a,16)
    pat=struct.pack('<I',va)
    for off in p.find_all(pat):
        print(a, 'dword at', hex(p.off2va(off)))
