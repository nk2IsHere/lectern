# Per-bone statistics of stored translation length |Ts| and its angle to the rest localPos direction, over a list of anims.
# usage: anim_scale_perbone.py <anim names file>
import sys, math, statistics as st, collections
sys.path.insert(0, __file__.rsplit('/', 1)[0])
from anim_scale_common import *
from anim_scale_skel import bone_names
ents, idx = load_skel(); bn = bone_names()
L = [vlen(e['localPos']) for e in ents]
T = collections.defaultdict(list); A = collections.defaultdict(list); R = collections.defaultdict(list)
for n in [l.split('\t')[0] for l in open(sys.argv[1]) if l.strip()]:
    a = anm.parse_anm(data=cli.cat('s1', n))
    for t, fr in pose_frames(a, ents, idx):
        for i, (q, tr) in fr.items():
            T[i].append(vlen(tr))
            if L[i] > 1e-6 and vlen(tr) > 0:
                c = sum(x*y for x, y in zip(tr, ents[i]['localPos'])) / (vlen(tr)*L[i]); A[i].append(math.degrees(math.acos(max(-1, min(1, c)))))
            R[i].append(2*math.degrees(math.acos(min(1, abs(sum(x*y for x, y in zip(q, ents[i]['localQuat'])))))))
print('%2s %-18s %8s %8s %8s %8s %8s %8s %8s' % ('i', 'bone', 'restL', '|Ts|min', '|Ts|med', '|Ts|max', 'dir°med', 'dir°max', 'dQrest°'))
for i in sorted(T):
    print('%2d %-18s %8.4f %8.4f %8.4f %8.4f %8.2f %8.2f %8.1f' % (i, bn.get(ents[i]['joint'], '?')[:18], L[i], min(T[i]), st.median(T[i]), max(T[i]),
          st.median(A[i]) if A[i] else float('nan'), max(A[i]) if A[i] else float('nan'), st.median(R[i])))
