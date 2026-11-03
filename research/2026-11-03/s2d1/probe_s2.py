#!/usr/bin/env python3
"""Reads S2's `.probe` (LightProbeData with a TetrahedralMeshData) and checks its layout.

MSV6 file: [b]String mName, i32 mVersion (5), then the TetrahedralMeshData block:
  i32 mVersion (1), i32 mTetrahedraCount T, i32 mVertexCount V,
  T x 60-byte tetrahedra {f32 M[3][3], i32 neighbour[4], u16 point[4]}, V x f32 position[3].
After that block come three optional SH sets: each a bool ('0' or '1'); when '1', a block (u32 size
counting itself) of V x 24 bytes, i16 x 12 per point (four coefficients per colour, L1).
S1's probe file instead holds one L2 set of i16 x 27 per point.
Exit 1 when a file breaks one of the checks.

Usage: probe_s2.py <file.probe>…
"""
import struct
import sys


def read(path):
    b = open(path, 'rb').read()
    assert b[:4] == b'6VSM', b[:4]
    ncls = struct.unpack_from('<I', b, 16)[0]
    p = 20 + 12 * ncls
    blk, slen = struct.unpack_from('<II', b, p)
    name = b[p + 8:p + 8 + slen].decode()
    p += blk  # the String block: its size counts its own u32
    version = struct.unpack_from('<i', b, p)[0]
    p += 4
    tblk, tver, t, v = struct.unpack_from('<I3i', b, p)
    data = p + 16
    end = p + tblk
    sets = []
    q = end
    for _ in range(3):
        flag = b[q:q + 1]
        q += 1
        if flag == b'1':
            n = struct.unpack_from('<I', b, q)[0]
            sets.append(n - 4)
            q += n
        else:
            assert flag == b'0', flag
            sets.append(None)
    return {'name': name, 'version': version, 'tmdVersion': tver, 'tetrahedra': t, 'vertices': v,
            'data': data, 'end': end, 'sets': sets, 'setsEnd': q, 'size': len(b), 'bytes': b}


def check(d):
    t, v, b, o = d['tetrahedra'], d['vertices'], d['bytes'], d['data']
    problems = []
    if o + 60 * t + 12 * v != d['end'] or d['setsEnd'] != d['size']:
        problems.append('size: %d + 60*%d + 12*%d != %d (file %d)' % (o, t, v, d['end'], d['size']))
    if any(n is not None and n != 24 * v for n in d['sets']):
        problems.append('SH sets %s for %d points' % (d['sets'], v))
    outer = 0
    for k in range(t):
        rec = struct.unpack_from('<9f4i4H', b, o + 60 * k)
        nb, pts = rec[9:13], rec[13:17]
        if any(not (-1 <= n < t) for n in nb):
            problems.append('tetra %d neighbour %s' % (k, nb))
            break
        if pts[3] in (0xffff, 0xfffe):
            outer += 1
            pts = pts[:3]
        if any(q >= v for q in pts):
            problems.append('tetra %d point %s' % (k, pts))
            break
    d['outer'] = outer
    return problems


def main():
    bad = 0
    for path in sys.argv[1:]:
        d = read(path)
        pr = check(d)
        print('%s: name %s version %d tmd %d T %d V %d outer %d SH sets %s %s' % (
            path.split('/')[-1], d['name'], d['version'], d['tmdVersion'], d['tetrahedra'], d['vertices'],
            d['outer'], ''.join('1' if n else '0' for n in d['sets']), 'ok' if not pr else pr))
        bad += bool(pr)
    sys.exit(1 if bad else 0)


if __name__ == '__main__':
    main()
