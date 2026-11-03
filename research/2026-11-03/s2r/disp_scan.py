#!/usr/bin/env python3
"""disp_scan.py <exe> <index.pkl> <disp,disp,…> [min]: functions of Minecraft2.exe whose memory
operands (reads or writes) use at least [min] (default 1) of the given displacements, with the first
few addresses of each (how the scene render data's light lists, +0x1748 and kin, were found)."""
import pickle
import sys

import pefile
from capstone import CS_ARCH_X86, CS_MODE_64, Cs
from capstone.x86 import X86_OP_MEM

exe, ixp = sys.argv[1:3]
want = {int(x, 0) for x in sys.argv[3].split(',')}
need = int(sys.argv[4]) if len(sys.argv) > 4 else 1
ix = pickle.load(open(ixp, 'rb'))
pe = pefile.PE(exe, fast_load=True)
base = pe.OPTIONAL_HEADER.ImageBase
img = pe.get_memory_mapped_image()
md = Cs(CS_ARCH_X86, CS_MODE_64)
md.detail = True
for b, e in ix['funcs']:
    if e - b > 80000:
        continue
    got = {}
    for ins in md.disasm(img[b - base:e - base], b):
        for op in ins.operands:
            if op.type == X86_OP_MEM and op.mem.disp in want:
                got.setdefault(op.mem.disp, []).append(ins.address)
    if len(got) >= need:
        print('0x%x-0x%x' % (b, e), {hex(k): [hex(x) for x in v[:4]] for k, v in got.items()})
