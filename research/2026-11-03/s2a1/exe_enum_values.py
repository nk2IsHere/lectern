"""S2a probe: reads the values of MetaStream enum descriptions in
Minecraft2.exe. For each name string (e.g. eSurface_DXT1) it finds the
qwords that point at it and prints the dwords that follow, where the
description entry keeps the enum's integer value.
python3 -I exe_enum_values.py <Minecraft2.exe> <prefix> [<prefix> ...]
"""
import re
import struct
import sys


def sections(b):
    pe = struct.unpack_from('<I', b, 0x3C)[0]
    n = struct.unpack_from('<H', b, pe + 6)[0]
    opt = struct.unpack_from('<H', b, pe + 20)[0]
    base = struct.unpack_from('<Q', b, pe + 24 + 24)[0]
    out = []
    for i in range(n):
        o = pe + 24 + opt + 40 * i
        name = b[o:o + 8].rstrip(b'\0').decode()
        vsize, va, rsize, raw = struct.unpack_from('<IIII', b, o + 8)
        out.append((name, va, vsize, raw, rsize))
    return base, out


def main():
    b = open(sys.argv[1], 'rb').read()
    base, secs = sections(b)

    def off2va(off):
        for _, va, vs, raw, rs in secs:
            if raw <= off < raw + rs:
                return base + va + off - raw

    def va2off(v):
        for _, va, vs, raw, rs in secs:
            if base + va <= v < base + va + rs:
                return raw + v - base - va

    text = [s for s in secs if s[0] == '.text'][0]
    leas = {}
    t0, t1 = text[3], text[3] + text[4]
    for mm in re.finditer(rb'[\x48\x4c]\x8d[\x05\x0d\x15\x1d\x25\x2d\x35\x3d]', b[t0:t1]):
        k = t0 + mm.start()
        disp = struct.unpack_from('<i', b, k + 3)[0]
        leas.setdefault(off2va(k) + 7 + disp, []).append(k)

    def stores(k, target):
        for t in range(k - 0x3000, k + 0x3000):
            if b[t] == 0xC7 and b[t + 1] == 0x05:
                if off2va(t) + 10 + struct.unpack_from('<i', b, t + 2)[0] == target:
                    return struct.unpack_from('<i', b, t + 6)[0]
            if b[t] == 0x89 and b[t + 1] & 0xC7 == 0x05:
                if off2va(t) + 6 + struct.unpack_from('<i', b, t + 2)[0] == target:
                    return 'reg'
        return None

    for prefix in sys.argv[2:]:
        start = 0
        while True:
            i = b.find(prefix.encode(), start)
            if i < 0:
                break
            start = i + 1
            if b[i - 1] != 0:
                continue
            end = b.index(b'\0', i)
            name = b[i:end].decode('latin1')
            va = off2va(i)
            # Code fills each description at start-up: lea rax, [rip+name];
            # mov [rip+entry], rax; and, in a run of stores further on,
            # mov dword [rip+entry+0xc], value (a register holds 0).
            vals = []
            for k in leas.get(va, []):
                if b[k + 7:k + 10] != b'\x48\x89\x05':
                    continue
                entry = off2va(k + 7) + 7 + struct.unpack_from('<i', b, k + 10)[0]
                vals.append(stores(k, entry + 0xC))
            print(name, vals)


main()
