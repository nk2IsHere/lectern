#!/usr/bin/env python3
# The `switch` events of a run trace (SwitchClock): every cut's and scene switch's hold to its first picture.
# Usage: switches.py trace.jsonl [min ms] [t0 t1]   -> slow ones listed, then a summary by kind.
import json, sys
path = sys.argv[1]; minms = float(sys.argv[2]) if len(sys.argv) > 2 else 250
t0 = float(sys.argv[3]) if len(sys.argv) > 3 else -1; t1 = float(sys.argv[4]) if len(sys.argv) > 4 else 1e9
sw = []; mem = None
for l in open(path):
    if '"switch"' not in l and '"mem"' not in l: continue
    d = json.loads(l)
    if 'mem' in d: mem = d['mem']
    for e in d.get('events', []):
        if isinstance(e, dict) and 'switch' in e and t0 <= e['t'] <= t1:
            e['mem'] = mem; sw.append(e)
for e in sw:
    if e['ms'] >= minms:
        secs = ' '.join(f"{k}={v:.0f}" for k, v in list(e['sections'].items())[:8])
        loads = ' '.join(f"{k}:{v[0]}/{v[1]:.0f}ms" for k, v in e['loads'].items())
        m = e['mem'] or {}
        print(f"{e['switch']:5s} t={e['t']:9.3f} {e['ms']:6.0f} ms (frozen {e['frozen']:6.0f}, {e['ticks']} ticks, held {e['held']:.2f} s) {e['scene']} | {secs} | {loads} | rss {m.get('rss')} fp {m.get('footprint')}")
for kind in ('cut', 'scene'):
    v = sorted(e['ms'] for e in sw if e['switch'] == kind)
    if not v: continue
    p = lambda q: v[min(len(v) - 1, int(q * (len(v) - 1) + 0.5))]
    print(f"{kind}: {len(v)}  p50 {p(.5):.0f}  p90 {p(.9):.0f}  max {v[-1]:.0f} ms  >=250 ms: {sum(x >= 250 for x in v)}  >=1 s: {sum(x >= 1000 for x in v)}  sum {sum(v)/1000:.1f} s")
