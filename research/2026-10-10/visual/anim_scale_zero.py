# For a skeleton, report the stored translation of its zero-length bones (|mLocalPos| <= 1e-6) across animations whose
# name contains a substring.  usage: anim_scale_zero.py skeleton.skl substring N
import sys, random
sys.path.insert(0, __file__.rsplit('/', 1)[0])
from anim_scale_common import *
from anim_scale_skel import bone_names
skl, sub, N = sys.argv[1], sys.argv[2].lower(), int(sys.argv[3])
ents, idx = load_skel(skl); bn = bone_names()
Z = [i for i, e in enumerate(ents) if vlen(e['localPos']) <= 1e-6]
names = [n for n in cli.names('s1', 'anm') if sub in n.lower()]; random.seed(2); random.shuffle(names)
k = 0
for n in names:
    if k >= N: break
    try: a = anm.parse_anm(data=cli.cat('s1', n))
    except Exception: continue
    fr = list(pose_frames(a, ents, idx))
    if not fr: continue
    k += 1
    for i in Z:
        ts = [f[i][1] for _, f in fr if i in f]
        if not ts: print('%-75s %-8s not animated' % (n[:75], bn.get(ents[i]['joint'], '?'))); continue
        rng = [(min(t[c] for t in ts), max(t[c] for t in ts)) for c in range(3)]
        print('%-75s %-8s frames %3d max|Ts| %.4f  x[%.3f,%.3f] y[%.3f,%.3f] z[%.3f,%.3f]' % (n[:75], bn.get(ents[i]['joint'], '?'), len(ts), max(vlen(t) for t in ts), *rng[0], *rng[1], *rng[2]))
