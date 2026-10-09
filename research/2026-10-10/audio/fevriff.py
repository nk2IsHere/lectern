"""Walk the RIFF 'FEV ' chunk tree of an FMOD Studio .bank (research only).

Usage: python3 -I fevriff.py <bank> [--tree] [--maxdepth N]
Prints: FMT versions, a summarized chunk tree (counts per path), SND chunk
location and a summary of the embedded FSB5 (via fsb5.py).
Reads headers only (seek-based), so it is safe on very large banks.
"""
import struct
import sys
import os
from collections import Counter, OrderedDict

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import fsb5  # noqa: E402


def walk(f, start, end, path, out, depth, pad):
    off = start
    while off + 8 <= end:
        f.seek(off)
        hdr = f.read(8)
        cid = hdr[:4].decode('latin1')
        size = struct.unpack('<I', hdr[4:])[0]
        body = off + 8
        if cid in ('LIST', 'RIFF'):
            f.seek(body)
            ltype = f.read(4).decode('latin1')
            p = path + ['%s(%s)' % (cid, ltype)]
            out.append(('/'.join(p), off, size, depth))
            walk(f, body + 4, body + size, p, out, depth + 1, pad)
        else:
            p = path + [cid]
            out.append(('/'.join(p), off, size, depth))
        nxt = body + size
        if pad and (size & 1):
            nxt += 1
        off = nxt
    return off


def main():
    fn = sys.argv[1]
    tree = '--tree' in sys.argv
    with open(fn, 'rb') as f:
        f.seek(0, 2)
        flen = f.tell()
        f.seek(0)
        h = f.read(12)
        assert h[:4] == b'RIFF' and h[8:12] == b'FEV ', h
        riff_size = struct.unpack('<I', h[4:8])[0]
        out = []
        walk(f, 12, min(8 + riff_size, flen), ['RIFF(FEV )'], out, 1, True)
        print('file', os.path.basename(fn), 'len', flen, 'riffsize+8', riff_size + 8)
        # FMT
        for p, off, size, d in out:
            if p.endswith('/FMT '):
                f.seek(off + 8)
                b = f.read(size)
                print('FMT', [struct.unpack('<I', b[i:i+4])[0] for i in range(0, size, 4)])
                break
        if tree:
            for p, off, size, d in out:
                print('  ' * d + p.split('/')[-1], hex(off), size)
        # summarized counts
        c = Counter(p for p, _, _, _ in out)
        sizes = Counter()
        for p, _, s, _ in out:
            sizes[p] += s
        print('--- chunk path counts (path: count, total bytes)')
        for p in sorted(c):
            print('%-70s %6d %10d' % (p, c[p], sizes[p]))
        # SND
        for p, off, size, d in out:
            if p.endswith('/SND '):
                f.seek(off + 8)
                pre = f.read(64)
                k = pre.find(b'FSB5')
                print('SND chunk at', hex(off), 'size', size, 'FSB5 at body+%d' % k,
                      '(abs %s)' % hex(off + 8 + k))
                fsb_off = off + 8 + k
                f.seek(fsb_off)
                info = fsb5.parse(f, fsb_off, max_samples_detail=0)
                fsb5.print_summary(info)


if __name__ == '__main__':
    main()
