# cave_dusters.py <exe dump dir> <replay dir>: the port's duster words for light_ENV_P_TunnelPoint05 (the plan
# replay's read-backs) against the exe's dispatches (research/2026-11-03/s2h4/duster.sh's cap3 replay dumps:
# d<eid>_cb1.bin row 41 the point count, d<eid>_rw0.bin the words), each system matched by its point count.
import glob
import struct
import sys

ex, rp = sys.argv[1:3]
ours = {}
for f in glob.glob(rp + '/readback/*TunnelPoint05.bin'):
    ours[f] = open(f, 'rb').read()


def bits(b):
    return sum(bin(x).count('1') for x in b)


for f in sorted(glob.glob(ex + '/d*_rw0.bin')):
    eid = f.split('/')[-1][1:].split('_')[0]
    n = struct.unpack_from('<I', open('%s/d%s_cb1.bin' % (ex, eid), 'rb').read(), 41 * 16)[0]
    w = (n + 31) // 32
    e = open(f, 'rb').read()[:4 * w]
    for name, o in ours.items():
        system = name.split('/')[-1].split('_')[2]
        if len(o) != 4 * w and not (len(o) > 4 * w and w > 4096):
            continue
        o = o[:4 * w]
        print('dispatch %s, system %s: %d points, exe %d visible, port %d, %d bits differ' %
              (eid, system, n, bits(e), bits(o), sum(bin(x ^ y).count('1') for x, y in zip(e, o))))
