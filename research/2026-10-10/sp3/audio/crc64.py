"""Telltale Symbol hash: CRC-64/ECMA-182 (MSB-first, no reflection) of the lowercased string."""
import sys
POLY = 0x42F0E1EBA9EA3693
_T = []
for i in range(256):
    c = i << 56
    for _ in range(8):
        c = ((c << 1) ^ POLY) if c & (1 << 63) else (c << 1)
        c &= 0xFFFFFFFFFFFFFFFF
    _T.append(c)

def crc64(s):
    if isinstance(s, str):
        s = s.lower().encode('latin-1')
    c = 0
    for b in s:
        c = _T[((c >> 56) ^ b) & 0xFF] ^ ((c << 8) & 0xFFFFFFFFFFFFFFFF)
    return c

if __name__ == '__main__':
    for a in sys.argv[1:]:
        print('%016x  %s' % (crc64(a), a))
