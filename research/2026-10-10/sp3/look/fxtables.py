"""Find the effect-feature and effect-type name tables in GameApp.exe (pointer arrays to the
'_SUFFIX'/'DEFINE' strings). Usage: fxtables.py GameApp.exe"""
import struct, sys
sys.path.insert(0, '/Users/nk2/Desktop/mcsm/research/2026-10-10/visual')
from pe import PE

p = PE(sys.argv[1])
def cstr(off):
    e = p.b.index(b'\0', off); return p.b[off:e].decode('latin1')
def va_of(s):
    offs = [o for o in p.find_all(s.encode() + b'\0') if p.b[o - 1] == 0]
    return [p.off2va(o) for o in offs]
def refs(va):
    return [o for o in p.find_all(struct.pack('<I', va))]

for probe in sys.argv[2:]:
    for va in va_of(probe):
        for r in refs(va):
            print(probe, hex(va), 'ref at file', hex(r), 'va', hex(p.off2va(r)))
            # dump surrounding pointer table words as strings where possible
            for k in range(-40, 40):
                w = struct.unpack_from('<I', p.b, r + 4 * k)[0]
                o = p.va2off(w) if w > p.imagebase else None
                s = ''
                if o is not None and 0 < o < len(p.b):
                    try:
                        s = cstr(o)
                        if not s.isprintable() or len(s) > 60: s = ''
                    except Exception: s = ''
                print('  %+3d %08x %s' % (k, w, s))
