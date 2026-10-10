# Parallel version of anim_scale_flags.py over every S1 .anm: counts the homogeneous (0x200) / additive (0x10000) bits per
# value kind and SkeletonPoseValue BoneEntry 0x200 bits; lists any skeletal value that is NOT homogeneous.
import sys, collections
from multiprocessing import Pool
sys.path.insert(0, __file__.rsplit('/', 1)[0])
from anim_scale_common import cli, anm
def one(n):
    c = collections.Counter(); odd = []
    try: a = anm.parse_anm(data=cli.cat('s1', n))
    except Exception: c[('parse-fail',)] += 1; return c, odd
    for v in a['values']:
        f2 = v['flags2']; kind = f2 >> 24
        c[(v['kind'], kind, 'h' if f2 & 0x200 else '-', 'add' if f2 & 0x10000 else '-')] += 1
        if kind in (3, 8, 9) and not f2 & 0x200: odd.append((n, v['kind'], hex(f2)))
        if v['kind'] == 'SkeletonPoseValue':
            nh = sum(1 for _, bf in v['bones'] if not bf & 0x200)
            c[('SPV BoneEntry', 'non-0x200 bones' if nh else 'all 0x200')] += 1
            if nh: odd.append((n, 'SPV bones without 0x200', nh))
    return c, odd
if __name__ == '__main__':
    names = cli.names('s1', 'anm'); tot = collections.Counter(); odds = []
    with Pool(10) as p:
        for c, odd in p.imap_unordered(one, names, chunksize=20): tot.update(c); odds += odd
    print('files', len(names))
    for k, v in tot.most_common(): print(v, k)
    print('non-homogeneous skeletal values / bones:', len(odds))
    for o in odds[:50]: print('  ', o)
