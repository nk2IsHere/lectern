"""CPU simulation of Reuben's self-shadow at one captured frame (sp3g pig-shadow research).

Reads the research player's dumps (MCSM_SHX_DUMP: shx_<n>.json = the shadow light, each caster's fit,
its render items and skin joints; cam_<t>.json = the camera), skins Reuben's visible meshes from the
slice's rig GLB exactly as flutter_scene does (world = sum w * jointGlobal * IBM * v), ray-casts the
camera over a pixel crop, and for every visible point P with interpolated vertex normal N casts a ray
toward the light (toward = -travel, travel = the light's rot*(0,0,1), Telltale frame) through all of
Reuben's visible triangles. The stored map depth under each rule is then exact (no texels, no PCF):

  exe     first-depth: the light-facing surface nearest the light; shadowed iff t_occ > bias + slope,
          slope = D3DRS_SLOPESCALEDEPTHBIAS 1.0 x the occluder's depth slope per map texel (world units)
  exe0    as exe without the slope term
  ours    second-depth (what the x-mirrored light NDC makes flutter_scene's back-face cull keep):
          the light-back-facing surface nearest the light; shadowed iff t_occ > bias
  *_b0    the same with bias 0
  flip    exe with the travel sign flipped

occ = 0.6 * sat(N.toward) * shadowed (Light Intensity 0.6; receivers' doublesided flag 0).
Writes <out>/sim_<variant>.pgm (1 - occ over the crop, 255 = lit) and prints a vertical profile
through the torso's front face. Usage:
  python3 -I pigshadow_sim.py <rig.glb> <dump dir> <cam json> <x0> <y0> <w> <h> <out dir> [bias]
"""
import json, struct, sys, os
import numpy as np


def load_glb(path):
    b = open(path, 'rb').read()
    n = struct.unpack_from('<I', b, 12)[0]
    j = json.loads(b[20:20 + n])
    off = 20 + n
    blen = struct.unpack_from('<I', b, off)[0]
    bin_ = b[off + 8: off + 8 + blen]
    comp = {5126: ('f', 4), 5125: ('I', 4), 5123: ('H', 2), 5121: ('B', 1)}
    ncomp = {'SCALAR': 1, 'VEC2': 2, 'VEC3': 3, 'VEC4': 4, 'MAT4': 16}

    def acc(i):
        a = j['accessors'][i]
        bv = j['bufferViews'][a['bufferView']]
        fmt, sz = comp[a['componentType']]
        k = ncomp[a['type']]
        start = bv.get('byteOffset', 0) + a.get('byteOffset', 0)
        stride = bv.get('byteStride', sz * k)
        out = np.empty((a['count'], k), dtype=np.float64)
        dt = np.dtype('<' + fmt)
        raw = np.frombuffer(bin_, dtype=np.uint8)
        for r in range(a['count']):
            s = start + r * stride
            out[r] = np.frombuffer(raw[s:s + sz * k].tobytes(), dtype=dt)
        return out

    meshes = {}
    for mi, m in enumerate(j['meshes']):
        p = m['primitives'][0]
        at = p['attributes']
        meshes[m['name']] = dict(
            pos=acc(at['POSITION']), nrm=acc(at['NORMAL']),
            jnt=acc(at['JOINTS_0']).astype(int), wgt=acc(at['WEIGHTS_0']),
            idx=acc(p['indices']).astype(int).reshape(-1, 3))
    return j, meshes


def m4(lst):  # column-major storage -> numpy row-major
    return np.array(lst, dtype=np.float64).reshape(4, 4).T


def skin(mesh, mats):
    # flutter_scene imports glTF with GltfCoordinatePolicy.bakeNative: positions and normals z -> -z
    # (coordinate_policy.dart convertPosition/convertDirection), index order kept; the dumped joint
    # globals and inverse binds are in that native (flutter) frame, so mirror the raw GLB data first.
    fz = np.array([1.0, 1.0, -1.0])
    v = np.c_[mesh['pos'] * fz, np.ones(len(mesh['pos']))]
    n = mesh['nrm'] * fz
    P = np.zeros((len(v), 3)); N = np.zeros((len(v), 3))
    for k in range(4):
        J = mats[mesh['jnt'][:, k]]                      # (V,4,4)
        w = mesh['wgt'][:, k:k + 1]
        P += w * np.einsum('vij,vj->vi', J, v)[:, :3]
        N += w * np.einsum('vij,vj->vi', J[:, :3, :3], n)
    N /= np.linalg.norm(N, axis=1, keepdims=True) + 1e-30
    return P, N


def _isect(o, d, a, e1, e2, eps=1e-9):
    p = np.cross(d, e2); det = p @ e1
    ok = np.abs(det) > eps
    inv = np.where(ok, 1.0 / np.where(ok, det, 1), 0)
    s = o - a
    u = (s * p).sum(1) * inv
    q = np.cross(s, e1)
    v = (d * q).sum(1) * inv
    t = (q @ e2) * inv
    hit = ok & (u >= 0) & (v >= 0) & (u + v <= 1) & (t > 1e-6)
    return np.where(hit, t, np.inf), u, v


def ray_nearest(o, d, A, B, C):
    """Nearest hit per ray: t (inf = miss), triangle index, u, v."""
    R = len(o)
    bt = np.full(R, np.inf); bi = np.zeros(R, int); bu = np.zeros(R); bv = np.zeros(R)
    for i in range(len(A)):
        t, u, v = _isect(o, d, A[i], B[i] - A[i], C[i] - A[i])
        m = t < bt
        bt[m] = t[m]; bi[m] = i; bu[m] = u[m]; bv[m] = v[m]
    return bt, bi, bu, bv


def ray_farthest(o, d, A, B, C, groups):
    """Per ray and per triangle group (boolean masks over triangles): the largest hit t (-inf = none)
    and its triangle."""
    R = len(o)
    out = [(np.full(R, -np.inf), np.zeros(R, int)) for _ in groups]
    for i in range(len(A)):
        t, _, _ = _isect(o, d, A[i], B[i] - A[i], C[i] - A[i])
        fin = np.isfinite(t)
        for g, (bt, bi) in zip(groups, out):
            if g[i]:
                m = fin & (t > bt)
                bt[m] = t[m]; bi[m] = i
    return out


def main():
    glb, dump, camf, x0, y0, w, h, out = sys.argv[1:9]
    bias = float(sys.argv[9]) if len(sys.argv) > 9 else None
    x0, y0, w, h = int(x0), int(y0), int(w), int(h)
    os.makedirs(out, exist_ok=True)
    j, meshes = load_glb(glb)
    shx = json.load(open(sorted(f for f in [os.path.join(dump, x) for x in os.listdir(dump)] if os.path.basename(f).startswith('shx_'))[-1]))
    cam = json.load(open(camf))
    cast = next(c for c in shx['casters'] if c['agent'] == 'Reuben')
    bias = shx['bias'] if bias is None else bias
    travel = np.array(shx['direction'], dtype=np.float64)       # Telltale frame, rot*(0,0,1)
    travel /= np.linalg.norm(travel)
    texel = np.array(cast['texel'])
    joints = cast['skins'][0]['joints']
    mats = np.stack([m4(jj['global']) @ m4(jj['ibm']) for jj in joints])
    F = np.diag([1.0, 1.0, -1.0])
    tris_A = []; tris_B = []; tris_C = []; tri_nv = []; tri_mesh = []; tri_vn = []
    for it in cast['items']:
        if not it['visible']:
            continue
        m = meshes[it['node'] + '.d3dmesh']
        P, N = skin(m, mats)
        P = P @ F; N = N @ F                                       # flutter world -> Telltale world
        for a, b, c in m['idx']:
            tris_A.append(P[a]); tris_B.append(P[b]); tris_C.append(P[c])
            tri_vn.append(np.stack([N[a], N[b], N[c]]))
            tri_mesh.append(it['node'].replace('skM5_reuben_', ''))
    A = np.array(tris_A); B = np.array(tris_B); C = np.array(tris_C); VN = np.array(tri_vn)
    gn = np.cross(B - A, C - A); gn /= np.linalg.norm(gn, axis=1, keepdims=True) + 1e-30
    # orient each geometric normal outward: agree with the mean vertex normal
    sgn = np.sign((gn * VN.mean(1)).sum(1)); sgn[sgn == 0] = 1
    gn *= sgn[:, None]
    faces_light = (gn @ travel) < 0
    # occluder depth slope per texel (world units along the light) for D3DRS_SLOPESCALEDEPTHBIAS 1.0:
    # light-view basis (as fitCaster / 0x674820): zc = -travel, xc = up x zc, yc = zc x xc
    up = np.array([0, 1.0, 0]); zc = -travel; xc = np.cross(up, zc); xc /= np.linalg.norm(xc); yc = np.cross(zc, xc)
    nz = np.abs(gn @ zc) + 1e-9
    slope = np.maximum(texel[0] * np.abs(gn @ xc), texel[1] * np.abs(gn @ yc)) / nz
    # camera rays over the crop (flutter world): unproject ndc z 0 and 1
    VP = m4(cam['viewProj']); iVP = np.linalg.inv(VP)
    W, H = cam['width'], cam['height']
    xs, ys = np.meshgrid(np.arange(x0, x0 + w) + 0.5, np.arange(y0, y0 + h) + 0.5)
    ndc = np.c_[(xs.ravel() / W) * 2 - 1, 1 - (ys.ravel() / H) * 2]
    def unproj(z):
        q = np.c_[ndc, np.full(len(ndc), z), np.ones(len(ndc))] @ iVP.T
        return q[:, :3] / q[:, 3:4]
    o = unproj(0.0) @ F; e = unproj(1.0) @ F
    d = e - o; d /= np.linalg.norm(d, axis=1, keepdims=True)
    th, ti, uh, vh = ray_nearest(o, d, A, B, C)
    hit = np.isfinite(th)
    th = np.where(hit, th, 0)
    Pw = o + d * th[:, None]
    Nw = (1 - uh - vh)[:, None] * VN[ti, 0] + uh[:, None] * VN[ti, 1] + vh[:, None] * VN[ti, 2]
    Nw /= np.linalg.norm(Nw, axis=1, keepdims=True) + 1e-30
    toward = -travel
    ndl = np.clip(Nw @ toward, 0, 1)
    # shadow rays toward the light from the visible points
    sel = np.where(hit)[0]
    occ = {}
    def shadow_rays(tow, front):
        return ray_farthest(Pw[sel] + tow * 1e-5, np.repeat(tow[None], len(sel), 0), A, B, C, [front, ~front])
    (t_front, i_front), (t_back, _) = shadow_rays(toward, faces_light)
    res = {}
    res['exe'] = t_front > bias + slope[i_front]
    res['exe0'] = t_front > bias
    res['exe_b0'] = t_front > slope[i_front]
    res['ours'] = t_back > bias
    res['ours_b0'] = t_back > 1e-4
    (tff, iff), _ = shadow_rays(-toward, (gn @ -travel) < 0)
    ndl_f = np.clip(Nw @ travel, 0, 1)
    res['flip'] = tff > bias + slope[iff]
    # bias semantics changed: Light Shadow Bias read as normalized depth (x (far - near) world units)
    span = cast['far'] - cast['near']
    res['exe_bnorm'] = t_front > bias * span + slope[i_front]
    res['ours_bnorm'] = t_back > bias * span
    # how many receiver pixels (occ > 0 in exe) each variant gets different from the exe rule
    lit_side = ndl[sel] > 0
    for k, v in res.items():
        if k == 'flip':
            continue
        diff = (v != res['exe']) & lit_side
        print('variant %-10s shadowed px %6d   differs from exe on %6d px (%.2f%% of lit-side px)' % (
            k, int((v & lit_side).sum()), int(diff.sum()), 100.0 * diff.sum() / max(1, lit_side.sum())))
    meshname = np.array(tri_mesh)[ti]
    for k, s in res.items():
        img = np.ones(len(o))
        nd = ndl_f[sel] if k == 'flip' else ndl[sel]
        img[sel] = 1 - 0.6 * nd * s
        img[~hit] = 0.5
        g = (img.reshape(h, w) * 255).round().astype(np.uint8)
        with open(os.path.join(out, 'sim_%s.pgm' % k), 'wb') as f:
            f.write(b'P5 %d %d 255\n' % (w, h)); f.write(g.tobytes())
    # profile: each column through the torso front: torso pixels whose normal faces the camera
    tor = hit & (meshname == 'torso')
    print('bias %.3f travel %s texel %s' % (bias, np.round(travel, 4), np.round(texel, 5)))
    hd = [i for i in range(len(A)) if tri_mesh[i] == 'head']
    print('ndl on torso front (median): %.3f' % np.median(ndl[tor & (np.abs(Nw @ d.mean(0)) > 0.5)]) if tor.any() else '')
    np.save(os.path.join(out, 'sim_arrays.npy'), dict(Pw=Pw, Nw=Nw, hit=hit, mesh=meshname, t_front=t_front, t_back=t_back,
                                                       sel=sel, slope_front=slope[i_front], w=w, h=h, x0=x0, y0=y0), allow_pickle=True)
    for col in range(0, w, max(1, w // 8)):
        rows = [r for r in range(h) if tor[r * w + col]]
        if not rows:
            continue
        line = []
        for r in rows:
            i = r * w + col
            k = np.searchsorted(sel, i)
            if k >= len(sel) or sel[k] != i:
                continue
            line.append((r, Pw[i][1], t_front[k], t_back[k], res['exe'][k], res['ours'][k]))
        if line:
            print('col %d (x=%d): torso rows %d..%d' % (col, x0 + col, line[0][0] + y0, line[-1][0] + y0))
            for (r, y, tf, tb, se, so) in line[::max(1, len(line) // 12)]:
                print('   y=%d worldY=%.3f t_front=%.3f t_back=%.3f exe=%d ours=%d' % (r + y0, y, tf, tb, se, so))


if __name__ == '__main__':
    main()
