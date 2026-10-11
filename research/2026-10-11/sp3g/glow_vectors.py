"""Pixel-level test vectors for S1's glow chain (glow_sim.run), 1920x1080 back buffer, treehouse settings
(bloom intensity 0). Prints: unit vectors for each stage, then whole-chain profiles.
Usage: glow_vectors.py"""
import sys
import numpy as np
sys.path.insert(0, '/Users/nk2/Desktop/mcsm/research/2026-10-11/sp3g')
import glow_sim as S
W, H = 1920, 1080
np.set_printoptions(precision=5, suppress=True, linewidth=160)
print('== stage unit vectors')
for c in ((0.0, 0.0, 0.0), (1.0, 1.0, 1.0), (1.0, 0.843, 0.290), (4.0, 2.0, 0.5), (16.0, 16.0, 16.0), (20.0, 1.0, 0.0)):
    t = S.create_rgbm(np.array([[c]]))[0, 0]
    print('CreateBufferRGBM C=%s -> RGBA8 %s (bytes %s) decodes to %s' % (c, t, np.round(t * 255).astype(int), S.dec16(t[None])[0]))
for c, g in (((1.0, 0.843, 0.290), 0.25), ((1.0, 1.0, 1.0), 0.25), ((4.0, 2.0, 0.5), 1.0), ((1.0, 1.0, 1.0), 0.0)):
    C = np.tile(np.array(c), (4, 4, 1)); G = np.full((4, 4), g)
    rt2 = S.create_rgbm(C); L1 = S.prepare(rt2, S.q8(G), 1.0, 0.0, 2, 2)[0, 0]
    print('GlowPrepare uniform C=%s G=%.2f -> RT21 RGBA8 %s; level decode 2*rgb*a = %s' % (c, g, np.round(L1 * 255).astype(int), 2 * L1[:3] * L1[3]))
print('Blur H pass (downsample x2): source-texel weights relative to texel 2j: -7:1/32 -6:1/32 -3:1/8 -2:1/8 0:3/16 1:3/16 3:1/8 4:1/8 7:1/32 8:1/32; rows 2i,2i+1: 1/2 each')
print('Blur V pass (same res): row weights 0:3/8 +-1:1/8 +-2:1/8 +-3:1/32 +-4:1/32')
# check the stated H-pass weights numerically: impulse at source texel 100 of a 1-row image, target 50
src = np.zeros((2, 400, 4)); 
for k in range(400):
    src[:, k, :] = 0
wts = {}
for k in range(80, 121):
    s = np.zeros((2, 400, 4)); s[:, k, 0] = 1.0
    u, v = S.grid(200, 1)
    h = sum(w * S.sample(s, u + o / 200, v) for o, w in zip(S.OFF, S.WT))
    wts[k - 100] = h[0, 50, 0]
print('  numeric H weights for target j=50 (texel 2j=100):', {k: round(v, 5) for k, v in wts.items() if v > 1e-9})
print('== whole chain (linear sum before the final clamp, R channel; out8 = final byte)')
def run1(C, G):
    return S.run(C, G)
# 1-px sources
for c, g in ((1.0, 0.25), (4.0, 1.0), (16.0, 1.0)):
    C = np.zeros((H, W, 3)); G = np.zeros((H, W)); C[540, 960] = c; G[540, 960] = g
    r = run1(C, G); add = r['sum'][..., 0] - S.dec16(r['rt2'])[..., 0]
    print('1-px source C=%g G=%.2f at (960,540) on black: added glow at dx=0,+1,+2,+4,+8,+16 (row): %s' % (c, g, ' '.join('%.2e' % add[540, 960 + d] for d in (0, 1, 2, 4, 8, 16))))
# squares
for g, c in ((0.25, 1.0), (1.0, 1.0), (1.0, 4.0)):
    for s in (2, 8, 32, 66, 128):
        C = np.zeros((H, W, 3)); G = np.zeros((H, W)); y0, x0 = 540 - s // 2, 960 - s // 2
        C[y0:y0 + s, x0:x0 + s] = c; G[y0:y0 + s, x0:x0 + s] = g
        r = run1(C, G); lin = r['sum'][540, :, 0]; o8 = np.round(r['out'][540, :, 0] * 255).astype(int)
        edge = x0 + s
        print('square %3d px C=%g G=%.2f: centre glow add %.4f | outside d=1,2,4,8,16,32,64 px: %s | out8 %s' % (
            s, c, g, lin[960] - c * c / c if False else lin[960] - S.dec16(r['rt2'])[540, 960, 0],
            ' '.join('%.4f' % lin[edge - 1 + d] for d in (1, 2, 4, 8, 16, 32, 64)), ' '.join('%d' % o8[edge - 1 + d] for d in (1, 2, 4, 8, 16, 32, 64))))
# half plane step
for g, c in ((0.25, 1.0), (1.0, 1.0)):
    C = np.zeros((H, W, 3)); G = np.zeros((H, W)); C[:, 960:] = c; G[:, 960:] = g
    r = run1(C, G); lin = r['sum'][540, :, 0]
    print('half-plane x>=960 C=%g G=%.2f: inside d=0,8,32,128: %s | outside d=1,2,4,8,16,32,64,128: %s' % (
        c, g, ' '.join('%.4f' % lin[960 + d] for d in (0, 8, 32, 128)), ' '.join('%.4f' % lin[960 - d] for d in (1, 2, 4, 8, 16, 32, 64, 128))))
