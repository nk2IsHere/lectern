"""Checks our TtGlow capture against glow_sim.py (the numpy reference of REPORT-glow.txt
section 2) on the same scene: C = our glow-off frame, G = 0.25 on the sun's pixels (the sun
ring/interior colours, B < 235 and R > 240), then the simulated frame vs our glow-on frame,
and the halo profile (on - off, mean R/G at d px above the sun's top edge over x0..x1).
usage: python3 -I glow_simcheck.py <off.rgb> <on.rgb> [x0 x1]   (1920x1080 rgb24)"""
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import glow_sim as S  # noqa: E402

W, H = 1920, 1080
D = (1, 2, 4, 6, 8, 12, 16, 24)


def load(p):
    return np.frombuffer(open(p, 'rb').read(), np.uint8).reshape(H, W, 3).astype(np.float64)


def main():
    off, on = load(sys.argv[1]), load(sys.argv[2])
    x0, x1 = (int(sys.argv[3]), int(sys.argv[4])) if len(sys.argv) > 4 else (1862, 1915)
    C = off / 255.0
    G = np.where((off[..., 2] < 235) & (off[..., 0] > 240), 0.25, 0.0)
    r = S.run(C, G)
    sim = np.round(r['out'] * 255.0)
    win = (slice(150, 500), slice(1600, 1920))
    diff = np.abs(sim[win][..., :2] - on[win][..., :2])
    print('sun pixels', int((G > 0).sum()), '| window |sim - ours| R,G: mean %.3f max %d, >1: %d px'
          % (diff.mean(), diff.max(), int((diff > 1).any(-1).sum())))
    print(' d    ours (on-off) R/G     sim (sim-off) R/G')
    for d in D:
        o, s = np.zeros(2), np.zeros(2)
        n = 0
        for x in range(x0, x1 + 1):
            col = np.nonzero(G[:, x] > 0)[0]
            if col.size == 0:
                continue
            y = col[0] - d
            o += on[y, x, :2] - off[y, x, :2]
            s += sim[y, x, :2] - off[y, x, :2]
            n += 1
        print('%3d   %5.1f %5.1f            %5.1f %5.1f' % (d, *(o / n), *(s / n)))


main()
