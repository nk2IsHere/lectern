#!/usr/bin/env python3
"""Census: where an UNWRAPPED clip mover (an animation resource's non-additive kind-4
absoluteNode with no kind-7 T on the resource; REPORT-blocking-movers.txt 1.8) decides an
agent's Mover in the Ep101 cutscene chores, and whether the agent is in the chore camera's
view (cam_cutsceneChore's blocking track) on those frames.

Rule simulated: research/2026-10-11/sp3f/blocksim.py (the traced exe rule). A frame counts
when removing the unwrapped entries changes the mix (blockwindows.py `differs`).
Visibility: projection as REPORT-blocking-movers 3.4 (view +Z, 16:9, vFOV 0.75 x 35 deg),
points at the agent root + 0.2/1.0/1.7 m; on screen = inside 1280x720 with a 40 px margin;
'near origin' = on-screen frames with the mixed root within 1.6 m (xz) of the parent origin.

Usage: unwrapped_census.py <slice dir> [chore substring] [--fps 10]
Reads the mcsm json mirror of the slice only; no game data is embedded here.
"""
import json
import math
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..',
                                '2026-10-11', 'sp3f'))
import blocksim as B  # noqa: E402

_values = B.values


def _safe_values(anim):  # skip value types without the AnimatedValueInterface base
    if not anim or not isinstance(anim, dict):
        return []
    ok = [v for v in (anim.get('$extra') or {}).get('values', [])
          if 'Baseclass_AnimatedValueInterface<T>' in v]
    return _values({'$extra': {'values': ok}})


B.values = _safe_values


def differs(m1, m2):
    if not m1 or m1[1] < 1e-5:
        return False
    if not m2 or m2[1] < 1e-5:
        return True
    return (math.dist(m1[0][1], m2[0][1]) > 1e-3 or abs(B.dot(m1[0][0], m2[0][0])) < 0.99999
            or abs(m1[1] - m2[1]) > 1e-4)


def visible(cam, p):
    if cam is None:
        return None
    (cq, ct), _ = cam
    qc = (-cq[0], -cq[1], -cq[2], cq[3])
    f = 360 / math.tan(0.5 * 35 * 0.75 * math.pi / 180)
    for h in (0.2, 1.0, 1.7):
        v = B.qrot(qc, (p[0] - ct[0], p[1] + h - ct[1], p[2] - ct[2]))
        if v[2] < 0.2:
            continue
        sx, sy = 640 - v[0] * f / v[2], 360 - v[1] * f / v[2]
        if -40 < sx < 1320 and -40 < sy < 760:
            return True
    return False


def main():
    args = [a for a in sys.argv[1:] if not a.startswith('--')]
    slice_dir = args[0]
    sub = args[1] if len(args) > 1 else '_cs_'
    fps = float(sys.argv[sys.argv.index('--fps') + 1]) if '--fps' in sys.argv else 10.0
    man = json.load(open(os.path.join(slice_dir, 'manifest.json')))
    stems = {}
    for a in man['agents']:
        if a.get('skeleton'):
            stems.setdefault(a['name'].lower(), a['skeleton'].replace('.skl', ''))
    cdir = os.path.join(slice_dir, 'json', 'chore')
    tot = [0, 0, 0, 0]
    for fn in sorted(os.listdir(cdir)):
        if sub not in fn or not fn.endswith('.chore.json'):
            continue
        chore = fn[:-5]
        cam_sim = B.Sim(slice_dir, '_props', False)
        d = cam_sim.chore(chore)
        L = d['root']['mLength']
        agents = [a['mAgentName'] for a in d['root']['$extra']['agents']]
        out = []
        for agent in agents:
            stem = stems.get(agent.lower())
            if stem is None:
                continue
            sim = B.Sim(slice_dir, stem, False)
            n = vis = unk = near = 0
            first = last = None
            t = 0.0
            while t <= L + 1e-9:
                es = sim.entries(chore, agent, t)
                bad = [e for e in es if '[unwrapped]' in e[3] and e[1] > 1e-5]
                if bad:
                    m1 = B.mix(es)
                    if differs(m1, B.mix([e for e in es if e not in bad])):
                        n += 1
                        first = t if first is None else first
                        last = t
                        ce = cam_sim.entries(chore, 'cam_cutsceneChore', t)
                        v = visible(B.mix(ce) if ce else None, m1[0][1])
                        if v is None:
                            unk += 1
                        elif v:
                            vis += 1
                            p = m1[0][1]
                            if math.hypot(p[0], p[2]) < 1.6:
                                near += 1
                t += 1 / fps
            if n:
                out.append('%s %d frames (%.2f-%.2f) on-screen %d (near origin %d), no camera %d' % (
                    agent, n, first, last, vis, near, unk))
                tot[3] += near
                tot[0] += n
                tot[1] += vis
                tot[2] += unk
        if out:
            print('%s: %s' % (chore, '; '.join(out)), flush=True)
    print('TOTAL decisive frames %d, on-screen %d (near origin %d), no camera %d (at %g fps)' % (
        tot[0], tot[1], tot[3], tot[2], fps))


main()
