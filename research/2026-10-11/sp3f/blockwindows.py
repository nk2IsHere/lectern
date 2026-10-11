#!/usr/bin/env python3
"""For each D1 chore and agent (blocksim.py rule), print:
  - the windows (chore time) where clip movers, not blocking tracks, decide the Mover
    (the mix differs from the blocking-only mix by > 1 mm / ~0.5 deg / weight);
  - how many 60 fps frames an UNWRAPPED raw clip mover (no kind-7 T) or a T-empty/disabled wrap
    changes the result (0 means such movers are always masked in that chore).
Usage: blockwindows.py <slice dir>
Reads the mcsm json mirror of the slice only.
"""
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import blocksim as B  # noqa: E402

CHORES = ['bg_forestTreehouse_treeHouse_blocker.chore', 'env_forestTreehouse_cs_treeHouse_1.chore',
          'env_forestTreehouse_cs_treeHouse_6.chore', 'env_forestTreehouse_cs_treeHouse_5.chore',
          'env_forestTreehouse_cs_treeHouse_7.chore']
AGENTS = [('Jesse', 'skM1_jesse'), ('Olivia', 'skM1_olivia'), ('Reuben', 'skM5_reuben'),
          ('obj_standArmor', '_props')]


def differs(m1, m2):
    if not m1 or m1[1] < 1e-5:
        return False
    if not m2 or m2[1] < 1e-5:
        return True
    return (math.dist(m1[0][1], m2[0][1]) > 1e-3 or abs(B.dot(m1[0][0], m2[0][0])) < 0.99999
            or abs(m1[1] - m2[1]) > 1e-4)


def main():
    slice_dir = sys.argv[1]
    for chore in CHORES:
        for agent, stem in AGENTS:
            sim = B.Sim(slice_dir, stem, False)
            d = sim.chore(chore)
            if d is None:
                continue
            L = d['root']['mLength']
            t, cur, wins, raw = 0.0, None, [], 0
            while t <= L + 1e-9:
                es = sim.entries(chore, agent, t)
                m1 = B.mix(es)
                if differs(m1, B.mix([e for e in es if e[3].startswith('blocking')])):
                    live = [e for e in es if e[1] > 1e-5 and not e[3].startswith('blocking')]
                    src = max(live, key=lambda e: (e[0], e[1]))[3].split(' [')[0] if live else '?'
                    if cur and cur[2] == src and abs(cur[1] - (t - 1 / 60)) < 1e-6:
                        cur[1] = t
                    else:
                        cur = [t, t, src]
                        wins.append(cur)
                bad = [e for e in es if ('[unwrapped]' in e[3] or 'T disabled' in e[3]) and e[1] > 1e-5]
                if bad and differs(m1, B.mix([e for e in es if e not in bad])):
                    raw += 1
                t += 1 / 60
            print('%s %s: %s | unwrapped/T-empty decisive frames: %d' % (
                chore.replace('env_forestTreehouse_', '').replace('.chore', ''), agent,
                '; '.join('%.2f-%.2f %s' % (a, b, s) for a, b, s in wins) or 'blocking only', raw))


main()
