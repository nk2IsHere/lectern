"""The values the exe sets on its FMOD events (the S2 harness's `fmod`
events: volume, param) against the audio bridge's (debug_run.dart --values:
`sound_value` lines), per event, op and parameter, on frames counted from a
common anchor chore's start.

usage: python3 -I compare_values.py <oracle events.jsonl> <port events.jsonl>
           <slice> [--anchor=<chore>] [--until=<s>] [--tol=<v>] [--list]
Prints one line per (event, op, name): values the two sides set on the same
frame and equal within the tolerance, values only one side set, and the
largest difference."""
import collections
import json
import sys

args = [a for a in sys.argv[1:] if not a.startswith('--')]
opts = dict(a[2:].split('=', 1) if '=' in a else (a[2:], '1')
            for a in sys.argv[1:] if a.startswith('--'))
oracle_path, port_path, slice_dir = args[:3]
anchor = opts.get('anchor', 'env_orderHallTreasureRoom_intro_cs_Enter_1.chore').lower()
until = float(opts.get('until', '1e9'))
tol = float(opts.get('tol', '1e-4'))
names = json.load(open(f'{slice_dir}/audio/events.json'))


def lines(p):
    return [json.loads(l) for l in open(p) if l.strip()]


def first_start(evs, key):
    for e in evs:
        if e.get('type') == 'chore_start' and str(e.get(key, '')).lower() == anchor:
            return e
    raise SystemExit(f'no anchor {anchor}')


ora = lines(oracle_path)
f0 = first_start(ora, 'file')['frame']
exe = collections.defaultdict(dict)
for e in ora:
    if e.get('type') != 'fmod' or e.get('op') not in ('volume', 'param'):
        continue
    f = e['frame'] - f0
    if f < 0 or f / 30 > until:
        continue
    k = (names.get(e.get('guid'), e.get('guid')), e['op'], e.get('name') or '')
    exe[k][f] = e['value']

prt = lines(port_path)
t0 = first_start(prt, 'file')['t']
port = collections.defaultdict(dict)
for e in prt:
    if e.get('type') != 'sound_value' or e.get('op') not in ('volume', 'param'):
        continue
    f = round((e['t'] - t0) * 30)
    if f < 0 or f / 30 > until:
        continue
    k = (e['event'], e['op'], e.get('name') or '')
    port[k][f] = e['value']

worst = 0
for k in sorted(set(exe) | set(port), key=str):
    a, b = exe.get(k, {}), port.get(k, {})
    both = sorted(set(a) & set(b))
    eq = [f for f in both if abs(a[f] - b[f]) <= tol]
    diff = max((abs(a[f] - b[f]) for f in both), default=0)
    worst = max(worst, diff)
    only_a, only_b = sorted(set(a) - set(b)), sorted(set(b) - set(a))
    ok = not only_a and not only_b and len(eq) == len(both)
    print(f'{"ok  " if ok else "DIFF"} {k[0][-48:]:48} {k[1]:6} {k[2]:16} '
          f'same {len(eq)}/{len(both)} exe-only {len(only_a)} port-only {len(only_b)} max {diff:.4g}')
    if 'list' in opts and not ok:
        for f in sorted(set(a) | set(b))[:12]:
            print(f'      f{f}: exe {a.get(f)} port {b.get(f)}')
print(f'largest difference {worst:.4g}')
