#!/usr/bin/env python3
"""parent_func.py <exe> <addr>…: the primary function of each address, following .pdata's chained
unwind info (a chunk's UNWIND_INFO with UNW_FLAG_CHAININFO points at its parent's RUNTIME_FUNCTION)."""
import struct
import sys

import pefile

pe = pefile.PE(sys.argv[1], fast_load=True)
base = pe.OPTIONAL_HEADER.ImageBase
img = pe.get_memory_mapped_image()
pd = next(s for s in pe.sections if s.Name.startswith(b'.pdata'))
ents = [struct.unpack_from('<III', img, pd.VirtualAddress + 12 * i) for i in range(pd.Misc_VirtualSize // 12)]
ents = [e for e in ents if e[0]]


def entry(rva):
    for e in ents:
        if e[0] <= rva < e[1]:
            return e
    return None


for a in sys.argv[2:]:
    rva = int(a, 0) - base
    e = entry(rva)
    chain = []
    while e:
        chain.append(e)
        u = e[2] & ~3
        ver_flags, prolog, count, frame = struct.unpack_from('<BBBB', img, u)
        flags = ver_flags >> 3
        if not flags & 4:
            break
        off = u + 4 + 2 * ((count + 1) & ~1)
        b, en, ui = struct.unpack_from('<III', img, off)
        e = (b, en, ui)
    print(a, ' -> '.join('0x%x-0x%x' % (base + c[0], base + c[1]) for c in chain))
