# Cross-check the translation/rotation rules against real S1 Jesse animations.
# usage: anim_scale_check.py <anim names file (first tab column)>   (prints a per-animation table + totals)
# Rules compared (local T for an animated bone with stored Ts, rest localPos P, L = |P|):
#   A  engine (GameApp 0x68d4c0/0x68cf70):  T = (L if L > 1e-6 else 1) * Ts           Q = Qs
#   B  zero-length bones scaled by 0:        T = L * Ts                                Q = Qs
#   C  no scale:                             T = Ts                                    Q = Qs
#   D  rotation as delta on rest:            T = rule A                                Q = Qrest * Qs
# Jesse's mAnimTranslationScale is (1,1,1) on every bone, so the engine's rotation adjust is identity here; the adjust is
# checked separately on Axel/Petra/horse/cow by anim_scale_ats_check.py.
import sys, math, statistics as st
sys.path.insert(0, __file__.rsplit('/', 1)[0])
from anim_scale_common import *
ents, idx = load_skel()
NB = len(ents)
rest = [(e['localQuat'], e['localPos']) for e in ents]
L = [vlen(e['localPos']) for e in ents]
# bone indices used below (skM1_jesse.skl): 0 root, 5/15 heel_L/R, 10/17 kneeCornerBack_L/R, 27/33 shoulder_L/R,
# 30/36 wrist_L/R, 41 head, 47/49 eye_L/R (rest length 0)
def qang(a, b):
    d = abs(sum(x*y for x, y in zip(a, b))); return 2*math.degrees(math.acos(min(1.0, d)))
def local_pose(fr, rule):
    out = []
    for i in range(NB):
        if i in fr:
            q, t = fr[i]
            s = {'A': (L[i] if L[i] > 1e-6 else 1.0), 'B': L[i], 'C': 1.0, 'D': (L[i] if L[i] > 1e-6 else 1.0)}[rule]
            if rule == 'D': q = qmul(rest[i][0], q)
            out.append((q, vscale(t, s)))
        else: out.append(rest[i])
    return out
restG = globals_(ents, rest)
def blen_err(G):  # max relative error of global bone lengths vs rest lengths (bones with L > 1e-3)
    e = 0.0
    for i, en in enumerate(ents):
        p = en['parentIdx']
        if p >= 0 and L[i] > 1e-3: e = max(e, abs(vlen(vsub(G[i][1], G[p][1])) / L[i] - 1))
    return e
names = [l.split('\t')[0] for l in open(sys.argv[1]) if l.strip()]
tot = {k: [] for k in ('Tlen', 'dirdeg', 'blenA', 'blenC', 'hA', 'hC', 'heelA', 'armsDownA', 'armsDownD', 'restAngAbs', 'restAngDelta', 'eyeT', 'eyeQ', 'rootQ')}
print('%-70s %4s %6s %6s %7s %7s %7s %7s %6s %6s' % ('anim', 'nfr', '|Ts|md', 'dir°', 'blenA', 'blenC', 'headA', 'headC', 'armDnA', 'armDnD'))
for n in names:
    a = anm.parse_anm(data=cli.cat('s1', n))
    frames = list(pose_frames(a, ents, idx))
    if not frames: continue
    tl, dd, ba, bc, ha, hc, ad, add_ = [], [], [], [], [], [], [], []
    for t, fr in frames:
        for i, (q, tr) in fr.items():
            if L[i] > 1e-3:
                tl.append(vlen(tr))
                c = sum(x*y for x, y in zip(tr, ents[i]['localPos'])) / (vlen(tr)*L[i] + 1e-30)
                dd.append(math.degrees(math.acos(max(-1, min(1, c)))))
            if i in (27, 33, 10, 17):
                tot['restAngAbs'].append(qang(q, rest[i][0])); tot['restAngDelta'].append(qang(q, (0, 0, 0, 1)))
            if i in (47, 49): tot['eyeT'].append(vlen(tr)); tot['eyeQ'].append(qang(q, (0, 0, 0, 1)))
            if i == 0: tot['rootQ'].append(qang(q, (0, 0, 0, 1)))
        GA = globals_(ents, local_pose(fr, 'A')); GC = globals_(ents, local_pose(fr, 'C')); GD = globals_(ents, local_pose(fr, 'D'))
        ba.append(blen_err(GA)); bc.append(blen_err(GC))
        floorA = min(GA[5][1][1], GA[15][1][1]); floorC = min(GC[5][1][1], GC[15][1][1])
        ha.append(GA[41][1][1] - floorA); hc.append(GC[41][1][1] - floorC)
        tot['heelA'].append(floorA)
        ad.append(GA[30][1][1] < GA[27][1][1] and GA[36][1][1] < GA[33][1][1])
        add_.append(GD[30][1][1] < GD[27][1][1] and GD[36][1][1] < GD[33][1][1])
    tot['Tlen'] += tl; tot['dirdeg'] += dd; tot['blenA'] += ba; tot['blenC'] += bc; tot['hA'] += ha; tot['hC'] += hc
    tot['armsDownA'] += ad; tot['armsDownD'] += add_
    print('%-70s %4d %6.3f %6.2f %7.4f %7.2f %7.3f %7.2f %6.2f %6.2f' % (n[:70], len(frames), st.median(tl), st.median(dd), max(ba), max(bc),
          st.median(ha), st.median(hc), sum(ad)/len(ad), sum(add_)/len(add_)))
def q(x, p): x = sorted(x); return x[min(len(x)-1, int(p*len(x)))]
print()
print('stored |T| (bones with rest length > 1e-3): n=%d  min %.4f p1 %.4f median %.4f p99 %.4f max %.4f' % (len(tot['Tlen']), min(tot['Tlen']), q(tot['Tlen'], .01), st.median(tot['Tlen']), q(tot['Tlen'], .99), max(tot['Tlen'])))
print('angle(stored T, rest localPos) deg: median %.3f p99 %.3f max %.3f' % (st.median(tot['dirdeg']), q(tot['dirdeg'], .99), max(tot['dirdeg'])))
print('global bone-length rel. error, rule A: median %.2e max %.2e | rule C: median %.2f max %.2f' % (st.median(tot['blenA']), max(tot['blenA']), st.median(tot['blenC']), max(tot['blenC'])))
print('head height above lowest heel, rule A: median %.3f [p5 %.3f p95 %.3f] | rule C: median %.2f' % (st.median(tot['hA']), q(tot['hA'], .05), q(tot['hA'], .95), st.median(tot['hC'])))
print('lowest heel y (agent space), rule A: median %.3f p5 %.3f p95 %.3f' % (st.median(tot['heelA']), q(tot['heelA'], .05), q(tot['heelA'], .95)))
print('(weak metric) frames with both wrists below shoulders: absolute Q %.3f | delta Q (Qrest*Qs) %.3f' % (sum(tot['armsDownA'])/len(tot['armsDownA']), sum(tot['armsDownD'])/len(tot['armsDownD'])))
if tot['restAngAbs']:
    print('shoulders/kneeCornerBack (non-identity rest): angle(Qs, Qrest) median %.1f° | angle(Qs, identity) median %.1f°  (n=%d)' % (st.median(tot['restAngAbs']), st.median(tot['restAngDelta']), len(tot['restAngAbs'])))
if tot['rootQ']: print('root stored rotation vs identity (= rest): median %.1f° p95 %.1f° max %.1f°' % (st.median(tot['rootQ']), q(tot['rootQ'], .95), max(tot['rootQ'])))
if tot['eyeT']: print('eye_L/eye_R (rest length 0): stored |T| median %.4f max %.4f; stored Q angle median %.2f° max %.2f° (n=%d)' % (st.median(tot['eyeT']), max(tot['eyeT']), st.median(tot['eyeQ']), max(tot['eyeQ']), len(tot['eyeT'])))
