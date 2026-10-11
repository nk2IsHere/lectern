"""Small end-to-end test vectors for S1's glow chain (glow_sim.run, traced level-0 path, bloom 0), sized for unit
tests of a GPU port: a 64x32 back buffer (levels 32x16, 16x8, 8x4, 4x2).
Case A: black background, 6x6 square C=(1,0.843,0.29) (the sun's outer-ring yellow), G=0.25 at x20..25, y12..17.
Case B: sky background (183,165,255)/255 with the same square (G=0.25), plus a 2x2 C=(4,2,0.5) G=1 block at x50,51 y4,5.
Writes <out>.json with every stage as bytes (RGBA8 stages) or floats (f16 levels), and prints probe pixels.
Usage: glow_testvec.py <out prefix>"""
import json, sys
import numpy as np
sys.path.insert(0, '/Users/nk2/Desktop/mcsm/research/2026-10-11/sp3g')
import glow_sim as S
W, H = 64, 32
def case(bg):
    C = np.tile(np.array(bg, float), (H, W, 1)); G = np.zeros((H, W))
    C[12:18, 20:26] = (1.0, 0.843, 0.290); G[12:18, 20:26] = 0.25
    return C, G
cases = {}
C, G = case((0, 0, 0)); cases['A'] = (C, G)
C, G = case((183 / 255, 165 / 255, 255 / 255)); C[4:6, 50:52] = (4.0, 2.0, 0.5); G[4:6, 50:52] = 1.0; cases['B'] = (C, G)
out = {}
for name, (C, G) in cases.items():
    r = S.run(C, G)
    b8 = lambda a: np.round(a * 255).astype(int).tolist()
    out[name] = dict(C=C.tolist(), G=G.tolist(), rt2=b8(r['rt2']), L1=b8(r['L'][0]),
                     L2=r['L'][1].tolist(), L3=r['L'][2].tolist(), L4=r['L'][3].tolist(),
                     sum=r['sum'].tolist(), out=b8(r['out']), noglow=b8(r['noglow']))
    print('== case', name)
    o = np.round(r['out'] * 255).astype(int); n = np.round(r['noglow'] * 255).astype(int)
    for (y, x) in ((14, 22), (12, 20), (11, 22), (10, 22), (8, 22), (14, 18), (14, 16), (14, 12), (5, 50), (5, 48), (5, 46), (0, 0)):
        print('  px (x%2d,y%2d): out %s  noglow %s  linear sum %s' % (x, y, o[y, x].tolist(), n[y, x].tolist(), np.round(r['sum'][y, x], 5).tolist()))
    print('  L1 bytes at (x11,y7):', np.round(r['L'][0][7, 11] * 255).astype(int).tolist(), ' L2 f16 at (x5,y3):', np.round(r['L'][1][3, 5], 5).tolist(),
          ' L3 at (x2,y1):', np.round(r['L'][2][1, 2], 5).tolist(), ' L4 at (x1,y0):', np.round(r['L'][3][0, 1], 5).tolist())
json.dump(out, open(sys.argv[1] + '.json', 'w'))
