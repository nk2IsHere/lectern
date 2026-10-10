# RTTI -> vtable finder for GameApp.exe (PE32, MSVC). Prints vtable address and slots for classes matching a regex.
# usage: python3 -I anim_scale_rtti.py <exe> <regex> [nslots]
import sys, struct, re
sys.path.insert(0, __file__.rsplit('/',1)[0])
from pe import PE
exe, rx = sys.argv[1], re.compile(sys.argv[2]); nslots = int(sys.argv[3]) if len(sys.argv)>3 else 24
p = PE(exe); b = p.b
u32 = lambda off: struct.unpack_from('<I', b, off)[0]
# index all dwords in .rdata/.data by value -> list of VAs
idx = {}
for name in ('.rdata', '.data'):
    _, va, vsz, rp, rs = p.sec(name)
    for o in range(rp, rp+rs-3, 4):
        idx.setdefault(u32(o), []).append(p.off2va(o))
for m in re.finditer(rb'\.\?A[VU][^\x00]+', b):
    nm = m.group().decode('latin1')
    if not rx.search(nm): continue
    td = p.off2va(m.start()) - 8
    for colp in idx.get(td, []):
        col = colp - 12
        if u32(p.va2off(col)) != 0: continue
        off = u32(p.va2off(col)+4)
        for vtm1 in idx.get(col, []):
            vt = vtm1 + 4
            slots = [u32(p.va2off(vt)+4*i) for i in range(nslots)]
            print('%s off=%d COL=%#x vtable=%#x' % (nm, off, col, vt))
            print('   ' + ' '.join('%d:%#x' % (i, s) for i, s in enumerate(slots)))
