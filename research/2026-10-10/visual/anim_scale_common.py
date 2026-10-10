# Shared helpers for the anim translation-scale research (reads game files via the research readers in this folder,
# which stream files through the compiled `mcsm cat`; nothing is written).  Paths inside cli.py/anm.py point at a session
# scratchpad; edit them before re-running.
import sys, math
sys.path.insert(0, __file__.rsplit('/', 1)[0])
import cli, anm, cspk1, skl_s1  # noqa: E402

def qmul(a, b):
    ax, ay, az, aw = a; bx, by, bz, bw = b
    return (aw*bx + ax*bw + ay*bz - az*by, aw*by + ay*bw + az*bx - ax*bz,
            aw*bz + az*bw + ax*by - ay*bx, aw*bw - ax*bx - ay*by - az*bz)
def qconj(q): return (-q[0], -q[1], -q[2], q[3])
def qrot(q, v):  # same formula as GameApp 0x675a00: v + w*t + u x t, t = 2 u x v
    ux, uy, uz, w = q; vx, vy, vz = v
    tx, ty, tz = 2*(uy*vz - uz*vy), 2*(uz*vx - ux*vz), 2*(ux*vy - uy*vx)
    return (vx + w*tx + (uy*tz - uz*ty), vy + w*ty + (uz*tx - ux*tz), vz + w*tz + (ux*ty - uy*tx))
def vlen(v): return math.sqrt(sum(c*c for c in v))
def vadd(a, b): return tuple(x+y for x, y in zip(a, b))
def vsub(a, b): return tuple(x-y for x, y in zip(a, b))
def vscale(v, s): return tuple(x*s for x in v)

def load_skel(name='skM1_jesse.skl'):
    ents = skl_s1.parse_skl(data=cli.cat('s1', name))
    idx = {e['joint']: i for i, e in enumerate(ents)}
    return ents, idx

# The engine rule (GameApp 0x692cc0 / 0x68d4c0 / 0x68cf70): S = |mLocalPos| if > 1e-6 else 1; R = rotAdjust (identity when
# mAnimTranslationScale == (1,1,1)); local T = R * (S * Tanim); local Q = Qanim.
def bone_scale(e):
    L = vlen(e['localPos'])
    return L if L > 1e-6 else 1.0

def pose_frames(a, ents, idx):
    """Yield (time, {boneIndex: (q, t)}) per sample of the first skeleton-pose value (SPV or CSPK) of an animation."""
    for v in a['values']:
        if v['kind'] == 'SkeletonPoseValue':
            bones = [idx.get(b) for b, _ in v['bones']]
            for (t, rc, vals, tans) in v['samples']:
                yield t, {bi: (q, tr) for bi, (q, tr) in zip(bones, vals) if bi is not None}
            return
        if v['kind'] == 'CompressedSkeletonPoseKeys':
            d = cspk1.decode(v['data'])
            bones = [idx.get(b) for b in d['bones']]
            for t, pose in zip(d['times'], d['poses']):
                yield t, {bi: (q, tr) for bi, (tr, q) in zip(bones, pose) if bi is not None}
            return

def globals_(ents, local):
    """local: list of (q, t) per bone -> list of (gq, gt)."""
    G = []
    for i, e in enumerate(ents):
        q, t = local[i]
        p = e['parentIdx']
        if p < 0: G.append((q, t))
        else:
            pq, pt = G[p]
            G.append((qmul(pq, q), vadd(pt, qrot(pq, t))))
    return G
