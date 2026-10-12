"""vtable VA -> RTTI class name. usage: python3 -I vtname.py <hex>..."""
import sys, struct
sys.path.insert(0, '/Users/nk2/Desktop/mcsm/research/2026-10-10/visual')
from pe import PE
p = PE('/Users/nk2/Desktop/mcsm/s1/GameApp.exe')
def rd(va):
    o = p.va2off(va)
    return struct.unpack_from('<I', p.b, o)[0] if o is not None else None
def name(vt):
    col = rd(vt - 4)
    if col is None: return None
    td = rd(col + 0xc)
    if td is None: return None
    o = p.va2off(td + 8)
    if o is None: return None
    e = p.b.find(b'\0', o)
    return p.b[o:e].decode('latin1')
if __name__ == '__main__':
    for h in sys.argv[1:]:
        print(h, name(int(h, 16)))
