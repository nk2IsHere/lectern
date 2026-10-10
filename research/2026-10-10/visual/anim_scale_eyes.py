# Dump eye_L / eye_R (rest localPos = 0) stored tracks for the given animations: T range, Q range, plus eyePivot / lid data.
# usage: anim_scale_eyes.py name.anm ...
import sys, math
sys.path.insert(0, __file__.rsplit('/', 1)[0])
from anim_scale_common import *
ents, idx = load_skel()
for n in sys.argv[1:]:
    a = anm.parse_anm(data=cli.cat('s1', n))
    kinds = [(v['kind'], hex(v['flags2'])) for v in a['values']]
    frames = list(pose_frames(a, ents, idx))
    print('==', n, 'len %.2f' % a['length'], kinds[:4], 'frames', len(frames))
    for bi in (47, 49):
        ts = [fr[bi][1] for _, fr in frames if bi in fr]; qs = [fr[bi][0] for _, fr in frames if bi in fr]
        if not ts: print('   bone', bi, 'not animated'); continue
        rng = [(min(t[k] for t in ts), max(t[k] for t in ts)) for k in range(3)]
        qa = [2*math.degrees(math.acos(min(1, abs(q[3])))) for q in qs]
        print('   bone %d: T x[%.4f,%.4f] y[%.4f,%.4f] z[%.4f,%.4f]  max|T| %.4f   Q angle max %.3f deg' % (bi, *rng[0], *rng[1], *rng[2], max(vlen(t) for t in ts), max(qa)))
    # what else moves in this anim (bones with non-rest data)
    if frames:
        mv = []
        for bi in frames[0][1]:
            ts = [fr[bi][1] for _, fr in frames if bi in fr]; qs = [fr[bi][0] for _, fr in frames if bi in fr]
            dt = max(vlen(vsub(t, ts[0])) for t in ts); dq = max(2*math.degrees(math.acos(min(1, abs(sum(x*y for x, y in zip(q, qs[0])))))) for q in qs)
            if dt > 1e-4 or dq > 0.05: mv.append('%d(dT %.3f dQ %.1f)' % (bi, dt, dq))
        print('   moving bones:', ' '.join(mv))
