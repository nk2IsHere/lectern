"""Synthetic test vectors for the look-at rule (SP3g): solver (0x826c50 animated path, Rotate Host
Node false) -> x/y -> axis-chore times -> clip additives (head look clips from the slice glb,
eye slides from the raw-anm dumps written by la_anmdump.py).
usage: python3 -I la_vectors.py <slice dir> <eye curve dir>"""
import math, os, re, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import la_glbclip as G
SL, CD = sys.argv[1], sys.argv[2]
D = 180 / math.pi
def solve(d, c, prev=None, rate=0.0, dt=1/30):
    x, y, z = d
    hl2 = x*x + z*z
    hl = math.sqrt(hl2) if hl2 - 1e-20 >= 0 else 1.0
    dot = z / hl
    if 1 - dot < 0: dot = 1
    sx = 0 if x == 0 else (1 if x > 0 else -1)
    yaw = sx * math.acos(dot) * D
    l2 = x*x + y*y + z*z
    l = math.sqrt(l2) if l2 - 1e-20 >= 0 else 1.0
    pitch = math.asin(max(-1, min(1, y / l))) * D
    while yaw < -180: yaw += 360
    while yaw > 180: yaw -= 360
    minLR, maxLR, minUp, maxUp = c
    cy = min(max(yaw, minLR), maxLR) if minLR != maxLR else 0.0
    cp = min(max(pitch, minUp), maxUp) if minUp != maxUp else 0.0
    if rate and prev is not None:
        st = rate * dt
        cy = min(max(cy, prev[0] - st), prev[0] + st)
        cp = min(max(cp, prev[1] - st), prev[1] + st)
    def norm(a, lo, hi):
        v = ((0 if lo == 0 else (a - lo) / -lo - 1) if a < 0 else (1 if hi == 0 else a / hi))
        return max(-1, min(1, v))
    return yaw, pitch, cy, cp, norm(cy, minLR, maxLR), norm(cp, minUp, maxUp)
def curve(name, axis):
    pts = []
    for line in open(os.path.join(CD, 'curve_%s.txt' % name)):
        if ' T ' in line:
            for t, a, b, c in re.findall(r't=([\d.]+):\(([-\d.]+),([-\d.]+),([-\d.]+)\)', line):
                pts.append((float(t), (float(a), float(b), float(c))[axis]))
            break
    return pts
def interp(pts, t):
    if t <= pts[0][0]: return pts[0][1]
    for (t0, v0), (t1, v1) in zip(pts, pts[1:]):
        if t0 <= t <= t1: return v0 + (v1 - v0) * (t - t0) / (t1 - t0)
    return pts[-1][1]
js, chx = G.channels(os.path.join(SL, 'animations/skM1_jesse/skM1_minecraftGM_lookAtRightToLeft_add.glb'))
js, chy = G.channels(os.path.join(SL, 'animations/skM1_jesse/skM1_minecraftGM_lookAtDownToUp_add.glb'))
import la_bonenames as B
names, joints = B.names_for(os.path.join(SL, 'skeletons/skM1_jesse.json'))
h = {n.lower(): x['name'] for n, x in zip(names, joints)}
def rot(ch, bone, t):
    k = (h[bone], 'rotation', [a for (n, p, a) in ch if n == h[bone] and p == 'rotation' and a.endswith('#additive')][0])
    ts, vs, _ = ch[k]
    q = G.sample(ts, vs, t, True)
    ang, ax = G.aa(q)
    return '%.2f deg about (%.2f,%.2f,%.2f)' % (ang, *ax)
EX = curve('jesse_eyes_lookRightLeft_add.anm', 0)
EY = curve('jesse_eyes_lookDownUp_add.anm', 1)
HEAD = (-170, 170, -80, 80); EYE_J = (-45, 45, -20, 20)
L = 2.6666667
vecs = [('V1 ahead', (0, 0, 1)), ('V2 left 45', (1, 0, 1)), ('V3 right 45', (-1, 0, 1)),
        ('V4 up 45', (0, 1, 1)), ('V5 down 30', (0, -math.tan(math.radians(30)), 1)),
        ('V6 exactly behind', (0, 0, -1)), ('V7 just right of behind', (-0.001, 0, -1)),
        ('V8 left 10 up 5', (math.sin(math.radians(10)), math.tan(math.radians(5)), math.cos(math.radians(10))))]
for label, d in vecs:
    yaw, pitch, cy, cp, x, y = solve(d, HEAD)
    tx, ty = (x + 1) / 2 * L, (y + 1) / 2 * L
    print('%s dir=%s' % (label, tuple(round(v, 4) for v in d)))
    print('   head (limits %s): yaw %.3f pitch %.3f -> clamped (%.3f, %.3f) -> x %.4f y %.4f; X chore t %.4f, Y chore t %.4f'
          % (HEAD, yaw, pitch, cy, cp, x, y, tx, ty))
    print('      X clip: head %s | root %s ; Y clip: head %s | spine1 %s' % (rot(chx, 'head', tx), rot(chx, 'root', tx), rot(chy, 'head', ty), rot(chy, 'spine1', ty)))
    yaw, pitch, cy, cp, x, y = solve(d, EYE_J)
    fx = 0.2870478 + (0.7211201 - 0.2870478) * (x + 1) / 2
    fy = 0.4071428 + (0.5999992 - 0.4071428) * (y + 1) / 2
    print('   eyes (Jesse limits %s): clamped (%.3f, %.3f) -> x %.4f y %.4f; eye clip t RL %.4f s DU %.4f s -> Eye_l/Eye_r T = (%.4f, %.4f, 0)'
          % (EYE_J, cy, cp, x, y, fx * 2, fy * 2, interp(EX, fx * 2), interp(EY, fy * 2)))
print('V9 rate limit (Reuben eyes: 300 deg/s, dt 1/30, prev (0,0), target 45 left):', solve((1, 0, 1), (-60, 60, -50, 70), prev=(0, 0), rate=300)[2:])
print('V10 Reuben limits asymmetric: pitch -25 ->', solve((0, -math.tan(math.radians(25)), 1), (-60, 60, -50, 70))[5], ' pitch +35 ->', solve((0, math.tan(math.radians(35)), 1), (-60, 60, -50, 70))[5])
print('V11 Olivia eye limits (+-45, +-25): up 10 ->', round(solve((0, math.tan(math.radians(10)), 1), (-45, 45, -25, 25))[5], 4))
for lab, xe, ye in [('t=17.5 Jesse', -0.453, 0.478), ('t=29 Jesse', -1.0, -0.212), ('t=37 Jesse', -1.0, 0.526), ('t=26 Jesse', -1.0, -0.559)]:
    fx = 0.2870478 + (0.7211201 - 0.2870478) * (xe + 1) / 2
    fy = 0.4071428 + (0.5999992 - 0.4071428) * (ye + 1) / 2
    print('D1 %s: x %.3f y %.3f -> RL t %.4f DU t %.4f -> Eye T = (%.4f, %.4f, 0)' % (lab, xe, ye, fx*2, fy*2, interp(EX, fx*2), interp(EY, fy*2)))
