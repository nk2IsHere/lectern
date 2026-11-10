"""align_lines.py <exe events.jsonl> <exe frames.jsonl> <port events.jsonl>
[--max-after=<frames>]: walk/align.py's placing of each captured exe frame on
the port's run, anchored on lines instead of chores: the latest line start
before the frame that both runs have (the n-th start of a language id in
the exe is the n-th in the port), the frame lying as many 1/30 s frames after
it. Lines start on the exe's frames on both sides, where looping idles and
the chores of a scene added in the background start load-dependently.
Frames more than --max-after (default 900) frames after their line, or
before the first, print `none`. Same output as align.py: exe file, port
time, anchor, meta."""
import json
import sys
from collections import defaultdict

args = [a for a in sys.argv[1:] if not a.startswith('--')]
opts = dict(a[2:].split('=', 1) for a in sys.argv[1:] if a.startswith('--'))
exe_ev, exe_frames, port_ev = args
DT = 0.033333335
MAX = int(opts.get('max-after', 900))

port = defaultdict(list)
for line in open(port_ev):
    e = json.loads(line)
    if e.get('type') == 'line_start':
        port[str(e['id'])].append(e['t'])
exe = []
seen = defaultdict(int)
for line in open(exe_ev):
    e = json.loads(line)
    if e.get('type') == 'line_start' and e.get('langres'):
        exe.append((e['frame'], e['langres'], seen[e['langres']]))
        seen[e['langres']] += 1
for line in open(exe_frames):
    fr = json.loads(line)
    best = None
    for a in exe:
        if a[0] > fr['frame']:
            break
        if a[2] < len(port[a[1]]):
            best = a
    k = fr['frame'] - best[0] if best else None
    if best is None or k > MAX:
        print(fr['file'], 'none')
        continue
    t = port[best[1]][best[2]] + k * DT
    print('%s %.4f line %s+%d %s' % (fr['file'], t, best[1], k, fr['meta']))
