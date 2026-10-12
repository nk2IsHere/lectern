"""List every C-string immediate and every call target in an address range of the
S1 GameApp.exe .text listing (strings inline, calls summarised per function start).

usage: python3 -I range_strings.py <lo-hex> <hi-hex> [--calls]
Research aid (SP4 flow trace); reads the exe listing off-repo.
"""
import re, sys
sys.path.insert(0, '/Users/nk2/Desktop/mcsm/research/2026-10-10/visual')
sys.path.insert(0, '/Users/nk2/Desktop/mcsm/research/2026-10-12/sp4')
from pe import PE

LST = '/Volumes/external/mcsm-data/research/2026-10-10/anim-translation/full_text.asm'
p = PE('/Users/nk2/Desktop/mcsm/s1/GameApp.exe')
lo, hi = int(sys.argv[1], 16), int(sys.argv[2], 16)


def cstr(va):
    off = p.va2off(va)
    if off is None or off >= len(p.b):
        return None
    end = p.b.find(b'\0', off, off + 200)
    s = p.b[off:end] if end > off else b''
    if len(s) < 3 or any(c < 32 or c > 126 for c in s):
        return None
    return s.decode('latin1')


import fn as _f  # noqa: E402  (reuses the seek helper)
with open(LST, 'rb') as f:
    _f.seek(f, lo)
    for raw in f:
        ln = raw.decode('latin1')
        m = re.match(r'\s*([0-9a-f]+):\s*(.*)', ln)
        if not m:
            continue
        a = int(m.group(1), 16)
        if a < lo:
            continue
        if a >= hi:
            break
        ins = re.sub(r'\s*<\.text\+0x[0-9a-f]+>', '', m.group(2)).replace('\t', ' ').strip()
        for h in re.findall(r'0x[0-9a-f]{6,8}\b', ins):
            s = cstr(int(h, 16))
            if s:
                print('%x: %s' % (a, s))
