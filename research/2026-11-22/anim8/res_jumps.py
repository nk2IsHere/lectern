#!/usr/bin/env python3
"""res_jumps.py <probe out> <agent> [min jump]: from res_probe.dart's output, each resource of <agent> whose
contribution or clip time jumps between consecutive frames (contribution by more than min jump, default 0.2; a clip
time running backwards), and each frame's mover place."""
import re, sys
agent = sys.argv[2]; mj = float(sys.argv[3]) if len(sys.argv) > 3 else 0.2
frames = []; cur = None
pat = re.compile(r'\s*' + agent + r' res (\d+) (\S+) pri (\S+) t (\S+) c (\S+) am (\S+) choreT (\S+) \| (.*)')
for l in open(sys.argv[1]):
    if l.startswith('frame'):
        cur = {'t': l.split()[1], 'res': {}, 'mover': ''}; frames.append(cur)
    elif cur is not None:
        m = pat.match(l)
        if m: cur['res'][(m[1], m[2], re.sub(r'@[-0-9.]+', '', m[8]))] = (float(m[5]), float(m[4]))
        elif l.strip().startswith(agent + ' mover'): cur['mover'] = l.strip().split(' w ')[0]
for a, b in zip(frames, frames[1:]):
    print(a['t'], a['mover'])
    for k in sorted(set(a['res']) | set(b['res'])):
        ca = a['res'].get(k); cb = b['res'].get(k)
        if ca is None or cb is None or abs(ca[0] - cb[0]) > mj or (cb[1] < ca[1] - 0.05 and cb[0] > 0):
            print('   ->', b['t'], k[0], k[1], ca, cb, k[2][-70:])
