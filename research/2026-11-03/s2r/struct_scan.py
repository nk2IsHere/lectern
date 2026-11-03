#!/usr/bin/env python3
"""struct_scan.py <exe> <index.pkl> <offsets> [min hits]: the functions of Minecraft2.exe that
store to many of the given byte offsets off one base register (a constant-buffer struct's
layout as a signature, e.g. BufferCamera's members at 4 × their scalar offsets), best first.
<offsets> is a comma list of hex or decimal byte offsets. Needs capstone and pefile."""
import pickle
import sys

import pefile
from capstone import CS_ARCH_X86, CS_MODE_64, Cs
from capstone.x86 import X86_OP_MEM

exe, ix_path, offs = sys.argv[1:4]
need = int(sys.argv[4]) if len(sys.argv) > 4 else 4
want = {int(x, 0) for x in offs.split(',')}
ix = pickle.load(open(ix_path, 'rb'))
pe = pefile.PE(exe, fast_load=True)
base = pe.OPTIONAL_HEADER.ImageBase
img = pe.get_memory_mapped_image()
md = Cs(CS_ARCH_X86, CS_MODE_64)
md.detail = True
STORE = ('mov', 'movss', 'movsd', 'movups', 'movaps', 'movdqu', 'movdqa', 'movq', 'movd', 'vmovss', 'vmovups',
         'vmovaps', 'movlps', 'movhps')
hits = []
for b, e in ix['funcs']:
    if e - b > 40000:
        continue
    per = {}
    for ins in md.disasm(img[b - base:e - base], b):
        if ins.mnemonic not in STORE or not ins.operands:
            continue
        op = ins.operands[0]
        if op.type != X86_OP_MEM or op.mem.index != 0:
            continue
        if op.mem.disp in want:
            per.setdefault(op.mem.base, set()).add(op.mem.disp)
    best = max((len(v) for v in per.values()), default=0)
    if best >= need:
        hits.append((best, b, e))
for n, b, e in sorted(hits, reverse=True)[:30]:
    print('%d of %d  0x%x-0x%x' % (n, len(want), b, e))
