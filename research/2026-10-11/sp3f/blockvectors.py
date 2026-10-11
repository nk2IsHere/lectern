#!/usr/bin/env python3
"""Test vectors for the targeted-blocking (BlockingValue) rule: synthetic cases, then D1
expectations from blocksim.py (slice data). Prints numbers only.

Usage: blockvectors.py [<slice dir>]
"""
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import blocksim as B  # noqa: E402


def yawq(deg):
    h = math.radians(deg) / 2
    return (0.0, math.sin(h), 0.0, math.cos(h))


def show(label, v):
    q, t = v
    print('  %-44s q=(%s) t=(%s) yaw=%.3f' % (label, ', '.join('%.6f' % x for x in q),
                                            ', '.join('%.6f' % x for x in t), B.yaw(q)))


def synthetic():
    print('# synthetic (Telltale frame, q = x,y,z,w, Hamilton; T o v = (T.q*v.q, T.q.v.t + T.t))')
    T = (yawq(90), (1.0, 2.0, 3.0))
    show('S1 T=yaw90@(1,2,3), v=id,(0,0,2)', B.compose(T, ((0, 0, 0, 1.0), (0.0, 0.0, 2.0))))
    show('S2 T=yaw90@(1,2,3), v=yaw90,(0,0,0)', B.compose(T, (yawq(90), (0.0, 0.0, 0.0))))
    show('S3 T=yaw-61@(0.5,16,0.5), v=yaw180', B.compose((yawq(-61), (0.5, 16.0, 0.5)), (yawq(180), (0, 0, 0))))
    Tw = (yawq(148.5), (1.7, 16.0, -0.9))
    show('S4 T=yaw148.5@(1.7,16,-0.9), v=(0,0,-2.6441)', B.compose(Tw, ((0, 0, 0, 1.0), (0.0, 0.0, -2.6441))))
    # Mixer + Mover cases (one weight channel; both channels equal in the data).
    blk = (100000, 1.0, ((0, 0, 0, 1.0), (5.0, 0.0, 0.0)), 'blocking')
    clip = (150, 1.0, B.compose(T, ((0, 0, 0, 1.0), (0.0, 0.0, 2.0))), 'clip')
    m = B.mix([blk, clip])
    show('M1 blocking w=1 (5,0,0) + clip w=1 -> blocking', m[0])
    m = B.mix([(100000, 0.0, blk[2], 'blocking'), clip])
    show('M2 blocking w=0 + clip w=1 -> clip (w=%.1f)' % m[1], m[0])
    m = B.mix([(100000, 0.0, blk[2], 'blocking'), (150, 0.5, clip[2], 'clip')])
    A = ((0, 0, 0, 1.0), (0.0, 0.0, 0.0))
    a1 = (B.slerp(A[0], m[0][0], m[1]), B.lerp3(A[1], m[0][1], m[1]))
    a2 = (B.slerp(a1[0], m[0][0], m[1]), B.lerp3(a1[1], m[0][1], m[1]))
    show('M3 clip w=0.5, anchor id@0: frame 1 anchor', a1)
    show('M3 clip w=0.5: frame 2 anchor', a2)
    m = B.mix([(100000, 0.0, blk[2], 'blocking'), (150, 0.0, clip[2], 'clip')])
    print('  M4 all weights 0 -> mix weight %.1f: the anchor (last result) is kept' % m[1])
    lo = (150, 1.0, clip[2], 'clip150')
    hi = (305, 1.0, B.compose(Tw, ((0, 0, 0, 1.0), (0.0, 0.0, -1.0))), 'clip305')
    show('M5 two wrapped clips w=1 at 150 and 305 -> 305', B.mix([lo, hi])[0])
    hi2 = (305, 0.25, hi[2], 'clip305')
    show('M6 150 w=1 under 305 w=0.25 -> lerp 0.25', B.mix([lo, hi2])[0])


def d1(slice_dir):
    print('# D1 expectations (blocksim, chore time; runtime = 40.733 + t)')
    for chore, agent, stem, times in [
            ('env_forestTreehouse_cs_treeHouse_7.chore', 'Jesse', 'skM1_jesse', [7.267, 14.2, 15.5, 18.68, 19.267]),
            ('env_forestTreehouse_cs_treeHouse_7.chore', 'Olivia', 'skM1_olivia', [2.267, 7.267, 19.267]),
            ('env_forestTreehouse_cs_treeHouse_7.chore', 'Reuben', 'skM5_reuben', [7.267, 19.267])]:
        for fps in (30.0, 60.0):
            sim = B.Sim(slice_dir, stem, False)
            L = sim.chore(chore)['root']['mLength']
            m0 = B.mix(sim.entries(chore, agent, 0.0))
            anchor = m0[0]
            want = sorted(times)
            t = 0.0
            while want and t <= L:
                m = B.mix(sim.entries(chore, agent, t))
                if m:
                    v, w = m
                    anchor = (B.slerp(anchor[0], v[0], w) if w < 0.99999 else v[0],
                              B.lerp3(anchor[1], v[1], w) if w < 0.99999 else v[1])
                while want and t >= want[0] - 1e-9:
                    show('%s %s t=%.3f (fps %d)' % (chore[20:-6], agent, want[0], fps), anchor)
                    want.pop(0)
                t += 1 / fps


synthetic()
if len(sys.argv) > 1:
    d1(sys.argv[1])
