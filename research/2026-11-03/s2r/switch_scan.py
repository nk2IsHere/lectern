#!/usr/bin/env python3
"""switch_scan.py <exe> <index.pkl>: functions with a byte-indexed jump table (movzx from memory, cmp
with a case count, indirect jmp) and many scalar float ops: candidates for a bytecode interpreter."""
import pickle
import sys

import pefile
from capstone import CS_ARCH_X86, CS_MODE_64, Cs

pe = pefile.PE(sys.argv[1], fast_load=True)
base = pe.OPTIONAL_HEADER.ImageBase
img = pe.get_memory_mapped_image()
ix = pickle.load(open(sys.argv[2], 'rb'))
md = Cs(CS_ARCH_X86, CS_MODE_64)
out = []
for b, e in ix['funcs']:
    if e - b > 60000:
        continue
    ins = list(md.disasm(img[b - base:e - base], b))
    fl = sum(1 for i in ins if i.mnemonic in ('mulss', 'addss', 'subss', 'divss', 'sqrtss', 'minss', 'maxss'))
    jt = 0
    cases = 0
    for k, i in enumerate(ins):
        if i.mnemonic == 'jmp' and i.op_str in ('rax', 'rcx', 'rdx', 'r8', 'r9', 'r10', 'r11'):
            back = ins[max(0, k - 12):k]
            if any(x.mnemonic == 'movzx' and 'byte ptr' in x.op_str for x in back):
                for x in back:
                    if x.mnemonic == 'cmp' and x.op_str.split(', ')[-1].startswith('0x'):
                        cases = max(cases, int(x.op_str.split(', ')[-1], 16))
                jt += 1
    if jt and fl > 20 and cases >= 20:
        out.append((fl, cases, b, e))
for fl, cases, b, e in sorted(out, reverse=True)[:30]:
    print('0x%x-0x%x floats %d cases %d' % (b, e, fl, cases))
