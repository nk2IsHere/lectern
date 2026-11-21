"""align.py <exe events.jsonl> <port events.jsonl> <exe frame dir> [--every=N] [--from=F]
[--to=F]: for every Nth captured exe frame (default every 10th file), the port
time showing the same moment, by the latest cutscene chore (`_cs_` in its
name) both runs started before it, matched by name and occurrence: port time
= the port's start of that chore + (frame - the exe's start frame) / 30 (the
harness's fixed 1/30 s step). Prints sheet.py's align lines: <exe file>
<port time> <anchor>; frames before the first shared chore get 'none'."""
import json
import os
import sys

args = [a for a in sys.argv[1:] if not a.startswith('--')]
opts = dict(a[2:].split('=', 1) for a in sys.argv[1:] if a.startswith('--'))
exe_ev, port_ev, frames = args
every = int(opts.get('every', 10))
lo, hi = int(opts.get('from', 0)), int(opts.get('to', 1 << 30))


def starts(path, key):
    out, seen = [], {}
    for line in open(path):
        e = json.loads(line)
        f = e.get('file', '')
        if e.get('type') != 'chore_start' or '_cs_' not in f:
            continue
        n = seen[f] = seen.get(f, 0) + 1
        out.append((e[key], f, n))
    return out


exe = starts(exe_ev, 'frame')
port = {(f, n): t for t, f, n in starts(port_ev, 't')}
files = sorted(x for x in os.listdir(frames) if x.endswith('.png'))
for name in files[::every]:
    fr = int(name[1:-4])
    if not lo <= fr <= hi:
        continue
    best = None
    for at, f, n in exe:
        if at <= fr and (f, n) in port:
            best = (at, f, n)
    if best is None:
        print(name, 'none')
        continue
    at, f, n = best
    print(name, '%.2f' % (port[(f, n)] + (fr - at) / 30.0), f)
