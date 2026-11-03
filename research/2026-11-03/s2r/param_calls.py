#!/usr/bin/env python3
"""param_calls.py <exe> <index.pkl> <callee>: every call to <callee> with the value its caller last
stored to [rsp + 0x20] before it (the fifth argument), e.g. the constant-buffer map 0x14018c890,
whose fifth argument is the parameter id (6 BufferLightEnv, 0xf BufferLightEnvData_High)."""
import pickle
import sys

import pefile
from capstone import CS_ARCH_X86, CS_MODE_64, Cs

exe, ixp, callee = sys.argv[1], sys.argv[2], int(sys.argv[3], 0)
ix = pickle.load(open(ixp, 'rb'))
pe = pefile.PE(exe, fast_load=True)
base = pe.OPTIONAL_HEADER.ImageBase
img = pe.get_memory_mapped_image()
md = Cs(CS_ARCH_X86, CS_MODE_64)
for b, e in ix['funcs']:
    if e - b > 80000:
        continue
    window = []
    for ins in md.disasm(img[b - base:e - base], b):
        window = (window + [ins])[-12:]
        if ins.mnemonic == 'call' and ins.op_str == hex(callee):
            args = [w.op_str for w in window if w.mnemonic == 'mov' and 'rsp + 0x20]' in w.op_str]
            print('0x%x in 0x%x: %s' % (ins.address, b, args[-1] if args else '?'))
