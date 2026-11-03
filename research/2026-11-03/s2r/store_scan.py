#!/usr/bin/env python3
"""store_scan.py <exe> <index.pkl> <disp,disp,…> [min]: functions storing to many of the given
displacements with or without an index register (a struct array's fields), best first."""
import pickle
import sys

import pefile
from capstone import CS_ARCH_X86, CS_MODE_64, Cs
from capstone.x86 import X86_OP_MEM

exe, ixp, offs = sys.argv[1:4]
need = int(sys.argv[4]) if len(sys.argv) > 4 else 3
want = {int(x, 0) for x in offs.split(',')}
ix = pickle.load(open(ixp, 'rb'))
pe = pefile.PE(exe, fast_load=True)
base = pe.OPTIONAL_HEADER.ImageBase
img = pe.get_memory_mapped_image()
md = Cs(CS_ARCH_X86, CS_MODE_64)
md.detail = True
hits = []
for b, e in ix['funcs']:
    if e - b > 60000:
        continue
    got = set()
    for ins in md.disasm(img[b - base:e - base], b):
        if not ins.mnemonic.startswith(('mov', 'vmov')) or not ins.operands:
            continue
        op = ins.operands[0]
        if op.type == X86_OP_MEM and op.mem.disp in want:
            got.add(op.mem.disp)
    if len(got) >= need:
        hits.append((len(got), b, e))
for n, b, e in sorted(hits, reverse=True)[:20]:
    print(n, hex(b), hex(e))
