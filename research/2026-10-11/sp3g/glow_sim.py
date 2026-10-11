"""Reference model of S1's glow pipeline at render quality level 0 (PC default "Render Quality" 7), as traced in
REPORT-glow.txt. Pure numpy; every step names its exe/shader source.

  scene HDR C (RGBA16F BackBufferHDR, RT1) + glow mask G (GBuffer0.a, ARGB8, RT4)
  pass 21 FX_CreateBufferRGBM  (ps 5549)  RT1 -> RT2  ARGB8   s=sqrt(C)/4, RGBM(m = ceil(255*sat(max s))/255)
  pass 2  FX_GlowPrepare q0    (ps 4054)  RT2,RT4 -> RT21 (W/2,H/2 ARGB8)  o = dec(RT2)*max(sat(lum-T)*I, G)*0.5, RGBM range 1
  pass 4  FX_GaussianBlur q0   (vs 4060/4062, ps 4061) RT21 -> RT22 (W/4, RGBA16F)  H then V, 5 bilinear taps
  pass 5  same                 RT22 -> RT23 (W/8)
  pass 6  same                 RT23 -> RT24 (W/16)
  pass 1  FX_Glow q0           (ps 4056)  RT2 + RT21..24 -> RT2: sum = dec16(RT2) + sum_k 2*L_k.rgb*L_k.a, re-encode
  pass 0  FX_PostColor+LEVELS  (ps 4073)  RT2 -> backbuffer: sat((rgb*a*4)^2) (levels identity)
Usage (module): run(C, G, bloom_threshold=1.0, bloom_intensity=0.0) -> dict of stages; or as a script for test vectors."""
import math, sys
import numpy as np

def q8(x):  # UNORM8 store (round to nearest)
    return np.round(np.clip(x, 0.0, 1.0) * 255.0) / 255.0
def f16(x):
    return x.astype(np.float16).astype(np.float64)
def sample(img, u, v):
    """D3D9 bilinear, CLAMP, texel centres at (k+0.5)/N. img HxWxC, u/v arrays (same shape)."""
    H, W = img.shape[:2]
    x = u * W - 0.5; y = v * H - 0.5
    x0 = np.floor(x).astype(int); y0 = np.floor(y).astype(int)
    fx = (x - x0)[..., None]; fy = (y - y0)[..., None]
    def at(yy, xx): return img[np.clip(yy, 0, H - 1), np.clip(xx, 0, W - 1)]
    return (at(y0, x0) * (1 - fx) * (1 - fy) + at(y0, x0 + 1) * fx * (1 - fy) +
            at(y0 + 1, x0) * (1 - fx) * fy + at(y0 + 1, x0 + 1) * fx * fy)
def grid(W, H):
    u = (np.arange(W) + 0.5) / W; v = (np.arange(H) + 0.5) / H
    return np.meshgrid(u, v)
def rgbm_encode(c, scale):  # ps 5549 (scale .25 after sqrt) / ps 4054 (no sqrt, scale .5 folded by caller)
    m = np.ceil(np.clip(np.maximum(c.max(-1), 1e-6), 0, 1) * 255.0) / 255.0
    return np.concatenate([c / m[..., None], m[..., None]], -1)
def create_rgbm(C):  # pass 21, ps 5549
    s = np.sqrt(np.maximum(C, 0)) * 0.25
    return q8(rgbm_encode(s, 1))
def dec16(t):  # (rgb*a*4)^2
    return (t[..., :3] * t[..., 3:4] * 4.0) ** 2
def prepare(rt2, gb_a, T, I, W2, H2):  # pass 2, ps 4054
    u, v = grid(W2, H2)
    t = sample(rt2, u, v)
    c = dec16(t)
    lum = c.sum(-1) / 3.0 * 1.0  # dp3 with 0.333333
    bloom = np.clip(lum - T, 0, 1) * I
    g = sample(gb_a[..., None], u, v)[..., 0]
    mask = np.maximum(bloom, g)
    o = c * mask[..., None] * 0.5
    return q8(rgbm_encode(o, 1))
OFF = np.array([-3.5, -1.5, 0.0, 1.5, 3.5]); WT = np.array([0.0625, 0.25, 0.375, 0.25, 0.0625])
def blur(src, W, H, store=f16):  # effect 17 q0: pass H (vs 4060) then V (vs 4062), ps 4061, offsets in target texels
    u, v = grid(W, H)
    h = sum(w * sample(src, u + o / W, v) for o, w in zip(OFF, WT)); h = store(h)
    vv = sum(w * sample(h, u, v + o / H) for o, w in zip(OFF, WT)); return store(vv)
def combine(rt2, levels, W, H):  # pass 1, ps 4056
    u, v = grid(W, H)
    s = dec16(sample(rt2, u, v))
    for L in levels:
        t = sample(L, u, v); s = s + t[..., :3] * (t[..., 3:4] * 2.0)
    return q8(rgbm_encode(np.sqrt(s) * 0.25, 1)), s
def postcolor(rt2):  # pass 0, ps 4073 at identity levels: sat(dec16)
    return q8(dec16(rt2))
def run(C, G, T=1.0, I=0.0, frac=(0.5, 0.25, 0.125, 0.0625)):
    H, W = C.shape[:2]
    rt2 = create_rgbm(C)
    dims = [(int(W * f), int(H * f)) for f in frac]   # 0x984b20: cvttss2si(w*frac*scale)
    gq = q8(G)
    L1 = prepare(rt2, gq, T, I, *dims[0])
    L2 = blur(L1, *dims[1]); L3 = blur(L2, *dims[2]); L4 = blur(L3, *dims[3])
    out2, lin = combine(rt2, [L1, L2, L3, L4], W, H)
    return dict(rt2=rt2, L=[L1, L2, L3, L4], sum=lin, out=postcolor(out2), noglow=postcolor(rt2))
if __name__ == '__main__':
    W, H = 1920, 1080
    which = sys.argv[1] if len(sys.argv) > 1 else 'pixel'
    np.set_printoptions(linewidth=200)
    if which == 'pixel':
        # 1-pixel source: C=(1,1,1), G=0.25 at (960,540) on black
        C = np.zeros((H, W, 3)); G = np.zeros((H, W)); C[540, 960] = 1.0; G[540, 960] = 0.25
        r = run(C, G)
        add = r['sum'][..., 0] - r['noglow'][..., 0] ** 1  # linear sum minus scene (scene decoded exactly here)
        print('# 1-px source C=1 G=0.25 at (x960,y540) on black: added glow (pre-clamp linear, R channel) along row 540 / col 960')
        for d in range(-20, 21): print('dx=%+3d  row %.6f   col %.6f   out8(row) %d' % (d, add[540, 960 + d], add[540 + d, 960], round(r['out'][540, 960 + d, 0] * 255)))
    elif which in ('sun', 'sunfoot'):
        # footage t=376.5: sun square x[1855,1921) y[306,372), 8x8 obj_sunA rings, on sky (183,165,255)
        sky = np.array([183, 165, 255]) / 255.0
        tex = np.zeros((8, 8, 3)); ring = [np.array(c) / 255.0 for c in ((255, 215, 74), (255, 242, 167), (255, 255, 214))]
        for i in range(8):
            for j in range(8): tex[i, j] = ring[min(min(i, j, 7 - i, 7 - j), 2)]
        C = np.tile(sky, (H, W, 1)); G = np.zeros((H, W))
        x0, y0, n = 1855, 306, 66
        for y in range(y0, y0 + n):
            for x in range(x0, min(x0 + n, W)):
                C[y, x] = tex[min((y - y0) * 8 // n, 7), min((x - x0) * 8 // n, 7)]; G[y, x] = 0.25
        r = run(C, G)
        o = np.round(r['out'] * 255).astype(int); b = np.round(r['noglow'] * 255).astype(int)
        print('# sun square 66 px at x1855 y306 on sky; column x=1895, y 250..385: out RGB (no-glow RGB)')
        for y in range(250, 386): print(y, o[y, 1895], b[y, 1895])
        print('# row y=340, x 1815..1880')
        for x in range(1815, 1881): print(x, o[340, x], b[340, x])
    elif which == 'edge':
        # half-plane x>=960 C=c, G=0.25 on black: step response along row 540
        for cval in (1.0, 0.5):
            C = np.zeros((H, W, 3)); G = np.zeros((H, W)); C[:, 960:] = cval; G[:, 960:] = 0.25
            r = run(C, G)
            print('# half-plane C=%.2f G=0.25 for x>=960 on black; row 540: linear sum R, out8 R' % cval)
            for x in list(range(900, 1021, 4)): print(x, '%.5f' % r['sum'][540, x, 0], round(r['out'][540, x, 0] * 255))
    elif which == 'disc':
        # uniform square of side s (C=1,G=0.25) at screen centre on black: centre value and profile
        for s in (2, 8, 32, 66, 128):
            C = np.zeros((H, W, 3)); G = np.zeros((H, W)); y0, x0 = 540 - s // 2, 960 - s // 2
            C[y0:y0 + s, x0:x0 + s] = 1.0; G[y0:y0 + s, x0:x0 + s] = 0.25
            r = run(C, G); lin = r['sum'][540, :, 0]
            prof = ' '.join('%.4f' % lin[x0 + s + d] for d in (0, 1, 2, 4, 8, 16, 32, 64))
            print('side %3d: centre sum %.4f (glow add %.4f) | outside +0,+1,+2,+4,+8,+16,+32,+64 px: %s' % (s, lin[540 if False else 960], lin[960] - 1.0, prof))
