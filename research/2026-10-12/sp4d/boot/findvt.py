"""findvt.py <ClassNameSubstring>: find vtables whose RTTI type name contains the substring"""
import sys, struct, re
sys.path.insert(0,'/Users/nk2/Desktop/mcsm/research/2026-10-10/visual')
from pe import PE
p=PE('/Users/nk2/Desktop/mcsm/s1/GameApp.exe')
b=p.b
pat=sys.argv[1].encode()
# type descriptors: ".?AV<name>@@"
for m in re.finditer(rb'\.\?AV([A-Za-z0-9_@]*)@@', b):
    if pat not in m.group(1): continue
    td_off=m.start()-8
    td_va=p.off2va(td_off)
    # COL references td at +0xc
    for col_off in p.find_all(struct.pack('<I',td_va)):
        col_va=p.off2va(col_off-0xc)
        if col_va is None: continue
        for ref in p.find_all(struct.pack('<I',col_va)):
            vt=p.off2va(ref+4)
            print(m.group(1).decode(), 'vtable', hex(vt))
