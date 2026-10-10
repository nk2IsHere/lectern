# Pick S1 animations whose skeleton-pose value targets Jesse's rig (bones subset of skM1_jesse.skl, >= MINB bones).
# usage: anim_scale_pick.py N seed substring MINB
import sys, random
sys.path.insert(0, __file__.rsplit('/', 1)[0])
from anim_scale_common import cli, anm, cspk1, load_skel
N, seed, sub, minb = int(sys.argv[1]), int(sys.argv[2]), sys.argv[3].lower(), int(sys.argv[4])
ents, idx = load_skel()
names = [n for n in cli.names('s1', 'anm') if sub in n.lower()]
random.seed(seed); random.shuffle(names)
got = 0
for n in names:
    try: a = anm.parse_anm(data=cli.cat('s1', n))
    except Exception: continue
    for v in a['values']:
        if v['kind'] == 'SkeletonPoseValue': bones = [b for b, _ in v['bones']]; ns = len(v['samples'])
        elif v['kind'] == 'CompressedSkeletonPoseKeys':
            d = cspk1.decode(v['data']); bones = [b for b in d['bones'] if b]; ns = d['S']
        else: continue
        inj = sum(1 for b in bones if b in idx)
        if inj >= minb and inj == len([b for b in bones if b]):
            print('%s\t%s\t%d bones\t%d samples\tlen %.2f\tflags %#x' % (n, v['kind'], inj, ns, a['length'], v['flags2'])); got += 1
        break
    if got >= N: break
