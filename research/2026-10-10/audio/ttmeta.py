"""Telltale helpers (research): CRC-64/ECMA-182 (init 0, no reflect, no xorout) over lowercased
names; MSV5/MSV6 header parse. Usage: python3 -I ttmeta.py <file> [names...]"""
import struct, sys
POLY = 0x42F0E1EBA9EA3693
_T = []
for i in range(256):
    r = i << 56
    for _ in range(8):
        r = ((r << 1) ^ POLY) if r & (1 << 63) else (r << 1)
    _T.append(r & 0xFFFFFFFFFFFFFFFF)
def crc64(s, lower=True):
    if isinstance(s, str): s = (s.lower() if lower else s).encode('latin1')
    c = 0
    for b in s:
        c = ((c << 8) & 0xFFFFFFFFFFFFFFFF) ^ _T[((c >> 56) ^ b) & 0xFF]
    return c
def crc32_ieee(s):
    import zlib
    return zlib.crc32(s.encode() if isinstance(s, str) else s) & 0xFFFFFFFF
def header(b):
    magic = b[:4]
    d, dbg, asy, n = struct.unpack('<4I', b[4:20])
    cls = [struct.unpack('<QI', b[20+12*i:32+12*i]) for i in range(n)]
    return dict(magic=magic, default=d, debug=dbg, async_=asy, classes=cls, data=20+12*n)
if __name__ == '__main__':
    b = open(sys.argv[1], 'rb').read()
    h = header(b)
    print(h['magic'], 'default', h['default'], 'debug', h['debug'], 'async', h['async_'], 'data@', hex(h['data']))
    for c, v in h['classes']:
        print('  class %016x ver %08x' % (c, v))
    for n in sys.argv[2:]:
        print('  crc64(%r) = %016x' % (n, crc64(n)))
