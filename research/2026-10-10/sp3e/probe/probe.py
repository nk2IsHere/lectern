"""MCSM S1 `.probe` (LightProbeData, MSV5, mVersion 1) decoder + a port of GameApp.exe's probe sampler
and of the LightEnv part of the BufferLights fill.

Layout (GameApp.exe: serializer 0x6cd4b0, allocator 0x6cc180, sampler 0x6cc200, fill 0x980f10):
  MSV5 header (20 B) + class table (1 x 12 B)                          -- file 0x00..0x1f
  [b]String mName (u32 blockSize = 8 + len, u32 len, bytes)            -- declared member
  i32 mVersion (1), i32 mTetrahedraCount (T), i32 mProbeCount (P)      -- declared members
  raw blob, T*72 + P*80 bytes, read with one stream read (0x6cd593):
    Tetrahedra[T]   72 B: f32 mMatrix[3][4]; i32 mNeighbourIndex[4]; u16 mPointIndex[4]
    Vector3 mVertices[P]    probe positions (Telltale world space)
    Vector3 mHullRays[P]    per-probe hull ray (used only by outer cells)
    ProbeSH[P]      56 B: i16 R[9], i16 G[9], i16 B[9], 2 pad; value = i16 * 32/32767
  mPointIndex[3] == 0xffff / 0xfffe marks an outer (hull) cell: cubic / quadratic in t.

Usage:
  probe.py check  <file.probe> [...]                  layout + consistency checks
  probe.py dump   <file.probe> <out.json>             decoded probes (+tetra summary) as JSON
  probe.py sample <file.probe> x y z [--start N] [--intensity I] [--saturation S] [--tint r g b]
                  [--agent-intensity A] [--ambient r g b]   sample + BufferLights SH constants
Coordinates are Telltale world space (not the mirrored flutter_scene space).
"""
import json
import math
import struct
import sys

SH_SCALE = struct.unpack('<f', bytes.fromhex('0001803a'))[0]  # 0xc4c358 = 0.0009765923 = 32/32767
LUM = (0.30000001192092896, 0.5899999737739563, 0.10999999940395355)  # 0xc3079c, 0xc30808, 0xc474f0
FLT_MAX = 3.4028234663852886e+38  # 0xc4ab50


class Probe:
    def __init__(self, path):
        b = open(path, 'rb').read()
        self.path, self.size = path, len(b)
        assert b[:4] == b'5VSM', 'not MSV5'
        dsz, gsz, asz, n = struct.unpack_from('<4I', b, 4)
        self.classes = [struct.unpack_from('<QI', b, 20 + 12 * i) for i in range(n)]
        o = 20 + 12 * n
        assert 20 + 12 * n + dsz + gsz + asz == len(b), 'MSV5 section sizes'
        blk, ln = struct.unpack_from('<II', b, o)
        assert blk == 8 + ln
        self.name = b[o + 8:o + 8 + ln].decode('latin1')
        o += blk
        self.version, T, P = struct.unpack_from('<3i', b, o)
        o += 12
        assert self.version == 1, 'mVersion %d: legacy member path (0x6ccfb0) not implemented' % self.version
        self.T, self.P = T, P
        self.blob_off = o
        self.tet = []
        for i in range(T):
            r = struct.unpack_from('<12f4i4H', b, o + 72 * i)
            self.tet.append((r[0:12], r[12:16], r[16:20]))
        o += 72 * T
        self.pos = [struct.unpack_from('<3f', b, o + 12 * i) for i in range(P)]
        o += 12 * P
        self.ray = [struct.unpack_from('<3f', b, o + 12 * i) for i in range(P)]
        o += 12 * P
        self.sh_raw, self.pad = [], []
        for i in range(P):
            r = struct.unpack_from('<27hH', b, o + 56 * i)
            self.sh_raw.append(r[:27])
            self.pad.append(r[27])
        o += 56 * P
        self.end = o
        self.trailing = len(b) - o

    def sh(self, i):
        """9 x (r,g,b) floats for probe i, coefficient order = shader order (1, y, z, x, xy, yz, z^2*, xz, x^2-y^2)."""
        r = self.sh_raw[i]
        return [(r[k] * SH_SCALE, r[9 + k] * SH_SCALE, r[18 + k] * SH_SCALE) for k in range(9)]


# ---------------- maths helpers ----------------
def sub(a, b): return (a[0] - b[0], a[1] - b[1], a[2] - b[2])
def add(a, b): return (a[0] + b[0], a[1] + b[1], a[2] + b[2])
def mul(a, s): return (a[0] * s, a[1] * s, a[2] * s)
def dot(a, b): return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]
def cross(a, b): return (a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0])


def fdiv(a, b):
    """IEEE division as SSE divss does it (no exception on /0)."""
    if b != 0.0:
        return a / b
    if a != a or a == 0.0:
        return math.nan
    return math.copysign(math.inf, a) * math.copysign(1.0, b)


def solve_quadratic(a, b, c):
    """0x984eb0: returns (ok, r1, r2); caller pre-zeroes r1/r2 and ignores ok."""
    disc = b * b - a * 4.0 * c
    if not (disc > 0.0):
        return False, 0.0, 0.0
    sgn = 0.0 if b == 0.0 else (1.0 if b > 0.0 else -1.0)
    q = (math.sqrt(disc) * sgn + b) * -0.5
    r1 = fdiv(q, a)
    r2 = fdiv(c, q)
    return True, r1, r2


def _pow13(x):
    # MSVC pow(x, 0.3333333432674408): negative base -> NaN
    return x ** 0.3333333432674408 if x >= 0.0 else math.nan


def solve_cubic(d, c, b, a):
    """0x984f80(d, c, b, a): roots of a t^3 + b t^2 + c t + d. Returns (count, [r1, r2, r3])."""
    inv = fdiv(1.0, a)
    A, B, C = b * inv, c * inv, d * inv          # t^3 + A t^2 + B t + C
    Q = (B - A * A * (1.0 / 3.0)) * (1.0 / 3.0)
    R = (A * (2.0 / 27.0) * (A * A) - B * (A / 3.0) + C) * 0.5
    D = Q * Q * Q + R * R
    roots = [0.0, 0.0, 0.0]
    if abs(D) < 1e-6:
        if abs(R) < 1e-6:
            roots[0], n = 0.0, 1
        else:
            u = _pow13(-R)
            roots[0], roots[1], n = u * 2.0, -u, 2
    elif D < 0.0:
        s = math.sqrt(-(Q * Q * Q))
        x = fdiv(-1.0, s) * R
        th = (math.acos(x) if -1.0 <= x <= 1.0 else math.nan) * (1.0 / 3.0)
        m = math.sqrt(-Q) * 2.0
        roots[0] = math.cos(th) * m
        roots[1] = math.cos(th + 1.0471975803375244) * -m
        roots[2] = math.cos(th - 1.0471975803375244) * -m
        n = 3
    else:
        u = _pow13(math.sqrt(D) + abs(R))
        roots[0] = (fdiv(Q, u) - u) if R > 0.0 else (u - fdiv(Q, u))
        n = 1
    sh = A / 3.0
    for k in range(n):
        roots[k] -= sh
    return n, roots


def outer_poly(pr, pt, p):
    """Coefficients (t^3, t^2, t, 1) of det(q1-q0, q2-q0, p-q0) with q_i = v_i + t*ray_i (check helper)."""
    v = [pr.pos[pt[i]] for i in range(3)]
    r = [pr.ray[pt[i]] for i in range(3)]
    a0, a1, b0, b1 = sub(v[1], v[0]), sub(r[1], r[0]), sub(v[2], v[0]), sub(r[2], r[0])
    A, B, C = cross(a0, b0), add(cross(a0, b1), cross(a1, b0)), cross(a1, b1)
    c0, c1 = sub(p, v[0]), mul(r[0], -1.0)
    return (dot(C, c1), dot(C, c0) + dot(B, c1), dot(B, c0) + dot(A, c1), dot(A, c0))


def tet_weights(pr, ti, p):
    """Weights (w0..w3) of point p in tetra/outer cell ti, exactly as 0x6cc260..0x6cc83f."""
    M, nb, pt = pr.tet[ti]
    if pt[3] < 0xfffe:                                   # inner tetrahedron
        d = sub(p, pr.pos[pt[3]])
        w0 = M[0] * d[0] + M[1] * d[1] + M[2] * d[2]
        w1 = M[4] * d[0] + M[5] * d[1] + M[6] * d[2]
        w2 = M[8] * d[0] + M[9] * d[1] + M[10] * d[2]
        return (w0, w1, w2, 1.0 - w0 - w1 - w2), None
    v0, v1, v2 = pr.pos[pt[0]], pr.pos[pt[1]], pr.pos[pt[2]]
    n = cross(sub(v0, v1), sub(v1, v2))
    if 0.0 > dot(sub(p, v0), n):                         # inside the hull face -> walk to neighbour 3
        return (0.0, 0.0, 0.0, -1.0), None
    c0 = M[0] * p[0] + M[1] * p[1] + M[2] * p[2] + M[3]
    c1 = M[4] * p[0] + M[5] * p[1] + M[6] * p[2] + M[7]
    c2 = M[8] * p[0] + M[9] * p[1] + M[10] * p[2] + M[11]
    if pt[3] == 0xfffe:
        _, r1, r2 = solve_quadratic(c0, c1, c2)
        t = r1 if r1 >= 0.0 else FLT_MAX
        if r2 >= 0.0 and t - r2 >= 0.0:
            t = r2
    else:
        n_r, (r1, r2, r3) = solve_cubic(c2, c1, c0, 1.0)
        t = r1 if r1 >= 0.0 else FLT_MAX
        if r2 >= 0.0 and n_r > 1 and t - r2 >= 0.0:
            t = r2
        if r3 >= 0.0 and n_r > 2 and t - r3 >= 0.0:
            t = r3
    q0 = add(v0, mul(pr.ray[pt[0]], t))
    q1 = add(v1, mul(pr.ray[pt[1]], t))
    q2 = add(v2, mul(pr.ray[pt[2]], t))
    e1, e2, w = sub(q1, q0), sub(q2, q0), sub(p, q0)
    d11, d12, d22 = dot(e1, e1), dot(e2, e1), dot(e2, e2)
    dw1, dw2 = dot(w, e1), dot(w, e2)
    inv = fdiv(1.0, d22 * d11 - d12 * d12)
    b1 = (dw1 * d22 - dw2 * d12) * inv
    b2 = (dw2 * d11 - dw1 * d12) * inv
    return (1.0 - b1 - b2, b1, b2, 0.0), t


def sample(pr, p, start=0):
    """Port of LightProbeData sampler 0x6cc200. Returns dict with sh (9 x rgb), weights, tetra, steps."""
    cur = start if 0 <= start < pr.T else 0
    prev, it = cur, 0
    w = (0.0, 0.0, 0.0, 0.0)
    t = None
    while it < pr.T:
        w, t = tet_weights(pr, cur, p)
        if w[0] >= 0 and w[1] >= 0 and w[2] >= 0 and w[3] >= 0:
            break
        nb = pr.tet[cur][1]
        if w[1] > w[0] and w[2] > w[0] and w[3] > w[0]:
            nxt = nb[0]
        elif w[2] > w[1] and w[3] > w[1]:
            nxt = nb[1]
        elif w[3] > w[2]:
            nxt = nb[2]
        else:
            nxt = nb[3]
        if nxt == prev:
            break
        prev, cur, it = cur, nxt, it + 1
    else:
        pass  # exe: falls through with cur = last neighbour and the previous weights
    M, nb, pt = pr.tet[cur]
    nv = 3 if pt[3] >= 0xfffe else 4
    sh = [[0.0, 0.0, 0.0] for _ in range(9)]
    for i in range(nv):
        wi = (w[i] if w[i] >= 0.0 else 0.0) * SH_SCALE   # comiss/jae: NaN -> 0
        r = pr.sh_raw[pt[i]]
        for k in range(9):
            sh[k][0] += r[k] * wi
            sh[k][1] += r[9 + k] * wi
            sh[k][2] += r[18 + k] * wi
    return {'sh': sh, 'weights': list(w), 'tetra': cur, 'steps': it, 'outer': nv == 3, 't': t,
            'points': list(pt[:nv])}


def lightenv_constants(sh, intensity=1.0, saturation=1.0, tint=(1.0, 1.0, 1.0), agent_intensity=1.0,
                       ambient=(0.0, 0.0, 0.0), other_sh=None, sh_min=(0.0, 0.0, 0.0)):
    """BufferLights SH part as 0x980f10 builds it (LightEnv probe block 0x98207b..0x982986, DC ambient
    0x982ad4..0x982c26). other_sh: SH accumulated from lights folded in by 0x9f3070 (default none).
    Returns sSHParam0..8 (rgb), sSHMin, sLightReflectionSHParams."""
    I = intensity * agent_intensity
    acc = [list(c) for c in (other_sh or [[0.0] * 3] * 9)]
    for k in range(9):
        r, g, b = sh[k]
        L = r * LUM[0] + g * LUM[1] + b * LUM[2]
        acc[k][0] += ((r - L) * saturation + L) * tint[0] * I
        acc[k][1] += ((g - L) * saturation + L) * tint[1] * I
        acc[k][2] += ((b - L) * saturation + L) * tint[2] * I
    refl = [(sh[k][0] * LUM[0] + sh[k][1] * LUM[1] + sh[k][2] * LUM[2]) * I for k in range(4)]
    for c in range(3):
        acc[0][c] += ambient[c]
    smin = [min(sh_min[c], ambient[c]) for c in range(3)]
    return {'sSHParam': acc, 'sSHMin': smin, 'sLightReflectionSHParams': refl}


def eval_shader(C, smin, n):
    """ps 143 (mesh_char): c5 + c6 y + c7 z + c8 x + c9 xy + c10 yz + c11 z^2 + c12 xz + c13 (x^2-y^2), max c14."""
    x, y, z = n
    basis = (1.0, y, z, x, x * y, y * z, z * z, x * z, x * x - y * y)
    return [max(sum(C[k][c] * basis[k] for k in range(9)), smin[c]) for c in range(3)]


# ---------------- checks ----------------
def check(pr):
    out = {'file': pr.path, 'size': pr.size, 'name': pr.name, 'version': pr.version,
           'classes': ['%016x/%08x' % c for c in pr.classes],
           'tetrahedraCount': pr.T, 'probeCount': pr.P, 'blobOffset': pr.blob_off,
           'blobBytes': pr.end - pr.blob_off, 'expectedBlob': pr.T * 72 + pr.P * 80,
           'trailingBytes': pr.trailing}
    inner = outer3 = outer2 = 0
    bad_idx = bad_nb = 0
    max_inv_err = 0.0
    max_col3 = 0.0
    nb_neg = 0
    recip_bad = 0
    outer_poly_err = 0.0
    import random
    rnd = random.Random(1)
    for ti, (M, nb, pt) in enumerate(pr.tet):
        k = 3 if pt[3] >= 0xfffe else 4
        if any(pt[i] >= pr.P for i in range(k)):
            bad_idx += 1
        for j in range(4):
            if nb[j] < 0:
                nb_neg += 1
            elif nb[j] >= pr.T:
                bad_nb += 1
            elif ti not in pr.tet[nb[j]][1]:
                recip_bad += 1
        if k == 4:
            inner += 1
            v3 = pr.pos[pt[3]]
            E = [sub(pr.pos[pt[i]], v3) for i in range(3)]
            for r in range(3):
                for c in range(3):
                    val = M[4 * r] * E[c][0] + M[4 * r + 1] * E[c][1] + M[4 * r + 2] * E[c][2]
                    max_inv_err = max(max_inv_err, abs(val - (1.0 if r == c else 0.0)))
                max_col3 = max(max_col3, abs(M[4 * r + 3]))
        else:
            if pt[3] == 0xffff:
                outer3 += 1
            else:
                outer2 += 1
            # outer cell: stored rows (linear in p) vs. det(q1-q0, q2-q0, p-q0), q_i = v_i + t*ray_i
            if ti % 7 == 0:
                for _ in range(2):
                    p = tuple(pr.pos[pt[0]][a] + rnd.uniform(-20.0, 20.0) for a in range(3))
                    k = outer_poly(pr, pt, p)
                    c = [M[0] * p[0] + M[1] * p[1] + M[2] * p[2] + M[3], M[4] * p[0] + M[5] * p[1] + M[6] * p[2] + M[7],
                         M[8] * p[0] + M[9] * p[1] + M[10] * p[2] + M[11]]
                    exp = [k[1] / k[0], k[2] / k[0], k[3] / k[0]] if pt[3] == 0xffff else list(k[1:])
                    err = max(abs(c[j] - exp[j]) for j in range(3)) / max(1.0, max(abs(x) for x in exp))
                    outer_poly_err = max(outer_poly_err, err)
    xs = [p[0] for p in pr.pos]; ys = [p[1] for p in pr.pos]; zs = [p[2] for p in pr.pos]
    dc = [pr.sh(i)[0] for i in range(pr.P)]
    rl = [math.sqrt(dot(r, r)) for r in pr.ray]
    out.update({'innerTetra': inner, 'outerCubic(0xffff)': outer3, 'outerQuadratic(0xfffe)': outer2,
                'pointIndexOutOfRange': bad_idx, 'neighbourOutOfRange': bad_nb, 'neighbourNegative': nb_neg,
                'neighbourNotReciprocal': recip_bad,
                'innerMatrixInverseMaxErr': max_inv_err, 'innerMatrixCol3MaxAbs': max_col3,
                'outerPolyRelErrMax(sampled)': outer_poly_err,
                'probeBoundsMin': [min(xs), min(ys), min(zs)], 'probeBoundsMax': [max(xs), max(ys), max(zs)],
                'hullRayLen[min,max]': [min(rl), max(rl)],
                'hullRaysNonZero': sum(1 for x in rl if x > 0),
                'shPadNonZero': sum(1 for x in pr.pad if x),
                'shRawMinMax': [min(min(r) for r in pr.sh_raw), max(max(r) for r in pr.sh_raw)],
                'dcMean': [sum(c[j] for c in dc) / len(dc) for j in range(3)],
                'dcMin': [min(c[j] for c in dc) for j in range(3)], 'dcMax': [max(c[j] for c in dc) for j in range(3)]})
    return out


def main(argv):
    if len(argv) < 3:
        print(__doc__); return 2
    cmd = argv[1]
    if cmd == 'check':
        for f in argv[2:]:
            print(json.dumps(check(Probe(f)), indent=1))
        return 0
    if cmd == 'dump':
        pr = Probe(argv[2])
        d = {'source': argv[2].rsplit('/', 1)[-1], 'name': pr.name, 'version': pr.version,
             'tetrahedraCount': pr.T, 'probeCount': pr.P, 'shScale': SH_SCALE,
             'shOrder': ['1', 'y', 'z', 'x', 'xy', 'yz', 'z2 (shader) / 3z2-1 (CPU light proj)', 'xz', 'x2-y2'],
             'probes': [{'i': i, 'pos': pr.pos[i], 'hullRay': pr.ray[i],
                         'sh': [[round(v, 7) for v in c] for c in pr.sh(i)]} for i in range(pr.P)],
             'tetrahedra': [{'m': list(M), 'nb': list(nb), 'pt': list(pt)} for (M, nb, pt) in pr.tet]}
        with open(argv[3], 'w') as f:
            json.dump(d, f, separators=(',', ':'))
        print('wrote', argv[3], pr.P, 'probes', pr.T, 'tetrahedra')
        return 0
    if cmd == 'sample':
        pr = Probe(argv[2])
        p = tuple(float(v) for v in argv[3:6])
        opts = {'start': 0, 'intensity': 1.0, 'saturation': 1.0, 'tint': (1.0, 1.0, 1.0), 'agent-intensity': 1.0,
                'ambient': (0.0, 0.0, 0.0)}
        a = argv[6:]
        i = 0
        while i < len(a):
            k = a[i][2:]
            if k in ('tint', 'ambient'):
                opts[k] = tuple(float(v) for v in a[i + 1:i + 4]); i += 4
            elif k == 'start':
                opts[k] = int(a[i + 1]); i += 2
            else:
                opts[k] = float(a[i + 1]); i += 2
        s = sample(pr, p, opts['start'])
        c = lightenv_constants(s['sh'], opts['intensity'], opts['saturation'], opts['tint'], opts['agent-intensity'],
                               opts['ambient'])
        res = {'point': p, 'sample': s, 'constants': c,
               'eval': {name: eval_shader(c['sSHParam'], c['sSHMin'], n) for name, n in
                        (('+y', (0, 1, 0)), ('-y', (0, -1, 0)), ('+x', (1, 0, 0)), ('-x', (-1, 0, 0)),
                         ('+z', (0, 0, 1)), ('-z', (0, 0, -1)))}}
        print(json.dumps(res, indent=1))
        return 0
    print(__doc__); return 2


if __name__ == '__main__':
    sys.exit(main(sys.argv))
