"""Print an address range of the full GameApp.exe .text listing (objdump intel, built by the
anim-translation pass) with .rdata/.data operands annotated: C strings, float/double/int values.
Usage: dis.py <start-hex> <end-hex | +count-insns> [--fn]   (--fn: stop at the first ret followed by int3)
Listing: /Volumes/external/mcsm-data/research/2026-10-10/anim-translation/full_text.asm (+ .idx)."""
import bisect, re, struct, sys
sys.path.insert(0, '/Users/nk2/Desktop/mcsm/research/2026-10-10/visual')
from pe import PE
LST = '/Volumes/external/mcsm-data/research/2026-10-10/anim-translation/full_text.asm'
p = PE('/Users/nk2/Desktop/mcsm/s1/GameApp.exe')
idx = open(LST + '.idx', 'rb').read()
ents = [struct.unpack_from('<IQ', idx, i) for i in range(0, len(idx), 12)]
addrs = [e[0] for e in ents]
def cstr(v):
    o = p.va2off(v)
    if o is None or o >= len(p.b): return None
    e = p.b.find(b'\0', o); s = p.b[o:e]
    return s.decode('latin1') if 1 < len(s) < 100 and all(32 <= c < 127 for c in s) else None
def rd(v, fmt):
    o = p.va2off(v)
    if o is None or o + struct.calcsize(fmt) > len(p.b): return None
    return struct.unpack_from(fmt, p.b, o)[0]
def note(ins):
    out = []
    for m in re.finditer(r'(qword|dword|xmmword|word|byte) ptr \[(0x[0-9a-f]{6,})\]', ins):
        kind, v = m.group(1), int(m.group(2), 16)
        if v < 0xc2c000: continue
        if kind == 'dword':
            f, i = rd(v, '<f'), rd(v, '<I')
            if f is not None: out.append('[%x]=%.9g/0x%x' % (v, f, i))
        elif kind == 'qword':
            d = rd(v, '<d')
            if d is not None: out.append('[%x]=%.12g' % (v, d))
        elif kind == 'xmmword':
            o = p.va2off(v)
            if o is not None: out.append('[%x]=(%s)' % (v, ','.join('%.6g' % x for x in struct.unpack_from('<4f', p.b, o))))
    for m in re.finditer(r'(?:push|, )(0x[0-9a-f]{6,})\b', ins):
        v = int(m.group(1), 16)
        s = cstr(v)
        if s: out.append('"%s"' % s)
    return ('    ; ' + ' '.join(out)) if out else ''
def lines(a0):
    k = max(bisect.bisect_right(addrs, a0) - 1, 0)
    f = open(LST, 'rb'); f.seek(ents[k][1])
    pat = re.compile(r'^\s*([0-9a-f]+):\s*\t(.*)$')
    for raw in f:
        m = pat.match(raw.decode('latin1').rstrip('\n'))
        if not m: continue
        a = int(m.group(1), 16)
        if a < a0: continue
        yield a, re.sub(r'\s*<\.text\+0x[0-9a-f]+>', '', m.group(2)).replace('\t', ' ')
if __name__ == '__main__':
    a0 = int(sys.argv[1], 16); arg = sys.argv[2]; fn = '--fn' in sys.argv
    cnt = int(arg[1:]) if arg.startswith('+') else None
    a1 = int(arg, 16) if cnt is None else 1 << 40
    n = 0; prev_ret = False
    for a, ins in lines(a0):
        if a >= a1: break
        if ins.startswith('int3') and prev_ret and fn: break
        prev_ret = ins.startswith('ret')
        print('%x: %s%s' % (a, ins, note(ins)))
        n += 1
        if cnt and n >= cnt: break
