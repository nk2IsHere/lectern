#!/usr/bin/env python3
"""Cross-reference index and query tool for Minecraft2.exe (S2, x64).

Builds once (capstone over every .pdata function) and then answers:
  build <exe> <index.pkl>
  str <index.pkl> <exe> <substring>     functions referencing strings containing <substring>
  xref <index.pkl> <addr>                instructions referencing <addr> (RIP-relative or call/jmp)
  func <index.pkl> <exe> <addr>          disassemble the function containing <addr>
  rtti <index.pkl> <exe> <substring>     vtables of classes whose RTTI name contains <substring>

Needs `capstone` and `pefile` (pip). Addresses are run-time VAs (image base 0x140000000).
"""
import bisect
import pickle
import struct
import sys

import pefile
from capstone import CS_ARCH_X86, CS_MODE_64, Cs
from capstone.x86 import X86_OP_IMM, X86_OP_MEM, X86_REG_RIP


def load(exe):
    pe = pefile.PE(exe, fast_load=True)
    base = pe.OPTIONAL_HEADER.ImageBase
    img = pe.get_memory_mapped_image()
    return pe, base, img


def funcs_of(pe, base, img):
    pd = next(s for s in pe.sections if s.Name.startswith(b'.pdata'))
    out = []
    off = pd.VirtualAddress
    for i in range(pd.Misc_VirtualSize // 12):
        b, e, u = struct.unpack_from('<III', img, off + 12 * i)
        if b == 0:
            continue
        out.append((base + b, base + e))
    out.sort()
    return out


def build(exe, path):
    pe, base, img = load(exe)
    funcs = funcs_of(pe, base, img)
    md = Cs(CS_ARCH_X86, CS_MODE_64)
    md.detail = True
    refs = {}  # target -> list of insn addrs
    for n, (b, e) in enumerate(funcs):
        code = img[b - base:e - base]
        for ins in md.disasm(code, b):
            for op in ins.operands:
                t = None
                if op.type == X86_OP_MEM and op.mem.base == X86_REG_RIP:
                    t = ins.address + ins.size + op.mem.disp
                elif op.type == X86_OP_IMM and ins.group(1) or (
                        op.type == X86_OP_IMM and ins.mnemonic in ('call', 'jmp')):
                    t = op.imm
                if t is not None and base <= t < base + len(img):
                    refs.setdefault(t, []).append(ins.address)
        if n % 20000 == 0:
            print(n, len(funcs), file=sys.stderr)
    # data pointers in .rdata/.data (vtables, tables): every aligned qword that points into the image
    ptrs = {}
    for s in pe.sections:
        if s.Name.rstrip(b'\0') in (b'.rdata', b'.data'):
            a0 = s.VirtualAddress
            for o in range(0, s.Misc_VirtualSize - 7, 8):
                v = struct.unpack_from('<Q', img, a0 + o)[0]
                if base <= v < base + len(img):
                    ptrs.setdefault(v, []).append(base + a0 + o)
    pickle.dump({'funcs': funcs, 'refs': refs, 'ptrs': ptrs, 'base': base}, open(path, 'wb'))


def func_at(ix, a):
    f = ix['funcs']
    i = bisect.bisect_right(f, (a, 1 << 64)) - 1
    if i >= 0 and f[i][0] <= a < f[i][1]:
        return f[i]
    return None


def find_strings(img, base, sub):
    sub = sub.encode()
    out = []
    i = img.find(sub)
    while i >= 0:
        s = i
        while s > 0 and 32 <= img[s - 1] < 127:
            s -= 1
        e = img.find(b'\0', i)
        out.append((base + s, img[s:e].decode('latin1')))
        i = img.find(sub, i + 1)
    return sorted(set(out))


def disasm(img, base, b, e):
    md = Cs(CS_ARCH_X86, CS_MODE_64)
    md.detail = True
    for ins in md.disasm(img[b - base:e - base], b):
        note = ''
        for op in ins.operands:
            if op.type == X86_OP_MEM and op.mem.base == X86_REG_RIP:
                t = ins.address + ins.size + op.mem.disp
                note = ' ; ' + hex(t) + strnote(img, base, t)
        print(f'{ins.address:x}: {ins.mnemonic} {ins.op_str}{note}')


def strnote(img, base, t):
    o = t - base
    if 0 <= o < len(img) - 4:
        e = img.find(b'\0', o, o + 200)
        s = img[o:e]
        if len(s) >= 4 and all(32 <= c < 127 for c in s):
            return ' "' + s.decode() + '"'
    return ''


def main():
    cmd = sys.argv[1]
    if cmd == 'build':
        build(sys.argv[2], sys.argv[3])
        return
    ix = pickle.load(open(sys.argv[2], 'rb'))
    if cmd == 'xref':
        a = int(sys.argv[3], 16)
        for r in ix['refs'].get(a, []):
            print(hex(r), 'in', [hex(x) for x in (func_at(ix, r) or ())])
        for r in ix['ptrs'].get(a, []):
            print('ptr at', hex(r))
        return
    pe, base, img = load(sys.argv[3])
    if cmd == 'str':
        for a, s in find_strings(img, base, sys.argv[4]):
            fs = sorted({func_at(ix, r) for r in ix['refs'].get(a, []) if func_at(ix, r)})
            print(hex(a), repr(s[:100]), [hex(f[0]) for f in fs],
                  'ptrs' if a in ix['ptrs'] else '')
    elif cmd == 'func':
        f = func_at(ix, int(sys.argv[4], 16))
        print('func', hex(f[0]), hex(f[1]))
        disasm(img, base, *f)
    elif cmd == 'rtti':
        # RTTI TypeDescriptor name at td+0x10; COL references td by RVA at +0x0c; vtable[-1] = COL
        for a, s in find_strings(img, base, sys.argv[4]):
            if not s.startswith('.?A'):
                continue
            td = a - 0x10
            rva = struct.pack('<I', td - base)
            i = img.find(rva)
            while i >= 0:
                col = base + i - 0x0c
                if struct.unpack_from('<I', img, i - 0x0c)[0] == 1:  # COL signature (x64)
                    for p in ix['ptrs'].get(col, []):
                        print(s, 'vtable', hex(p + 8))
                i = img.find(rva, i + 1)


if __name__ == '__main__':
    main()
