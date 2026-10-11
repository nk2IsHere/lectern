"""Emulate GameApp.exe 0x983230 (static render-target descriptor table, 0x2c-byte records from 0xe1f7c0,
index = eRenderTargetID) and print each record: name, format code, flags and the size floats.
Straight-line code: movss/movq/mov between xmm, [ebp-x] temporaries and globals.
Usage: rttable.py [--arg N] [--flags HEX] [--f46d100 N]"""
import re, struct, sys
sys.path.insert(0, '/Users/nk2/Desktop/mcsm/research/2026-10-10/sp3e2')
sys.argv, argv = sys.argv[:1], sys.argv[1:]
import dis as D
opt = {'--arg': 0, '--flags': 0, '--f46d100': 0}
for k in range(0, len(argv), 2): opt[argv[k]] = int(argv[k + 1], 0)
reg = {'eax': 0, 'ebx': 0, 'ecx': 0, 'edx': 0, 'esi': 0, 'edi': 0}
xmm = {i: bytearray(16) for i in range(8)}
stk = {}; glob = {}
flags = {'zf': 0}
def stkw(o, b):
    for i, x in enumerate(b): stk[o + i] = x
def stkr(o, n): return bytes(stk.get(o + i, 0) for i in range(n))
def exe(v, n): return D.p.b[D.p.va2off(v): D.p.va2off(v) + n]
def val(x):
    x = x.strip()
    if x in reg: return reg[x]
    if x in ('al', 'cl', 'dl', 'bl'): return reg['e' + x[0] + 'x'] & 0xff
    return int(x, 0) & 0xffffffff
pc_skip = None
for a, ins in D.lines(0x983230):
    if a > 0x984b0f: break
    if pc_skip and a < pc_skip: continue
    pc_skip = None
    if ins.startswith(('push', 'pop', 'sub esp', 'ret', 'int3', 'mov ebp, esp', 'mov esp, ebp')): continue
    if ins.startswith(('movss', 'movq')): ins = ins.replace('[ebp + 0x8]', '[ebp - 0xfff8]')
    m = re.match(r'mov(ss|q) xmm(\d), (?:dword|qword) ptr \[ebp - (0x[0-9a-f]+)\]$', ins)
    if m: n = 4 if m.group(1) == 'ss' else 8; b = bytearray(16); b[:n] = stkr(-int(m.group(3), 16), n); xmm[int(m.group(2))] = b; continue
    m = re.match(r'movss xmm(\d), dword ptr \[(0x[0-9a-f]+)\]$', ins)
    if m: b = bytearray(16); b[:4] = exe(int(m.group(2), 16), 4); xmm[int(m.group(1))] = b; continue
    m = re.match(r'mov(ss|q) (?:dword|qword) ptr \[ebp - (0x[0-9a-f]+)\], xmm(\d)$', ins)
    if m: n = 4 if m.group(1) == 'ss' else 8; stkw(-int(m.group(2), 16), xmm[int(m.group(3))][:n]); continue
    m = re.match(r'mov(ss|q) (?:dword|qword) ptr \[(0x[0-9a-f]+)\], xmm(\d)$', ins)
    if m:
        n = 4 if m.group(1) == 'ss' else 8; g = int(m.group(2), 16)
        for i in range(n): glob[g + i] = xmm[int(m.group(3))][i]
        continue
    m = re.match(r'mov dword ptr \[ebp - (0x[0-9a-f]+)\], (.+)$', ins)
    if m: stkw(-int(m.group(1), 16), struct.pack('<I', val(m.group(2)))); continue
    m = re.match(r'mov dword ptr \[(0x[0-9a-f]+)\], (e\w\w)$', ins)
    if m:
        g = int(m.group(1), 16)
        for i, x in enumerate(struct.pack('<I', reg[m.group(2)])): glob[g + i] = x
        continue
    m = re.match(r'mov (e\w\w), dword ptr \[ebp - (0x[0-9a-f]+)\]$', ins)
    if m: reg[m.group(1)] = struct.unpack('<I', stkr(-int(m.group(2), 16), 4))[0]; continue
    m = re.match(r'mov (e\w\w), dword ptr \[ebp \+ 0x8\]$', ins)
    if m: reg[m.group(1)] = opt['--arg']; continue
    m = re.match(r'mov (e\w\w), dword ptr \[0xdd9060\]$', ins)
    if m: reg[m.group(1)] = opt['--flags']; continue
    m = re.match(r'mov (e\w\w), (0x[0-9a-f]+|\d+|e\w\w)$', ins)
    if m: reg[m.group(1)] = val(m.group(2)); continue
    m = re.match(r'xorps xmm(\d), xmm\1$', ins)
    if m: xmm[int(m.group(1))] = bytearray(16); continue
    m = re.match(r'movaps xmm(\d), xmm(\d)$', ins)
    if m: xmm[int(m.group(1))] = bytearray(xmm[int(m.group(2))]); continue
    m = re.match(r'xor (e\w\w), \1$', ins)
    if m: reg[m.group(1)] = 0; continue
    m = re.match(r'shr (e\w\w), (0x[0-9a-f]+)$', ins)
    if m: reg[m.group(1)] >>= int(m.group(2), 16); continue
    m = re.match(r'and (al|e\w\w), (0x[0-9a-f]+)$', ins)
    if m:
        r = m.group(1) if m.group(1).startswith('e') else 'eax'
        if m.group(1) == 'al': reg['eax'] = (reg['eax'] & ~0xff) | (reg['eax'] & 0xff & int(m.group(2), 16))
        else: reg[r] &= int(m.group(2), 16)
        continue
    m = re.match(r'cmp dword ptr \[ebp \+ 0x8\], ebx$', ins)
    if m: flags['zf'] = int(opt['--arg'] == reg['ebx']); continue
    m = re.match(r'cmp (\w\w), (\w\w)$', ins)
    if m: flags['zf'] = int(val(m.group(1)) == val(m.group(2))); continue
    m = re.match(r'set(e|ne) (\w\w)$', ins)
    if m:
        v = flags['zf'] if m.group(1) == 'e' else 1 - flags['zf']
        r = 'e' + m.group(2)[0] + 'x'; reg[r] = (reg[r] & ~0xff) | v; continue
    m = re.match(r'movzx (e\w\w), (\w\w)$', ins)
    if m: reg[m.group(1)] = val(m.group(2)); continue
    if ins == 'neg edi': flags['cf'] = int(reg['edi'] != 0); reg['edi'] = (-reg['edi']) & 0xffffffff; continue
    if ins == 'sbb edi, edi': reg['edi'] = (-flags['cf']) & 0xffffffff; continue
    m = re.match(r'add (e\w\w), (.+)$', ins)
    if m: reg[m.group(1)] = (reg[m.group(1)] + val(m.group(2))) & 0xffffffff; continue
    m = re.match(r'lea eax, \[8\*eax \+ 0x1\]$', ins)
    if m: reg['eax'] = 8 * reg['eax'] + 1; continue
    if ins.startswith('call 0x46d100'): reg['eax'] = opt['--f46d100']; continue
    if ins.startswith('test eax, eax'): flags['zf'] = int(reg['eax'] == 0); continue
    m = re.match(r'jne (0x[0-9a-f]+)$', ins)
    if m:
        if not flags['zf']: pc_skip = int(m.group(1), 16)
        continue
    m = re.match(r'jmp (0x[0-9a-f]+)$', ins)
    if m: pc_skip = int(m.group(1), 16); continue
    pass
    print('UNHANDLED', hex(a), ins)
def g32(g): return struct.unpack('<I', bytes(glob.get(g + i, 0) for i in range(4)))[0]
def gf(g): return struct.unpack('<f', bytes(glob.get(g + i, 0) for i in range(4)))[0]
BASE = 0xe1f7c0
for k in range(64):
    r = BASE + 0x2c * k
    nm = D.cstr(g32(r))
    if not nm: break
    ints = [g32(r + 4 * i) for i in range(1, 11)]
    fl = [gf(r + 4 * i) for i in range(1, 11)]
    print('%2d %-38s fmt=%d u2=%d | %s' % (k, nm, ints[0], ints[1], ' '.join(
        ('%g' % f if (abs(f) > 1e-6 and abs(f) < 1e6) or i == 0 and False else '0x%x' % v) for i, (f, v) in enumerate(zip(fl[2:], ints[2:])))))
