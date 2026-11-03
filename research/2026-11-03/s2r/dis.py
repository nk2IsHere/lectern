#!/usr/bin/env python3
"""dis.py <exe> <addr> [max insns]: disassembles Minecraft2.exe from <addr> to the first ret (leaf
functions have no .pdata entry), with RIP-relative targets and float constants shown."""
import struct
import sys

import pefile
from capstone import CS_ARCH_X86, CS_MODE_64, Cs
from capstone.x86 import X86_OP_MEM, X86_REG_RIP

pe = pefile.PE(sys.argv[1], fast_load=True)
base = pe.OPTIONAL_HEADER.ImageBase
img = pe.get_memory_mapped_image()
a = int(sys.argv[2], 0)
n = int(sys.argv[3]) if len(sys.argv) > 3 else 400
md = Cs(CS_ARCH_X86, CS_MODE_64)
md.detail = True
for i, ins in enumerate(md.disasm(img[a - base:a - base + 16 * n], a)):
    note = ''
    for op in ins.operands:
        if op.type == X86_OP_MEM and op.mem.base == X86_REG_RIP:
            t = ins.address + ins.size + op.mem.disp
            o = t - base
            if 0 <= o < len(img) - 8:
                f = struct.unpack_from('<f', img, o)[0]
                note = ' ; %s = %r (0x%08x)' % (hex(t), f, struct.unpack_from('<I', img, o)[0])
    print('%x: %s %s%s' % (ins.address, ins.mnemonic, ins.op_str, note))
    if ins.mnemonic == 'ret' or i >= n:
        break
