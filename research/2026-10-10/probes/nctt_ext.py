# Throwaway probe: list file extensions inside uncompressed (NCTT/TTA4) ttarch2 archives.
import sys, struct, collections, os
exts = collections.Counter(); sizes = collections.Counter()
for path in sys.argv[1:]:
    with open(path, 'rb') as f:
        if f.read(4) != b'NCTT': continue
        f.read(8)
        magic = f.read(4)
        if magic != b'4ATT': print('skip', path, magic); continue
        nts, cnt = struct.unpack('<II', f.read(8))
        ents = [struct.unpack('<QQIIHH', f.read(28)) for _ in range(cnt)]
        names = f.read(nts)
        for crc, off, size, unk, blk, noff in ents:
            p = blk * 0x10000 + noff
            n = names[p:names.index(b'\0', p)].decode('latin1')
            e = n.rsplit('.', 1)[-1].lower() if '.' in n else '(none)'
            exts[e] += 1; sizes[e] += size
for e, c in exts.most_common(): print(f'{e:12} {c:7} {sizes[e]/1e6:10.1f} MB')
