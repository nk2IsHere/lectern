#!/usr/bin/env python3
"""sound_windows.py <slice> <exe events.jsonl> <port events.jsonl> <chore>...: the sound starts Minecraft2.exe
(harness `sound` events, GUIDs named through the slice's events.json) and the port (bridge `sound` events) make
in each chore's window, from its chore_start to the next listed chore's start (or +30 s), side by side."""
import json, sys
from collections import Counter
sl, ex, po, chores = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4:]
names = json.load(open(f'{sl}/audio/events.json'))
def load(p):
    return [json.loads(l) for l in open(p) if l.strip()]
def windows(ev):
    st = {}
    for e in ev:
        if e.get('type') == 'chore_start' and e.get('file') in chores and e['file'] not in st:
            st[e['file']] = e['t']
    out = {}
    ts = sorted(st.items(), key=lambda x: x[1])
    for i, (c, t) in enumerate(ts):
        out[c] = (t, ts[i + 1][1] if i + 1 < len(ts) else t + 30)
    return out
def starts(ev, a, b, exe):
    c = Counter()
    for e in ev:
        if e.get('type') != 'sound' or e.get('state') != 'start' or not (a <= e['t'] < b):
            continue
        n = names.get(e.get('guid', ''), e.get('guid')) if exe else e.get('event')
        if n and 'Mix Events' not in n and 'snapshot:' not in n:
            c[n.replace('event:/', '')] += 1
    return c
E, P = load(ex), load(po)
we, wp = windows(E), windows(P)
for ch in chores:
    print(f'== {ch}: exe {we.get(ch)} port {wp.get(ch)}')
    ce = starts(E, *we[ch], True) if ch in we else Counter()
    cp = starts(P, *wp[ch], False) if ch in wp else Counter()
    for n in sorted(set(ce) | set(cp)):
        mark = '' if ce[n] == cp[n] else '   <<'
        print(f'  exe {ce[n]:2d} port {cp[n]:2d}  {n}{mark}')
