"""compare.py <gdb.log>: GameApp.exe's scaled additive rotations (addslerp.gdb's
IN/OUT pairs whose a is the identity) against the port's two forms: the slerp formula with the lerp
near the identity (JointOps.slerpScales, exact rule) and the axis-angle form
(the rule off). Prints, per form, how many pairs match within 0, 4 and 64
float32 ulps and the worst angle between the port's and the exe's results."""
import math
import struct
import sys

import numpy as np


def f(h):
    return struct.unpack('<f', struct.pack('<I', int(h, 16)))[0]


def r32(x):
    return float(np.float32(x))


def exact(q, w):
    x, y, z, qw = q
    if qw < 0:
        x, y, z, qw = -x, -y, -z, -qw
    if x * x + y * y + z * z < 1e-20:
        return (0.0, 0.0, 0.0, 1.0)
    if not (1 - qw > 1e-6):
        a, b = 1 - w, w
    else:
        t = math.acos(qw)
        s = math.sin(t)
        a, b = math.sin((1 - w) * t) / s, math.sin(w * t) / s
    return (r32(x * b), r32(y * b), r32(z * b), r32(a + qw * b))


def axis_angle(q, w):
    x, y, z, qw = q
    if qw < 0:
        x, y, z, qw = -x, -y, -z, -qw
    c = max(-1.0, min(1.0, qw))
    ang = 2 * math.acos(c)
    sh = math.sqrt(max(0.0, 1 - qw * qw))
    if sh < 1e-7:
        return (0.0, 0.0, 0.0, 1.0)
    k = 1.0 / sh
    ax, ay, az = r32(x * k), r32(y * k), r32(z * k)
    ln = math.sqrt(az * az + ay * ay + ax * ax)
    rad = ang * w
    hs = math.sin(rad * 0.5) / ln
    return (r32(ax * hs), r32(ay * hs), r32(az * hs), r32(math.cos(rad * 0.5)))


def ulps(a, b):
    ia = np.array(a, dtype=np.float32).view(np.int32).astype(np.int64)
    ib = np.array(b, dtype=np.float32).view(np.int32).astype(np.int64)
    ia = np.where(ia < 0, -(ia & 0x7fffffff), ia)
    ib = np.where(ib < 0, -(ib & 0x7fffffff), ib)
    return int(np.abs(ia - ib).max())


def angle(a, b):
    d = abs(sum(x * y for x, y in zip(a, b)))
    n = math.sqrt(sum(x * x for x in a) * sum(y * y for y in b))
    return 2 * math.acos(min(1.0, d / n)) if n > 0 else 0.0


pairs, cur = [], None
for line in open(sys.argv[1]):
    p = line.split()
    if p[:1] == ['IN']:
        # IN ret=<caller> a=<4 words> q=<4 words> w=<word>; a is the identity.
        a = [f(p[2][2:])] + [f(v) for v in p[3:6]]
        cur = (p[1][4:], [f(p[6][2:])] + [f(v) for v in p[7:10]], f(p[10][2:])) if a == [0, 0, 0, 1] else None
    elif p[:1] == ['OUT'] and cur:
        pairs.append((*cur, [f(v) for v in p[1:5]]))
        cur = None
callers = {}
for p in pairs:
    callers[p[0]] = callers.get(p[0], 0) + 1
print('pairs from the identity', len(pairs), 'by caller (return address)', callers)
ws = sorted({p[2] for p in pairs})
print('weights', len(ws), 'distinct, from', ws[0] if ws else None, 'to', ws[-1] if ws else None)
tiny = [p for p in pairs if abs(p[1][3]) == 1.0 and any(p[1][:3])]
print('rotations whose w is exactly 1 in float32 (tiny ones):', len(tiny))
for name, form in (('slerp formula', exact), ('axis-angle', axis_angle)):
    u = [ulps(form(q, w), out) for _, q, w, out in pairs]
    a = [angle(form(q, w), out) for _, q, w, out in pairs]
    ut = [ulps(form(q, w), out) for _, q, w, out in tiny]
    print('%-14s within 0/4/64 ulps: %d/%d/%d of %d; worst %.3g rad; tiny ones within 4 ulps: %d of %d'
          % (name, sum(x == 0 for x in u), sum(x <= 4 for x in u), sum(x <= 64 for x in u), len(u),
             max(a) if a else 0, sum(x <= 4 for x in ut), len(ut)))
