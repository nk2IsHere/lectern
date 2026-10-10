# Scratch probe (not project code): verify Telltale archive facts on local game files.
import json, os, struct, sys, zlib

HERE = os.path.dirname(os.path.abspath(__file__))
C = json.load(open(os.path.join(HERE, 'bf_consts.json')))
M32 = 0xffffffff

KEYS = {
    's1': bytes.fromhex('8cd29b9987de94a9e69da5947fcec1bccc9c8eddb1a6669fb28addba9cdec29ad376627faecca7d1d8e6d9d2ab63829f92cc9498d3e4a0'),
    's2': bytes.fromhex('8cd29b9987de94a9e69ea5947fcec1bccc9c8eddb1a7669fb28addba9cdec29ad377627faecca7d1d8e6d9d2ab64829f92cc9498d3e4a0'),
}


class BF:
    def __init__(self, key, modified=True):
        self.mod = modified
        self.P = list(C['P'])
        self.S = [list(C['S0']), list(C['S1']), list(C['S2']), list(C['S3'])]
        if modified:
            v = self.S[0][118]
            self.S[0][118] = int.from_bytes(v.to_bytes(4, 'big'), 'little')
        j = 0
        for i in range(18):
            d = 0
            for _ in range(4):
                d = ((d << 8) | key[j]) & M32
                j = (j + 1) % len(key)
            self.P[i] ^= d
        l = r = 0
        for i in range(0, 18, 2):
            l, r = self._enc(l, r, False)
            self.P[i], self.P[i + 1] = l, r
        for s in range(4):
            for i in range(0, 256, 2):
                l, r = self._enc(l, r, False)
                self.S[s][i], self.S[s][i + 1] = l, r

    def F(self, x):
        S = self.S
        return ((((S[0][x >> 24] + S[1][(x >> 16) & 255]) & M32) ^ S[2][(x >> 8) & 255]) + S[3][x & 255]) & M32

    def _enc(self, l, r, mod):
        P = self.P
        for i in range(16):
            k = i
            if mod:
                k = {1: 3, 2: 4, 3: 1, 4: 2}.get(i, i)
            l ^= P[k]
            r ^= self.F(l)
            l, r = r, l
        l, r = r, l
        r ^= P[16]
        l ^= P[17]
        return l, r

    def _dec(self, l, r):
        P = self.P
        for i in range(17, 1, -1):
            k = i
            if self.mod:
                k = {4: 2, 3: 1, 2: 4}.get(i, i)
            l ^= P[k]
            r ^= self.F(l)
            l, r = r, l
        l, r = r, l
        r ^= P[3 if self.mod else 1]
        l ^= P[0]
        return l, r

    def decrypt(self, data, endian='<'):
        out = bytearray(data)
        n = len(data) // 8
        fmt = endian + 'II'
        for b in range(n):
            l, r = struct.unpack_from(fmt, data, b * 8)
            l, r = self._dec(l, r)
            struct.pack_into(fmt, out, b * 8, l, r)
        return bytes(out)


# CRC-64/ECMA-182 (non-reflected, init 0, no xorout), table-driven
POLY = 0x42F0E1EBA9EA3693
TAB = []
for i in range(256):
    c = i << 56
    for _ in range(8):
        c = ((c << 1) ^ POLY) if c & (1 << 63) else (c << 1)
        c &= (1 << 64) - 1
    TAB.append(c)


def crc64(s, lower=True):
    c = 0
    for ch in (s.lower() if lower else s).encode('latin1'):
        c = TAB[((c >> 56) ^ ch) & 255] ^ ((c << 8) & ((1 << 64) - 1))
    return c


class Container:
    def __init__(self, path, key):
        self.f = open(path, 'rb')
        self.magic = self.f.read(4)
        self.bf = BF(key) if key else None
        self.cache = {}
        if self.magic in (b'ECTT', b'ZCTT'):
            self.chunk, self.n = struct.unpack('<II', self.f.read(8))
            self.offs = struct.unpack('<%dQ' % (self.n + 1), self.f.read(8 * (self.n + 1)))
            self.enc = self.magic == b'ECTT'
        elif self.magic == b'NCTT':
            (self.size,) = struct.unpack('<Q', self.f.read(8))
            self.base = 12
        else:
            raise ValueError(self.magic)

    def getchunk(self, i):
        if i in self.cache:
            return self.cache[i]
        a, b = self.offs[i], self.offs[i + 1]
        self.f.seek(a)
        raw = self.f.read(b - a)
        if self.enc:
            raw = self.bf.decrypt(raw)
        if len(raw) == self.chunk:
            out = raw
            self.stats_raw = getattr(self, 'stats_raw', 0) + 1
        else:
            out = zlib.decompress(raw, -15)
        if len(self.cache) > 64:
            self.cache.clear()
        self.cache[i] = out
        return out

    def read(self, pos, size):
        if self.magic == b'NCTT':
            self.f.seek(self.base + pos)
            return self.f.read(size)
        out = bytearray()
        while size > 0:
            ci, co = divmod(pos, self.chunk)
            c = self.getchunk(ci)
            take = min(size, len(c) - co)
            out += c[co:co + take]
            pos += take
            size -= take
        return bytes(out)


def open_tta(path, key):
    c = Container(path, key)
    hdr = c.read(0, 12)
    magic = hdr[:4]
    assert magic == b'4ATT', magic
    names_size, count = struct.unpack('<II', hdr[4:12])
    ents = []
    tbl = c.read(12, 28 * count)
    names = c.read(12 + 28 * count, names_size)
    base = 12 + 28 * count + names_size
    for i in range(count):
        crc, off, size, unk, nb, no = struct.unpack_from('<QQIIHH', tbl, i * 28)
        p = nb * 0x10000 + no
        name = names[p:names.index(b'\0', p)].decode('latin1')
        ents.append(dict(crc=crc, off=off, size=size, unk=unk, name=name))
    return c, base, ents, names_size
