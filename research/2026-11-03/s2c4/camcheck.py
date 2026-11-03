# camcheck.py <slice> <chore time>...: cam_cutsceneChore's absoluteNode in
# cs_Enter_1 by the S1 rules (formats/telltale/chore-values.md) at a chore
# time, and the drift additive's rotation at that time and a frame either
# side, for comparison with the exe's camera (treasure-probe-timer-cam.txt).
import json, math, struct, sys
S = sys.argv[1]
f32 = lambda x: struct.unpack('f', struct.pack('f', x))[0]
ex = json.load(open(S + '/json/chore/env_orderHallTreasureRoom_intro_cs_Enter_1.chore.json'))['root']['$extra']
cam = [v for v in ex['resources'][1]['mControlAnimation']['$extra']['values'] if v['$type'] == 'KeyframedValue<Transform>'][0]['mSamples']
drift = json.load(open(S + '/animations/_props/cam_cutscene_driftMocap_add.json'))['values'][0]['value']['mSamples']
def dot(a, b): return sum(x * y for x, y in zip(a, b))
def norm(q):
    n = math.sqrt(dot(q, q)); return [x / n for x in q]
def nlerp(a, b, u):
    if dot(a, b) < 0: b = [-x for x in b]
    return norm([x + (y - x) * u for x, y in zip(a, b)])
def slerp(a, b, u):
    d = dot(a, b)
    if d < 0: b = [-x for x in b]; d = -d
    if d > 0.9999: return [x + (y - x) * u for x, y in zip(a, b)]
    th = math.acos(d); s = math.sin(th)
    return [(math.sin((1 - u) * th) * x + math.sin(u * th) * y) / s for x, y in zip(a, b)]
def mul(a, b):
    ax, ay, az, aw = a; bx, by, bz, bw = b
    return [aw*bx + ax*bw + ay*bz - az*by, aw*by - ax*bz + ay*bw + az*bx, aw*bz + ax*by - ay*bx + az*bw, aw*bw - ax*bx - ay*by - az*bz]
def catmull_q(p0, p1, p2, p3, u):
    # the nlerp pyramid (Barry-Goldman) of uniform Catmull-Rom
    a1 = nlerp(p0, p1, u + 1); a2 = nlerp(p1, p2, u); a3 = nlerp(p2, p3, u - 1)
    b1 = nlerp(a1, a2, (u + 1) / 2); b2 = nlerp(a2, a3, u / 2)
    return nlerp(b1, b2, u)
def base(t):
    i = max(k for k in range(len(cam)) if cam[k]['mTime'] <= t)
    lo, hi = cam[i], cam[i + 1]
    u = (t - lo['mTime']) / (hi['mTime'] - lo['mTime'])
    q1, q2 = lo['mValue']['mRot'], hi['mValue']['mRot']
    t1, t2 = lo['mValue']['mTrans'], hi['mValue']['mTrans']
    p0q = cam[i - 1]['mValue']['mRot'] if lo['mTangentMode'] == 3 and i > 0 else slerp(q2, q1, 2)
    p0t = cam[i - 1]['mValue']['mTrans'] if lo['mTangentMode'] == 3 and i > 0 else [2 * a - b for a, b in zip(t1, t2)]
    p3q = slerp(q1, q2, 2); p3t = [2 * b - a for a, b in zip(t1, t2)]
    tt = [0.5 * ((2 * b) + (-a + c) * u + (2 * a - 5 * b + 4 * c - d) * u * u + (-a + 3 * b - 3 * c + d) * u ** 3) for a, b, c, d in zip(p0t, t1, t2, p3t)]
    return tt, catmull_q(p0q, q1, q2, p3q, u)
def driftq(t):
    i = max(k for k in range(len(drift)) if drift[k]['mTime'] <= t)
    lo, hi = drift[i], drift[i + 1]
    u = (t - lo['mTime']) / (hi['mTime'] - lo['mTime'])
    return slerp(lo['mValue']['mRot'], hi['mValue']['mRot'], u)
for t in [float(x) for x in sys.argv[2:]]:
    tr, q = base(t)
    print('t %.5f base T %s Q %s' % (t, ['%.7g' % x for x in tr], ['%.7g' % x for x in q]))
    for dt_ in (t, t - 1/30, t + 1/30):
        dq = driftq(dt_)
        print('   drift@%.4f  base*drift %s  drift*base %s' % (dt_, ['%.7g' % x for x in mul(q, dq)], ['%.7g' % x for x in mul(dq, q)]))
