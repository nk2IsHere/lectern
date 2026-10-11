"""Compare glow-pipeline variants against the footage halo above the sun (ep101 footage t=376.5, column x=1895,
sun top edge at y=306). Variants: A = traced (L1 unblurred, channel-wise blur of RGBM), B = pass 3 also run
(L1 blurred in place), C = blur of decoded linear values (no RGBM nonlinearity), D = no glow.
Usage: glow_variants.py <footage column dump from glow_profile.py: 'y R G B' lines>"""
import sys
import numpy as np
sys.path.insert(0, '/Users/nk2/Desktop/mcsm/research/2026-10-11/sp3g')
import glow_sim as S
foot = {}
for ln in open(sys.argv[1]):
    p = ln.split()
    if len(p) == 4: foot[int(p[0])] = [float(x) for x in p[1:]]
W, H = 1920, 1080
sky = np.array([183, 165, 255]) / 255.0
ring = [np.array(c) / 255.0 for c in ((255, 215, 74), (255, 242, 167), (255, 255, 214))]
C = np.tile(sky, (H, W, 1)); G = np.zeros((H, W)); x0, y0, n = 1855, 306, 66
for y in range(y0, y0 + n):
    for x in range(x0, min(x0 + n, W)):
        i = min((y - y0) * 8 // n, 7); j = min((x - x0) * 8 // n, 7)
        C[y, x] = ring[min(i, j, 7 - i, 7 - j, 2)]; G[y, x] = 0.25
def variant(kind):
    rt2 = S.create_rgbm(C); gq = S.q8(G)
    dims = [(int(W * f), int(H * f)) for f in (0.5, 0.25, 0.125, 0.0625)]
    if kind == 'C':
        u, v = S.grid(*dims[0]); c = S.dec16(S.sample(rt2, u, v)); g = S.sample(gq[..., None], u, v)[..., 0]
        L1 = np.concatenate([c * g[..., None], np.full(g.shape + (1,), 0.5)], -1)  # store linear, a=.5 so 2*rgb*a = rgb
        Ls = [L1]
        for d in dims[1:]: Ls.append(S.blur(Ls[-1], *d, store=lambda x: x))
    else:
        L1 = S.prepare(rt2, gq, 1.0, 0.0, *dims[0])
        if kind == 'B': L1 = S.q8(S.blur(L1, *dims[0], store=lambda x: x))
        Ls = [L1]
        for d in dims[1:]: Ls.append(S.blur(Ls[-1], *d))
    if kind == 'D': return S.postcolor(rt2)
    o2, _ = S.combine(rt2, Ls, W, H)
    return S.postcolor(o2)
print('# column x=1895; d = 306 - y (px above the sun edge); footage R,G vs variants R,G (8-bit)')
res = {k: np.round(variant(k) * 255) for k in 'ABCD'}
err = {k: [] for k in 'ABCD'}
for y in range(270, 306):
    f = foot.get(y)
    row = '%3d d=%2d foot %5.1f %5.1f |' % (y, 306 - y, f[0], f[1])
    for k in 'ABCD':
        r, g = res[k][y, 1895, 0], res[k][y, 1895, 1]; err[k].append(((r - f[0]) ** 2 + (g - f[1]) ** 2) / 2)
        row += ' %s %3d %3d |' % (k, r, g)
    print(row)
for k in 'ABCD': print('variant %s RMS (R,G, d=1..36) = %.2f' % (k, np.sqrt(np.mean(err[k]))))
