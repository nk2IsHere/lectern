"""Fit S1's traced glow chain (glow_sim.py) to the ep101 footage halo around the sun at t=376.5.
Scene model (1920x1080, display space): flat sky (183,165,255); the sun as obj_sunA's 8x8 rings (texel 8.25 px)
in the region x >= 1853.85, top(x) <= y < 374.5 with top(x) = 309.45 - 0.0917 (x - 1856) (measured edges);
dark window frame x < 1840 and dark beam y >= 374.5 (mask 0). Glow mask G = k * 0.25 on the sun.
Compares footage vs model R,G (B saturates in the sky) in two sky regions: above the sun and the strip left of it.
Usage: glow_fit.py <footage rgb24 1920x1080 raw frame> [--out <txt>] [--scales]"""
import sys
import numpy as np
sys.path.insert(0, '/Users/nk2/Desktop/mcsm/research/2026-10-11/sp3g')
import glow_sim as S
W, H = 1920, 1080
F = np.fromfile(sys.argv[1], np.uint8).reshape(H, W, 3).astype(float)
sky = np.array([183, 165, 255]) / 255.0
frame_c = np.array([13, 16, 17]) / 255.0
beam_c = np.array([45, 30, 12]) / 255.0
ring = [np.array(c) / 255.0 for c in ((255, 215, 74), (255, 242, 167), (255, 255, 214))]
X0, TEX = 1853.85, 8.25
def top(x): return 309.45 - 0.0917 * (x - 1856.0)
def scene(k=1.0, ss=4, sc=1.0):
    """Supersampled coverage of the sun / frame / beam at render scale sc (render size = sc x 1920x1080;
    geometry is given in 1080p units) -> C (HxWx3), G (HxW)."""
    Wr, Hr = int(round(W * sc)), int(round(H * sc))
    C = np.tile(sky, (Hr, Wr, 1)); G = np.zeros((Hr, Wr))
    y0, y1, x0 = int(240 * sc), int(390 * sc), int(1800 * sc)
    ys, xs = np.mgrid[y0:y1, x0:Wr]
    acc = np.zeros(ys.shape + (3,)); gacc = np.zeros(ys.shape)
    for sy in range(ss):
        for sx in range(ss):
            py = (ys + (sy + 0.5) / ss) / sc; px = (xs + (sx + 0.5) / ss) / sc
            c = np.tile(sky, ys.shape + (1,)); g = np.zeros(ys.shape)
            sun = (px >= X0) & (py >= top(px)) & (py < 374.5)
            i = np.clip(((py - top(px)) / TEX).astype(int), 0, 7); j = np.clip(((px - X0) / TEX).astype(int), 0, 7)
            r = np.minimum(np.minimum(i, j), np.minimum(7 - i, 7 - j)).clip(0, 2)
            for q in range(3): c[sun & (r == q)] = ring[q]
            g[sun] = 0.25 * k
            c[px < 1840] = frame_c; c[py >= 374.5] = beam_c; g[(px < 1840) | (py >= 374.5)] = 0
            acc += c; gacc += g
    C[y0:y1, x0:Wr] = acc / ss ** 2; G[y0:y1, x0:Wr] = gacc / ss ** 2
    return C, G
def down(img, sc, oy=(240, 390), ox=(1800, 1920)):
    """Area-average a render at scale sc back to 1920x1080, computed only in the output crop oy x ox
    (the fit regions); the rest of the returned frame is 0."""
    if sc == 1.0: return img
    Hr, Wr = img.shape[:2]
    def axis_matrix(o0, o1, n_out, n_in):
        e = np.linspace(0, n_in, n_out + 1); M = np.zeros((o1 - o0, n_in))
        for o in range(o0, o1):
            a, b = e[o], e[o + 1]
            for i in range(int(np.floor(a)), min(int(np.ceil(b)), n_in)):
                M[o - o0, i] = max(0.0, min(b, i + 1) - max(a, i))
            M[o - o0] /= M[o - o0].sum()
        return M
    My = axis_matrix(oy[0], oy[1], H, Hr); Mx = axis_matrix(ox[0], ox[1], W, Wr)
    out = np.zeros((H, W, img.shape[2]))
    t = (My @ img.reshape(Hr, -1)).reshape(My.shape[0], Wr, -1)
    out[oy[0]:oy[1], ox[0]:ox[1]] = np.einsum('oxc,px->opc', t, Mx, optimize=True)
    return out
REG_TOP = [(y, x) for x in range(1858, 1920) for y in range(262, int(top(x)) - 1)]
REG_LEFT = [(y, x) for x in range(1845, 1852) for y in range(296, 350)]
def score(img8, reg):
    d = np.array([img8[y, x, :2] - F[y, x, :2] for y, x in reg])
    return np.sqrt((d ** 2).mean()), d.mean()
def run_variant(kind, k=1.0, sc=1.0):
    C, G = scene(k, sc=sc)
    Wn, Hn = C.shape[1], C.shape[0]
    if kind == 'none':
        return np.round(down(S.postcolor(S.create_rgbm(C)), sc) * 255)
    if kind == 'traced':
        return np.round(down(S.run(C, G)['out'], sc) * 255)
    rt2 = S.create_rgbm(C); gq = S.q8(G)
    dims = [(int(Wn * f), int(Hn * f)) for f in (0.5, 0.25, 0.125, 0.0625)]
    L1 = S.prepare(rt2, gq, 1.0, 0.0, *dims[0])
    if kind == 'pass3':      # L1 also blurred in place (pass 3 run)
        L1 = S.q8(S.blur(L1, *dims[0], store=lambda x: x))
    if kind == 'linearblur':  # blur the decoded value instead of the stored RGBM channels
        dec = 2 * L1[..., :3] * L1[..., 3:4]
        Ls = [L1]; cur = np.concatenate([dec / 2, np.ones(dec.shape[:2] + (1,))], -1)
        for d in dims[1:]:
            cur = S.blur(cur, *d); Ls.append(cur)
    elif kind == 'bbtexel':  # blur offsets in back-buffer texels (sBackbufferParams = 1/1920 hypothesis)
        Ls = [L1]
        for d in dims[1:]:
            u, v = S.grid(*d); src = Ls[-1]
            h = sum(w * S.sample(src, u + o / Wn, v) for o, w in zip(S.OFF, S.WT)); h = S.f16(h)
            Ls.append(S.f16(sum(w * S.sample(h, u, v + o / Hn) for o, w in zip(S.OFF, S.WT))))
    elif kind == 'levels8':  # GlowBlur2x..4x stored RGBA8 (caps bit 18 clear) instead of RGBA16F
        Ls = [L1]
        for d in dims[1:]: Ls.append(S.blur(Ls[-1], *d, store=S.q8))
    else:
        Ls = [L1]
        for d in dims[1:]: Ls.append(S.blur(Ls[-1], *d))
    o2, _ = S.combine(rt2, Ls, Wn, Hn)
    return np.round(down(S.postcolor(o2), sc) * 255)
if __name__ == '__main__':
    out = open(sys.argv[sys.argv.index('--out') + 1], 'w') if '--out' in sys.argv else sys.stdout
    def p(*a): print(*a, file=out, flush=True)
    p('# footage', sys.argv[1], '| regions: top %d px, left %d px | RMS and mean (model - footage) over R,G' % (len(REG_TOP), len(REG_LEFT)))
    res = {}
    for kind in [a for a in sys.argv[sys.argv.index('--kinds') + 1].split(',')] if '--kinds' in sys.argv else ('none', 'traced', 'pass3', 'linearblur', 'bbtexel', 'levels8'):
        img = run_variant(kind); res[kind] = img
        (rt, mt), (rl, ml) = score(img, REG_TOP), score(img, REG_LEFT)
        p('%-11s top RMS %5.2f mean %+5.2f | left RMS %5.2f mean %+5.2f' % (kind, rt, mt, rl, ml))
    p('# glow gain k (mask = 0.25 k), traced chain')
    for k in (() if '--kinds' in sys.argv else (0.5, 0.75, 0.875, 1.0, 1.25, 1.5)):
        img = run_variant('traced', k)
        (rt, mt), (rl, ml) = score(img, REG_TOP), score(img, REG_LEFT)
        p('k=%.3f      top RMS %5.2f mean %+5.2f | left RMS %5.2f mean %+5.2f' % (k, rt, mt, rl, ml))
    if '--scales' in sys.argv:
        p('# render scale (game render height / 1080; output area-downsampled to 1080p), traced chain, k=1 and k=0.875')
        for sc in (1.0, 1.25, 4.0 / 3.0, 1.5, 2.0):
            for k in (1.0, 0.875):
                img = run_variant('traced', k, sc)
                (rt, mt), (rl, ml) = score(img, REG_TOP), score(img, REG_LEFT)
                p('sc=%.3f k=%.3f top RMS %5.2f mean %+5.2f | left RMS %5.2f mean %+5.2f' % (sc, k, rt, mt, rl, ml))
                res['sc%.2f_k%.3f' % (sc, k)] = img
    p('# column x=1895 above the sun (footage R | traced R | none R), d = px above the top edge')
    for y in range(268, 306):
        p('y=%d d=%4.1f  foot %3d  traced %3d  none %3d' % (y, top(1895) - y, F[y, 1895, 0], res['traced'][y, 1895, 0], res['none'][y, 1895, 0]))
    p('# row y=330 left of the sun (footage R | traced R | none R)')
    for x in range(1840, 1856):
        p('x=%d  foot %3d  traced %3d  none %3d' % (x, F[330, x, 0], res['traced'][330, x, 0], res['none'][330, x, 0]))
