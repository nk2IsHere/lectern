# Cross-check the rotation-adjust part of the rule on skeletons with non-uniform mAnimTranslationScale (ats).
# Engine (GameApp 0x692cc0): n = normalize(restLocalPos), m = normalize(n / ats), R = rotation taking m onto n;
# local T = R * (|restLocalPos| * Ts).  For a bone that does not translate, the data must then have Ts ~= m.
# usage: anim_scale_ats_check.py skeleton.skl name-substring N
import sys, math, statistics as st, random
sys.path.insert(0, __file__.rsplit('/', 1)[0])
from anim_scale_common import *
from anim_scale_skel import bone_names
skl, sub, N = sys.argv[1], sys.argv[2].lower(), int(sys.argv[3])
ents, idx = load_skel(skl); bn = bone_names(); NB = len(ents)
def norm(v): l = vlen(v); return tuple(c/l for c in v) if l > 0 else v
def ang(a, b): return math.degrees(math.acos(max(-1, min(1, sum(x*y for x, y in zip(norm(a), norm(b)))))))
def rot_between(m, n):  # quaternion taking unit m to unit n (same construction as 0x692cc0: axis m x n, angle acos(m.n))
    d = sum(x*y for x, y in zip(m, n))
    if d >= 1.0: return (0.0, 0.0, 0.0, 1.0)
    ax = norm((m[1]*n[2]-m[2]*n[1], m[2]*n[0]-m[0]*n[2], m[0]*n[1]-m[1]*n[0])); h = math.acos(d)/2
    return (ax[0]*math.sin(h), ax[1]*math.sin(h), ax[2]*math.sin(h), math.cos(h))
L = [vlen(e['localPos']) for e in ents]
nvec = [norm(e['localPos']) for e in ents]
mvec = [norm(tuple(c/s for c, s in zip(e['localPos'], e['animTransScale']))) if L[i] > 1e-6 else None for i, e in enumerate(ents)]
R = [rot_between(mvec[i], nvec[i]) if mvec[i] else (0, 0, 0, 1) for i in range(NB)]
names = [n for n in cli.names('s1', 'anm') if sub in n.lower()]; random.seed(5); random.shuffle(names)
dn, dm, errR, errNoR, used = {}, {}, [], [], []
for n in names:
    if len(used) >= N: break
    try: a = anm.parse_anm(data=cli.cat('s1', n))
    except Exception: continue
    pv = [v for v in a['values'] if v['kind'] in ('SkeletonPoseValue', 'CompressedSkeletonPoseKeys')]
    if not pv: continue
    frames = list(pose_frames(a, ents, idx))
    if not frames or len(frames[0][1]) < 30: continue
    used.append(n)
    for t, fr in frames:
        for i, (q, ts) in fr.items():
            if L[i] <= 1e-6 or abs(vlen(ts) - 1) > 1e-3: continue          # only bones that keep their length this frame
            dn.setdefault(i, []).append(ang(ts, nvec[i])); dm.setdefault(i, []).append(ang(ts, mvec[i]))
            P = ents[i]['localPos']
            errR.append(vlen(vsub(qrot(R[i], vscale(ts, L[i])), P))); errNoR.append(vlen(vsub(vscale(ts, L[i]), P)))
print('skeleton', skl, 'animations used', len(used)); [print('   ', u) for u in used]
print('%-18s %10s %10s %8s %8s' % ('bone', 'ang(m,n)', 'nSamples', 'Ts~n°', 'Ts~m°'))
for i in sorted(dn):
    print('%-18s %10.3f %10d %8.3f %8.3f' % (bn.get(ents[i]['joint'], '?')[:18], ang(mvec[i], nvec[i]), len(dn[i]), st.median(dn[i]), st.median(dm[i])))
q = lambda x, p: sorted(x)[min(len(x)-1, int(p*len(x)))]
print('|R*(L*Ts) - restLocalPos|: median %.2e p90 %.2e  |  without R: median %.2e p90 %.2e  (n=%d bone-frames with |Ts|=1)'
      % (st.median(errR), q(errR, .9), st.median(errNoR), q(errNoR, .9), len(errR)))
