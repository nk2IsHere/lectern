"""Distance profile of the halo above the sun (footage t=376.5 vs glow_fit models): mean R and G excess over the
sky (183,165) as a function of the distance d (px) above the sun's top edge, averaged over x 1862..1915.
Usage: glow_fitprofile.py <footage raw rgb24> <sc:k>[,<sc:k>...]"""
import sys
import numpy as np
sys.argv, argv = sys.argv[:2], sys.argv[2:]
sys.path.insert(0, '/Users/nk2/Desktop/mcsm/research/2026-10-11/sp3g')
import glow_fit as GF
models = [tuple(float(v) for v in m.split(':')) for m in argv[0].split(',')]
imgs = {m: GF.run_variant('traced', m[1], m[0]) for m in models}
imgs['none'] = GF.run_variant('none')
xs = range(1862, 1916)
def prof(img, d):
    v = []
    for x in xs:
        y = GF.top(x) - d          # sample at distance d above the edge (nearest pixel centre)
        yi = int(np.floor(y))
        if yi < 250: continue
        v.append(img[yi, x, :2] - np.array([183, 165]))
    return np.mean(v, 0)
hdr = 'd    foot(R,G)    ' + '  '.join('sc%.2f,k%.3f' % m for m in models) + '  none'
print(hdr)
for d in (1, 2, 3, 4, 5, 6, 8, 10, 12, 14, 16, 20, 24, 28, 32, 40, 48):
    row = '%3d  %5.1f %5.1f   ' % ((d,) + tuple(prof(GF.F, d)))
    row += '  '.join('%5.1f %5.1f   ' % tuple(prof(imgs[m], d)) for m in models)
    row += '  %5.1f %5.1f' % tuple(prof(imgs['none'], d))
    print(row, flush=True)
