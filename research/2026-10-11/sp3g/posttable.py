"""Rebuild S1 GameApp.exe's post-pass table (0x90-byte records at 0xe04bb0, built by 0x66c930) by emulating
its straight-line code, plus the render-state field layout (widths at 0xc38900, layout loop 0x4f64e0,
defaults 0x4f6540.., field setter 0x4f63b0). Prints every pass: effect, input (pass, RT) pairs, outputs,
+0x54, and the non-default render-state fields with their D3D9 meaning (apply code 0x9877cb..).
Usage: posttable.py [--arg N]  (arg of 0x66c930: 0 -> RGBM back buffer id 2, else HDR id 1)"""
import re, struct, sys
sys.path.insert(0, '/Users/nk2/Desktop/mcsm/research/2026-10-10/sp3e2')
argv = sys.argv[1:]; sys.argv = sys.argv[:1]
import dis as D
ARG = int(argv[argv.index('--arg') + 1]) if '--arg' in argv else 0
def rd32(v): return struct.unpack_from('<I', D.p.b, D.p.va2off(v))[0]
MEM = {}
def m32(a): return MEM.get(a, 0)
def w32(a, v): MEM[a] = v & 0xffffffff
# render-state field layout (0x4f64e0 loop): records (word, shift, mask) at 0xdf52b8 + 12*i
widths = [rd32(0xc38900 + 4 * i) for i in range(0x1d)]
word = 0; sh = 0; layout = []
for i, w in enumerate(widths):
    if sh + w > 32: sh = 0; word += 1
    mask = 0xffffffff if w == 32 else ((1 << w) - 1)
    layout.append((word, sh, (mask << sh) & 0xffffffff)); w32(0xdf52b8 + 12 * i, word); w32(0xdf52bc + 12 * i, sh); w32(0xdf52c0 + 12 * i, (mask << sh) & 0xffffffff)
    sh += w
REG = {}
def val(x):
    x = x.strip()
    if x in REG: return REG[x]
    if x in ('al', 'bl', 'cl', 'dl'): return REG.get('e' + x[0] + 'x', 0) & 0xff
    if x in ('ax', 'bx', 'cx', 'dx'): return REG.get('e' + x, 0) & 0xffff
    m = re.match(r'(?:dword ptr )?\[(.+)\]$', x)
    if m: return m32(addr(m.group(1)))
    return int(x, 0) & 0xffffffff
def addr(e):
    tot = 0
    for t in re.findall(r'[+-]?\s*[^+-]+', e.replace(' ', '')):
        sgn = -1 if t.startswith('-') else 1; t = t.lstrip('+-')
        if '*' in t: k, r = t.split('*'); tot += sgn * int(k) * REG[r]
        elif t in REG: tot += sgn * REG[t]
        else: tot += sgn * int(t, 0)
    return tot & 0xffffffff
def run(a0, a1, calls=None, stop_ret=True):
    flags = {'zf': 0}
    skip = None
    for a, ins in D.lines(a0):
        if a >= a1: break
        if skip and a < skip: continue
        skip = None
        ins = ins.strip()
        if ins.startswith(('push', 'pop', 'int3', 'nop', 'lea esp', 'sub esp', 'add esp', 'mov esp', 'mov ebp')): 
            m = re.match(r'push (0x[0-9a-f]+|\d+|e\w\w)$', ins)
            if m: REG.setdefault('_stack', []).append(val(m.group(1)))
            continue
        if ins.startswith('ret'):
            if stop_ret: return
            continue
        m = re.match(r'call (0x[0-9a-f]+)', ins)
        if m:
            f = int(m.group(1), 16)
            if calls and f in calls: calls[f]()
            REG['_stack'] = []
            continue
        m = re.match(r'mov (word|byte) ptr \[(.+)\], (.+)$', ins)
        if m:
            ad = addr(m.group(2)); v = val(m.group(3)); n = 2 if m.group(1) == 'word' else 1
            base = ad & ~3; off = ad & 3
            cur = m32(base); msk = ((1 << (8 * n)) - 1) << (8 * off)
            w32(base, (cur & ~msk) | ((v << (8 * off)) & msk)); continue
        m = re.match(r'mov dword ptr \[(.+)\], (.+)$', ins)
        if m: w32(addr(m.group(1)), val(m.group(2))); continue
        m = re.match(r'mov (e\w\w), (.+)$', ins)
        if m: REG[m.group(1)] = val(m.group(2)); continue
        m = re.match(r'(inc|dec) dword ptr \[(.+)\]$', ins)
        if m: ad = addr(m.group(2)); w32(ad, m32(ad) + (1 if m.group(1) == 'inc' else -1)); continue
        m = re.match(r'(inc|dec) (e\w\w)$', ins)
        if m: REG[m.group(2)] = (REG[m.group(2)] + (1 if m.group(1) == 'inc' else -1)) & 0xffffffff; continue
        m = re.match(r'add dword ptr \[(.+)\], (.+)$', ins)
        if m: ad = addr(m.group(1)); w32(ad, m32(ad) + val(m.group(2))); continue
        m = re.match(r'(add|sub|and|or|xor) (e\w\w), (.+)$', ins)
        if m:
            o, r, v = m.group(1), m.group(2), m.group(3)
            if o == 'xor' and v == r: REG[r] = 0; continue
            x = val(v) if not v.startswith('-') else (-int(v[1:], 0)) & 0xffffffff
            REG[r] = {'add': REG.get(r, 0) + x, 'sub': REG.get(r, 0) - x, 'and': REG.get(r, 0) & x, 'or': REG.get(r, 0) | x, 'xor': REG.get(r, 0) ^ x}[o] & 0xffffffff
            flags['zf'] = int(REG[r] == 0); continue
        m = re.match(r'lea (e\w\w), \[(.+)\]$', ins)
        if m: REG[m.group(1)] = addr(m.group(2)); continue
        m = re.match(r'not (e\w\w)$', ins)
        if m: REG[m.group(1)] ^= 0xffffffff; continue
        m = re.match(r'shl (e\w\w), cl$', ins)
        if m: REG[m.group(1)] = (REG[m.group(1)] << (REG['ecx'] & 31)) & 0xffffffff; continue
        m = re.match(r'test (\w+), (\w+)$', ins)
        if m:
            def v8(r): return REG['e' + r[0] + 'x'] & 0xff if len(r) == 2 else REG[r]
            flags['zf'] = int((v8(m.group(1)) & v8(m.group(2))) == 0); continue
        m = re.match(r'set(ne|e) (\w\w)$', ins)
        if m:
            v = (1 - flags['zf']) if m.group(1) == 'ne' else flags['zf']
            r = 'e' + m.group(2)[0] + 'x'; REG[r] = (REG.get(r, 0) & ~0xff) | v; continue
        m = re.match(r'cmp byte ptr \[ebp - 0x9d\], cl$', ins)
        if m: flags['zf'] = int(int(ARG == 0) == (REG['ecx'] & 0xff)); continue
        m = re.match(r'je (0x[0-9a-f]+)$', ins)
        if m:
            if flags['zf']: skip = int(m.group(1), 16)
            continue
        m = re.match(r'jmp (0x[0-9a-f]+)$', ins)
        if m: skip = int(m.group(1), 16); continue
        if ins.startswith('rep'): continue
        print('UNHANDLED %x %s' % (a, ins))
# defaults (0x4f6540..0x4f6798)
for k in ('eax', 'ebx', 'ecx', 'edx', 'esi', 'edi'): REG[k] = 0
run(0x4f6540, 0x4f679c)
DEF = [m32(0xdf5420), m32(0xdf5424), m32(0xdf5428)]
# pass table: default record from 0x66e420 into every slot
BASE, SZ, N = 0xe04bb0, 0x90, (0xe066b0 - 0xe04bb0) // 0x90
for i in range(N):
    r = BASE + SZ * i
    w32(r, 0x40); w32(r + 0x54, 0xffffffff); w32(r + 0x58, 0); w32(r + 0x5c, 0); w32(r + 0x74, 0)
    for k in range(8): w32(r + 0x04 + 4 * k, 0xffffffff); w32(r + 0x24 + 4 * k, 0xffffffff)
    for k in range(3): w32(r + 0x7c + 4 * k, DEF[k])
    w32(r + 0x88, 0)
def setfield():
    st = REG['_stack']; field, value = st[-1], st[-2]
    wd, shf, msk = layout[field]
    ad = REG['ecx'] + 4 * wd
    w32(ad, (m32(ad) & ~msk) | ((value << shf) & msk))
REG.update(eax=ARG, ebx=0, ecx=0, edx=0, esi=0, edi=0, _stack=[])
REG['ebx'] = int(ARG == 0)   # sete bl (arg == 0)
run(0x66c9b0, 0x66d90f, calls={0x4f63b0: setfield})
def fields(r):
    out = []
    for i, (wd, shf, msk) in enumerate(layout):
        v = (m32(r + 0x7c + 4 * wd) & msk) >> shf; d = (DEF[wd] & msk) >> shf
        if v != d: out.append('f%d=%d' % (i, v))
    return out
# producer resolution (0x66d911..0x66d97a): every input whose pass field is -1 gets 0x66c750(pass, rt) =
# -1 if the RT descriptor's +8 flag ("external", 0x984b10) is set, else the lowest-index other pass that
# writes rt as a colour output (+0x44..) or depth (+0x54).
EXTERNAL = {}
try:
    import subprocess
    for ln in subprocess.run([sys.executable, __file__.replace('posttable.py', 'rttable.py'), '--arg', str(ARG), '--flags', '0xffffffff'],
                             capture_output=True, text=True).stdout.splitlines():
        m = re.match(r'\s*(\d+) \S+\s+fmt=\d+ u2=(\d+)', ln)
        if m: EXTERNAL[int(m.group(1))] = int(m.group(2))
except Exception as e: print('# rttable failed', e)
def producer(cur, rt):
    if EXTERNAL.get(rt, 1): return -1
    for j in range(N):
        if j == cur: continue
        r = BASE + SZ * j
        if m32(r + 0x54) == rt: return j
        for k in range(m32(r + 0x5c)):
            if m32(r + 0x44 + 4 * k) == rt: return j
    return -1
for i in range(N):
    r = BASE + SZ * i
    for k in range(m32(r + 0x58)):
        if m32(r + 4 + 4 * k) == 0xffffffff: w32(r + 4 + 4 * k, producer(i, m32(r + 0x24 + 4 * k)))
EFF = {14: 'GlowPrepare', 15: 'Glow', 17: 'GaussianBlur', 18: 'GaussianBlur_Glow', 20: 'BlurUp', 22: 'PostColor', 0x40: '-'}
for i in range(N):
    r = BASE + SZ * i
    e = m32(r); nin = m32(r + 0x58); nout = m32(r + 0x5c)
    if e == 0x40 and nin == 0 and nout == 0: continue
    ins = ['(%s,%d)' % ('-' if m32(r + 4 + 4 * k) == 0xffffffff else m32(r + 4 + 4 * k), m32(r + 0x24 + 4 * k)) for k in range(nin)]
    outs = [str(m32(r + 0x44 + 4 * k)) for k in range(nout)]
    extra = ' +54=%d +74=%d +78=%x +88=%d +60..70=%s' % (m32(r + 0x54) if m32(r + 0x54) < 0x80000000 else -1, m32(r + 0x74), m32(r + 0x78), m32(r + 0x88),
        ','.join('%g' % struct.unpack('<f', struct.pack('<I', m32(r + 0x60 + 4 * k)))[0] for k in range(5)))
    print('pass %2d eff %2d %-18s in %s -> out %s%s %s' % (i, e, EFF.get(e, ''), ' '.join(ins), ','.join(outs), extra, ' '.join(fields(r))))
print('# defaults', [hex(x) for x in DEF], 'layout', layout)
