# Sweep S1 animations: per value kind, count the 0x200 (homogeneous) and 0x10000 (additive) bits in the value flags,
# and for SkeletonPoseValue the 0x200 bit of each BoneEntry flag.  usage: anim_scale_flags.py N seed [name-substring]
import sys, random, collections
sys.path.insert(0, __file__.rsplit('/', 1)[0])
from anim_scale_common import cli, anm
N, seed = int(sys.argv[1]), int(sys.argv[2]); sub = sys.argv[3].lower() if len(sys.argv) > 3 else ''
names = [n for n in cli.names('s1', 'anm') if sub in n.lower()]
random.seed(seed); sample = random.sample(names, min(N, len(names)))
c = collections.Counter(); ex = {}
for n in sample:
    try: a = anm.parse_anm(data=cli.cat('s1', n))
    except Exception as e: c['parse-fail'] += 1; continue
    for v in a['values']:
        f2 = v['flags2']; f1 = v.get('flags')
        k = (v['kind'], f2 >> 24, 'h' if f2 & 0x200 else '-', 'add' if f2 & 0x10000 else '-',
             'inner==outer' if f1 is None or f1 == f2 else 'inner=%#x' % f1)
        c[k] += 1; ex.setdefault(k, n)
        if v['kind'] == 'SkeletonPoseValue':
            bf = collections.Counter('h' if bf & 0x200 else '-' for _, bf in v['bones'])
            kk = ('SPV bone flags', tuple(sorted(bf.items())), 'value h' if f2 & 0x200 else 'value -')
            c[kk] += 1; ex.setdefault(kk, n)
for k, v in c.most_common(): print(v, k, ex.get(k, ''))
