#!/usr/bin/env python3
"""Simulate one agent's Mover through a chore with the traced targeted-blocking rule
(SP3f blocking-movers research; REPORT-blocking-movers.txt on the data drive).

Rule (GameApp.exe):
  - every kind-4 `absoluteNode` reaching the agent is a Mover entry at its resource priority and
    weight w = resource contribution (0x7df970 -> 0x95fae0 -> Mover+0x70);
  - blocking tracks (resource flags 0x10) are their control animation's kind-4 absoluteNode,
    evaluated at the chore time (time-synced controller);
  - an animation clip's kind-4 absoluteNode (resource mFlags & 1 clear, 0x569bc7) is evaluated
    at the resource time (Time(t) x length); if the resource's control animation has a kind-7
    absoluteNode T (0x6ed5a6 find(name, Transform, kind 7)), the clip value is wrapped in a
    BlockingValue (0x7e07ec) and becomes T(t_chore) o clip (0x9e5110), provided T has keys,
    T is not disabled, and the agent's parent symbol (0 when unparented, 0x9e4e90) equals the
    `Chore Resource- Targeted Blocking Agent Names` value (or that property is absent);
  - nested chores: the nested agent's absoluteNode mix enters at the outer priority, weighted by
    the outer contribution, and is wrapped by the OUTER resource's T the same way
    (0x6ede50 re-runs AddToChoreInst with the outer info block);
  - Transform mixer 0x9ed610 (plain section): priority groups, weighted mean per group, the
    lowest group as base, each higher group lerped/nlerped in by g.w / maxW, output weight maxW;
  - Mover 0x7daf10: anchor <- lerp/slerp(anchor, mix, maxW) every frame; node.local = anchor.
Quaternions are Telltale (x, y, z, w), Hamilton product, right-handed Y-up frame of the data.

Usage: blocksim.py <slice dir> <chore> <agent> --stem <rig stem> [--fps 30] [--t0 0]
                   [--at t1,t2,...] [--table step] [--attached]
Prints the Mover at the --at chore times and an optional timeline table (winning source per step).
Reads the mcsm json mirror of the slice only; no game data is embedded here.
"""
import json
import math
import os
import sys

ABS = 'e469742866da9111'
NAMES = 'a0cdef2c704c1f56'
REMAP = 'd3f307f7bc0feea8'

# ---------------------------------------------------------------- math (Telltale x,y,z,w)


def qmul(a, b):
    ax, ay, az, aw = a
    bx, by, bz, bw = b
    return (aw * bx + ax * bw + ay * bz - az * by,
            aw * by - ax * bz + ay * bw + az * bx,
            aw * bz + ax * by - ay * bx + az * bw,
            aw * bw - ax * bx - ay * by - az * bz)


def qrot(q, v):  # 0x675a00: v + w*t + q x t, t = 2 q x v
    x, y, z, w = q
    tx = 2 * (y * v[2] - z * v[1])
    ty = 2 * (z * v[0] - x * v[2])
    tz = 2 * (x * v[1] - y * v[0])
    return (v[0] + w * tx + (y * tz - z * ty),
            v[1] + w * ty + (z * tx - x * tz),
            v[2] + w * tz + (x * ty - y * tx))


def compose(T, V):  # T o V  (0x9e52d5..0x9e5426)
    return (qmul(T[0], V[0]), tuple(a + b for a, b in zip(qrot(T[0], V[1]), T[1])))


def dot(a, b):
    return sum(x * y for x, y in zip(a, b))


def norm(q):
    n = math.sqrt(dot(q, q))
    return (0.0, 0.0, 0.0, 1.0) if n * n < 1e-20 else tuple(x / n for x in q)


def slerp(a, b, t):  # 0x675b10
    c = dot(a, b)
    if c < 0:
        b = tuple(-x for x in b)
        c = -c
    if 1 - c > 1e-6:
        om = math.acos(min(1.0, c))
        s0 = math.sin((1 - t) * om) / math.sin(om)
        s1 = math.sin(t * om) / math.sin(om)
    else:
        s0, s1 = 1 - t, t
    return tuple(s0 * x + s1 * y for x, y in zip(a, b))


def nlerp(a, b, s):
    sg = 1 if dot(a, b) >= 0 else -1
    return norm(tuple(sg * x + (y - sg * x) * s for x, y in zip(a, b)))


def lerp3(a, b, t):
    return tuple(x + (y - x) * t for x, y in zip(a, b))


def yaw(q):
    return math.degrees(2 * math.atan2(q[1], q[3]))


def fmt(v):
    if v is None:
        return 'none'
    q, t = v
    return 'pos (%.3f, %.3f, %.3f) yaw %.1f' % (t[0], t[1], t[2], ((yaw(q) + 180) % 360) - 180)

# ---------------------------------------------------------------- curves


def at(keys, t):
    lo, hi, found = 0, len(keys) - 1, -1
    while lo <= hi:
        mid = (lo + hi) >> 1
        if keys[mid]['mTime'] <= t:
            found, lo = mid, mid + 1
        else:
            hi = mid - 1
    return found


def evalf(keys, t):  # KeyframedValue<float> (curve.dart / 0x5bd1c0)
    if not keys:
        return 0.0
    i = at(keys, t)
    if i < 0:
        return keys[0]['mValue']
    if i >= len(keys) - 1:
        return keys[-1]['mValue']
    k0, k1 = keys[i], keys[i + 1]
    span = k1['mTime'] - k0['mTime']
    if span <= 0:
        return k1['mValue']
    v0, v1 = k0['mValue'], k1['mValue']
    if k0['mTangentMode'] == 1:
        return v0
    s = (t - k0['mTime']) / span
    m0, m1 = k0['mTangentMode'], k1['mTangentMode']
    p0 = (keys[i - 1]['mValue'] if i > 0 else v0) if m0 == 3 else v1 if m0 == 4 else 2 * v0 - v1
    p3 = (keys[i + 2]['mValue'] if i + 2 < len(keys) else v1) if m1 == 3 else v0 if m1 == 4 else 2 * v1 - v0
    s2, s3 = s * s, s * s * s
    return 0.5 * (2 * v0 + (-p0 + v1) * s + (2 * p0 - 5 * v0 + 4 * v1 - p3) * s2 + (-p0 + 3 * v0 - 3 * v1 + p3) * s3)


def tr(v):
    return (tuple(v['mValue']['mRot']), tuple(v['mValue']['mTrans']))


def cr_q(q0, q1, q2, q3, u):  # 0x677420
    a1, a2, a3 = nlerp(q0, q1, u + 1), nlerp(q1, q2, u), nlerp(q2, q3, u - 1)
    b1, b2 = nlerp(a1, a2, (u + 1) / 2), nlerp(a2, a3, u / 2)
    return norm(nlerp(b1, b2, u))


def evalT(keys, t):  # KeyframedValue<Transform> 0x5bdde0
    if not keys:
        return None
    n = len(keys)
    if t < keys[0]['mTime'] or n == 1:
        return tr(keys[0])
    if t >= keys[-1]['mTime']:
        return tr(keys[-1])
    lo = at(keys, t)
    hi = lo + 1
    a, b = keys[lo], keys[hi]
    u = (t - a['mTime']) / (b['mTime'] - a['mTime'])
    A, B = tr(a), tr(b)
    if b['mTangentMode'] in (1, 2) and a['mTangentMode'] == 2:
        return (slerp(A[0], B[0], u), lerp3(A[1], B[1], u))
    if a['mTangentMode'] == 1:
        return A

    def refl(x, y):  # reflect x about y
        return (slerp(y[0], x[0], 2.0), tuple(2 * p - q for p, q in zip(x[1], y[1])))
    p0 = B if a['mTangentMode'] == 4 else (tr(keys[lo - 1]) if lo > 0 else A) if a['mTangentMode'] == 3 else refl(A, B)
    p3 = A if b['mTangentMode'] == 4 else (tr(keys[hi + 1]) if hi + 1 < n else B) if b['mTangentMode'] == 3 else refl(B, A)
    u = min(max(u, 0.0), 1.0)
    tt = []
    for k in range(3):
        P0, P1, P2, P3 = p0[1][k], A[1][k], B[1][k], p3[1][k]
        ca = -0.5 * P0 + 1.5 * P1 - 1.5 * P2 + 0.5 * P3
        cb = P0 - 2.5 * P1 + 2 * P2 - 0.5 * P3
        cc = -0.5 * P0 + 0.5 * P2
        tt.append(((ca * u + cb) * u + cc) * u + P1)
    return (cr_q(p0[0], A[0], B[0], p3[0], u), tuple(tt))

# ---------------------------------------------------------------- chore data


def values(anim):
    out = []
    for v in ((anim or {}).get('$extra') or {}).get('values', []):
        base = v['Baseclass_AnimatedValueInterface<T>']['Baseclass_AnimationValueInterfaceBase']
        nm = base.get('mName') or {}
        out.append({'name': nm.get('name'), 'sym': nm.get('$sym'), 'flags': base.get('mFlags', 0),
                    'keys': v.get('mSamples', [])})
    return out


def ctl(r, name, kind=None):
    for v in values(r.get('mControlAnimation')):
        if (v['name'] == name or v['sym'] == name) and (kind is None or v['flags'] >> 24 == kind):
            return v
    return None


def names_prop(r):
    for p in (r.get('mResourceProperties') or {}).get('props', []):
        if (p.get('key') or {}).get('$sym') == NAMES:
            return p['value'].get('mSamples', [])
    return None


def remap_of(r):
    for p in (r.get('mResourceProperties') or {}).get('props', []):
        k = p['key']
        if k.get('$sym') == REMAP or k.get('name') == 'Chore- Agent Name Remap':
            return {a: b for a, b in p['value']['$map']}
    return {}


def set_time(x, length):  # SetTime: clamp above, fmod-wrap below 0
    if length < 0:
        return 0.0
    if length == 0:
        return x
    if x > length:
        return length
    if x < 0:
        return math.fmod(x, length) + length if math.fmod(x, length) != 0 else 0.0
    return x


class Sim:
    def __init__(self, slice_dir, stem, attached):
        self.dir, self.stem, self.attached = slice_dir, stem, attached
        self.cache = {}
        self.problems = set()

    def chore(self, name):
        if name not in self.cache:
            p = os.path.join(self.dir, 'json', 'chore', name + '.json')
            self.cache[name] = json.load(open(p)) if os.path.exists(p) else None
        return self.cache[name]

    def clip(self, name):
        key = ('clip', name)
        if key not in self.cache:
            p = os.path.join(self.dir, 'animations', self.stem, name.replace('.anm', '') + '.json')
            mv = None
            if os.path.exists(p):
                d = json.load(open(p))
                mv = [v for v in d['values'] if v.get('kind') == 'mover' and not v['flags'] & 1]
            self.cache[key] = mv
        return self.cache[key]

    def target(self, r, t):
        """The BlockingValue frame for resource r at its chore time t, or None (no wrap / gate fails)."""
        k7 = ctl(r, ABS, 7)
        if k7 is None:
            return None, 'unwrapped'
        if k7['flags'] & 1 or not k7['keys']:
            return None, 'wrap: T disabled/empty -> clip'
        names = names_prop(r)
        parent_sym = 'attached' if self.attached else '0000000000000000'
        if names is not None:
            want = evalT_u64(names, t)
            if want != parent_sym:
                return None, 'wrap: names mismatch -> clip'
        T = evalT(k7['keys'], t)
        if not k7['flags'] & 0x10000:
            return None, 'wrap: T non-additive -> identity'
        return T, 'T'

    def entries(self, chore, agent, t, depth=0):
        """Mover entries (prio, w, value, label) of `agent` in `chore` at chore time t."""
        d = self.chore(chore)
        out = []
        if d is None:
            self.problems.add('no chore ' + chore)
            return out
        rx = d['root']['$extra']
        for a in rx['agents']:
            if a['mAgentName'].lower() != agent.lower():
                continue
            for i in a['mResources']:
                r = rx['resources'][i]
                if not r['mbEnabled']:
                    continue
                nm = (r['mResName'] or {}).get('name') or (r['mResName'] or {}).get('$sym')
                cv = ctl(r, 'contribution')
                w = evalf(cv['keys'], t) if cv else 1.0
                tv = ctl(r, 'Time')
                rt = set_time(evalf(tv['keys'], t) * r['mResLength'], r['mResLength']) if tv else t
                if r['mbIsAgentResource']:
                    if r['mFlags'] & 0x10:
                        b = ctl(r, ABS, 4)
                        if b and b['keys']:
                            out.append((r['mPriority'], w, evalT(b['keys'], rt), 'blocking res %d' % i))
                    continue
                if r['mFlags'] & 1:
                    continue
                if nm.endswith('.anm'):
                    for mv in self.clip(nm) or []:
                        if mv['flags'] >> 24 != 4:
                            continue
                        if mv['flags'] & 0x10000:
                            self.problems.add('additive clip mover in ' + nm + ' (not simulated)')
                            continue
                        v = evalT(mv['value'].get('mSamples', []), rt)
                        T, why = self.target(r, t)
                        if T is not None:
                            v = compose(T, v)
                        out.append((r['mPriority'], w, v, '%s res %d [%s]' % (nm, i, why)))
                elif nm.endswith('.chore'):
                    rm = remap_of(r)
                    inner = rm.get(a['mAgentName'], a['mAgentName'])
                    nd = self.chore(nm)
                    if nd is None:
                        continue
                    names = [x['mAgentName'] for x in nd['root']['$extra']['agents']]
                    pick = next((n for n in names if n.lower() == inner.lower()), None) or \
                        next((n for n in names if n.lower() == 'default'), None)
                    if pick is None:
                        continue
                    sub = self.entries(nm, pick, rt, depth + 1)
                    if not sub:
                        continue
                    mixed = mix(sub)
                    if mixed is None:
                        continue
                    v, sw = mixed
                    T, why = self.target(r, t)
                    if T is not None:
                        v = compose(T, v)
                    if why == 'unwrapped':
                        why = 'nested mix, no T'
                    out.append((r['mPriority'], w * sw, v, '%s res %d [%s]' % (nm, i, why)))
        return out


def evalT_u64(keys, t):
    i = at(keys, t)
    return keys[max(i, 0)]['mValue'].get('$u64')


def mix(entries):
    """AnimationMixer<Transform> plain section (0x9ed610/0x9ecb30/0x9ed2d0), one weight channel."""
    if not entries:
        return None
    es = sorted(entries, key=lambda e: -e[0])
    groups = []
    maxw = 0.0
    k = 0
    while k < len(es):
        p = es[k][0]
        grp = [e for e in es[k:] if e[0] == p]
        k += len(grp)
        sw = max(sum(e[1] for e in grp), 1e-6)
        t = [0.0, 0.0, 0.0]
        q = [0.0, 0.0, 0.0, 0.0]
        for (_, w, v, _) in grp:
            s = w / sw
            sg = 1 if dot(q, v[0]) >= 0 else -1
            for j in range(3):
                t[j] += s * v[1][j]
            for j in range(4):
                q[j] += sg * s * v[0][j]
        gw = max(e[1] for e in grp)
        groups.append(((tuple(q), tuple(t)), gw, grp))
        maxw = max(maxw, gw)
        if maxw > 0.99999:
            break
    out_q, out_t = groups[-1][0]
    if len(groups) == 1:
        out_q = norm(out_q)
    else:
        for (g, gw, _) in reversed(groups[:-1]):
            f = gw / max(maxw, 1e-6)
            out_t = lerp3(out_t, g[1], f)
            out_q = nlerp(out_q, g[0], f)
    return (out_q, out_t), maxw


def winner(entries):
    live = [e for e in entries if e[1] > 1e-5]
    if not live:
        return '-'
    top = max(e[0] for e in live)
    return '; '.join('%s w=%.2f' % (e[3], e[1]) for e in live if e[0] == top)


def main():
    a = sys.argv[1:]

    def opt(n, d=None):
        if n in a:
            i = a.index(n)
            v = a[i + 1]
            del a[i:i + 2]
            return v
        return d
    stem = opt('--stem')
    fps = float(opt('--fps', '30'))
    times = [float(x) for x in (opt('--at', '') or '').split(',') if x]
    table = opt('--table')
    attached = '--attached' in a
    if attached:
        a.remove('--attached')
    slice_dir, chore, agent = a[:3]
    sim = Sim(slice_dir, stem, attached)
    d = sim.chore(chore)
    length = d['root']['mLength']
    dt = 1.0 / fps
    t = 0.0
    e0 = sim.entries(chore, agent, 0.0)
    m0 = mix(e0)
    anchor = m0[0] if m0 else ((0.0, 0.0, 0.0, 1.0), (0.0, 0.0, 0.0))
    want = sorted(times)
    nxt = float(table) if table else None
    step = float(table) if table else None
    print('# %s %s fps=%g' % (chore, agent, fps))
    while t <= length + 1e-9:
        es = sim.entries(chore, agent, t)
        m = mix(es)
        if m:
            v, w = m
            anchor = (slerp(anchor[0], v[0], w) if w < 0.99999 else v[0],
                      lerp3(anchor[1], v[1], w) if w < 0.99999 else v[1])
        if nxt is not None and t >= nxt - 1e-9:
            print('t=%6.2f  %-36s  <- %s' % (t, fmt(anchor), winner(es)))
            nxt += step
        while want and t >= want[0] - 1e-9:
            print('AT t=%.3f: %s   [mix w=%.3f; top: %s]' % (want[0], fmt(anchor), m[1] if m else 0, winner(es)))
            want.pop(0)
        t += dt
    for p in sorted(sim.problems):
        print('problem:', p)


if __name__ == '__main__':
    main()
