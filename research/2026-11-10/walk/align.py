"""align.py <exe events.jsonl> <exe frames.jsonl> <port events.jsonl> [--from=<frame>]
[--every=<n>]: places each captured exe frame on the port's run by the
latest chore start before it that both runs have: the n-th start of a
chore file in the exe is the n-th start of that file in the port (counted
from each run's BeaconTown open, or --scene=<name>'s), and the frame lies the same number of
1/30 s frames after it. Idle and style chores restart at random-free but
load-dependent times, so only cutscene, dialog and action chores anchor
(no `idle`, `style`, `blink`, `face_`, `walk` in the name). Prints one line
per frame: exe file, port time, anchor chore, frames after it."""
import json, sys
from collections import defaultdict

args = [a for a in sys.argv[1:] if not a.startswith('--')]
opts = dict(a[2:].split('=', 1) for a in sys.argv[1:] if a.startswith('--'))
exe_ev, exe_frames, port_ev = args
DT = 0.033333335
SCENE = opts.get('scene', 'beacontown').lower()
SKIP = ('idle', 'style', 'blink', 'face_', 'walk', 'ui_', 'mood', 'look')


def anchored(f):
    f = f.lower()
    return not any(s in f for s in SKIP)


def starts(path, key):
    out = []
    opened = False
    for line in open(path):
        e = json.loads(line)
        if e.get('type') == 'scene_open' and SCENE in str(e.get('scene', '')).lower():
            opened = True
        if not opened or e.get('type') != 'chore_start':
            continue
        if anchored(e['file']):
            out.append((e[key], e['file']))
    return out


exe = starts(exe_ev, 'frame')
port = starts(port_ev, 't')
# n-th start of each file on both sides.
port_nth = defaultdict(list)
for t, f in port:
    port_nth[f].append(t)
seen = defaultdict(int)
exe_anchor = []  # (frame, file, n)
for fr, f in exe:
    exe_anchor.append((fr, f, seen[f]))
    seen[f] += 1
frames = [json.loads(l) for l in open(exe_frames)]
lo = int(opts.get('from', 0))
step = int(opts.get('every', 1))
for i, fr in enumerate(frames):
    if fr['frame'] < lo or i % step:
        continue
    best = None
    for a in exe_anchor:
        if a[0] > fr['frame']:
            break
        ts = port_nth.get(a[1], [])
        if a[2] < len(ts):
            best = a
    if best is None:
        print(fr['file'], 'none')
        continue
    k = fr['frame'] - best[0]
    t = port_nth[best[1]][best[2]] + k * DT
    print('%s %.4f %s+%d %s' % (fr['file'], t, best[1], k, fr['meta']))
