# List PE32 imports as "IAT-VA<TAB>dll!name" (for naming `call dword ptr [IAT]` in a listing).
# usage: python3 -I imports.py <exe> [regex]
import sys, os, re, struct
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)) + '/../visual')
from pe import PE

p = PE(sys.argv[1]); rx = re.compile(sys.argv[2]) if len(sys.argv) > 2 else None
pe = struct.unpack_from('<I', p.b, 0x3c)[0]
opt = pe + 24
dd = opt + (112 if p.is64 else 96)
imp_rva, imp_sz = struct.unpack_from('<II', p.b, dd + 8)
def cs(off): return p.b[off:p.b.index(b'\0', off)].decode('latin1')
o = p.va2off(p.imagebase + imp_rva)
while True:
    olt, ts, fc, name_rva, iat = struct.unpack_from('<IIIII', p.b, o)
    if not name_rva: break
    dll = cs(p.va2off(p.imagebase + name_rva))
    t = p.va2off(p.imagebase + (olt or iat)); k = 0
    while True:
        e = struct.unpack_from('<Q' if p.is64 else '<I', p.b, t)[0]
        if not e: break
        hi = 1 << (63 if p.is64 else 31)
        nm = '#%d' % (e & 0xffff) if e & hi else cs(p.va2off(p.imagebase + e) + 2)
        line = '%x\t%s!%s' % (p.imagebase + iat + k * (8 if p.is64 else 4), dll, nm)
        if not rx or rx.search(line): print(line)
        t += 8 if p.is64 else 4; k += 1
    o += 20
