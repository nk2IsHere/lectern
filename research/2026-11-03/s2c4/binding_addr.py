# binding_addr.py <Minecraft2.exe> <name>...: the C function each engine
# name registers, from the x64 registration stubs (formats/s2/lua.md).
import struct, sys
b = open(sys.argv[1], 'rb').read()
pe = struct.unpack_from('<I', b, 0x3c)[0]
nsec = struct.unpack_from('<H', b, pe + 6)[0]
opt = struct.unpack_from('<H', b, pe + 20)[0]
base = struct.unpack_from('<Q', b, pe + 24 + 24)[0]
secs = []
for i in range(nsec):
    o = pe + 24 + opt + 40 * i
    va, rsz, rptr = struct.unpack_from('<III', b, o + 12)
    vsz = struct.unpack_from('<I', b, o + 8)[0]
    secs.append((b[o:o + 8].rstrip(b'\0'), va, vsz, rptr, rsz))
def off(va):
    rva = va - base
    for n, v, vs, p, rs in secs:
        if v <= rva < v + max(vs, rs): return p + rva - v
def cstr(va):
    o = off(va)
    return b[o:b.index(b'\0', o)].decode('latin1') if o is not None else None
text = next(s for s in secs if s[0] == b'.text')
tva = base + text[1]; t = b[text[3]:text[3] + text[4]]
want = set(sys.argv[2:])
for o in range(len(t) - 33):
    if t[o:o+3] == b'\x48\x8b\x15' and t[o+7:o+10] == b'\x4c\x8d\x0d' and t[o+14:o+17] == b'\x4c\x8d\x05' and t[o+21:o+24] == b'\x48\x8d\x0d' and t[o+28] == 0xe9:
        s32 = lambda k: struct.unpack_from('<i', t, k)[0]
        name = cstr(tva + o + 14 + s32(o + 10))
        fn = tva + o + 21 + s32(o + 17)
        if name in want: print(name, hex(fn))
