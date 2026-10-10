# Scalar-length vs per-axis scale, and per-format (SPV / CSPK) plausibility, over a list of Jesse animations.
# usage: anim_scale_check2.py <anim names file>
import sys, math, statistics as st, collections
sys.path.insert(0, __file__.rsplit('/', 1)[0])
from anim_scale_common import *
ents, idx = load_skel(); NB = len(ents)
rest = [(e['localQuat'], e['localPos']) for e in ents]; L = [vlen(e['localPos']) for e in ents]
FK = [1, 2, 12, 40]  # non-translating bones whose rest offset is off-axis (pelvis, leg_L, leg_R, neck2)
errA, errP = [], []
fmt = collections.defaultdict(lambda: collections.defaultdict(list))
for n in [l.split('\t')[0] for l in open(sys.argv[1]) if l.strip()]:
    a = anm.parse_anm(data=cli.cat('s1', n))
    kind = next(v['kind'] for v in a['values'] if v['kind'] in ('SkeletonPoseValue', 'CompressedSkeletonPoseKeys'))
    for t, fr in pose_frames(a, ents, idx):
        for i in FK:
            if i in fr:
                ts = fr[i][1]; P = rest[i][1]
                errA.append(vlen(vsub(vscale(ts, L[i]), P)))                                     # scalar |P|
                errP.append(vlen(vsub(tuple(c*abs(p) for c, p in zip(ts, P)), P)))              # per-axis |P_k|
        loc = [(fr[i][0], vscale(fr[i][1], L[i] if L[i] > 1e-6 else 1.0)) if i in fr else rest[i] for i in range(NB)]
        G = globals_(ents, loc)
        floor = min(G[5][1][1], G[15][1][1])
        fmt[kind]['heel'].append(floor); fmt[kind]['head'].append(G[41][1][1] - floor); fmt[kind]['files'].append(n)
def q(x, p): x = sorted(x); return x[min(len(x)-1, int(p*len(x)))]
print('FK bones, |T_rule - restLocalPos| over %d samples: scalar length rule median %.2e p99 %.2e max %.2e | per-axis rule median %.3f max %.3f'
      % (len(errA), st.median(errA), q(errA, .99), max(errA), st.median(errP), max(errP)))
for k, d in fmt.items():
    print('%-27s files %2d frames %5d: lowest heel y median %+.4f (p5 %+.3f, p95 %+.3f); head above heel median %.3f'
          % (k, len(set(d['files'])), len(d['heel']), st.median(d['heel']), q(d['heel'], .05), q(d['heel'], .95), st.median(d['head'])))
