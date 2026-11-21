# trcmp.py <exe events.jsonl> <port log.txt> [tol] [n]: trace.lua's TR lines of both sides,
# aligned at the spider fight's first frame (Spider01 combat enabled), the first fields
# that differ by more than tol, then n lines of context.
import json, sys, re

def parse(s):
    parts = s.strip().split(' | ')
    h = parts[0].split()
    rec = {'tr': int(h[1]), 'frame': int(h[2]), 't': float(h[3])}
    for p in parts[1:]:
        w = p.split()
        name = w[0]
        pos = [float(x) for x in w[1].split(',')]
        fw = [float(x) for x in w[2][1:].split(',')]
        d = dict(x.split('=', 1) for x in w[3:] if '=' in x)
        rec[name] = {'pos': pos, 'fw': fw, **d}
    return rec

def load_exe(f):
    out = []
    for l in open(f):
        e = json.loads(l)
        if e.get('type') == 'cw' and e['s'].startswith('TR '):
            out.append(parse(e['s']))
    return out

def load_port(f):
    out = []
    for l in open(f):
        i = l.find('print: TR ')
        if i >= 0:
            out.append(parse(l[i + 7:]))
    return out

def start(rs, nth=1):
    prev = False
    for i, r in enumerate(rs):
        on = r.get('Spider01', {}).get('ce') == 'true'
        if on and not prev:
            nth -= 1
            if nth == 0:
                return i
        prev = on
    return None

ex, po = load_exe(sys.argv[1]), load_port(sys.argv[2])
tol = float(sys.argv[3]) if len(sys.argv) > 3 else 1e-3
n = int(sys.argv[4]) if len(sys.argv) > 4 else 5
nth = int(sys.argv[5]) if len(sys.argv) > 5 else 1
a, b = start(ex, nth), start(po, nth)
print('exe start', ex[a]['frame'], ex[a]['t'], 'port start', po[b]['frame'], po[b]['t'])
shown = 0
for k in range(min(len(ex) - a, len(po) - b)):
    e, p = ex[a + k], po[b + k]
    diffs = []
    for name in ('J', 'Spider01', 'Spider02', 'Spider03'):
        if name not in e or name not in p:
            if (name in e) != (name in p):
                diffs.append(f'{name} presence')
            continue
        for f in e[name]:
            ve, vp = e[name][f], p[name].get(f)
            if isinstance(ve, list):
                if max(abs(x - y) for x, y in zip(ve, vp)) > tol:
                    diffs.append(f'{name}.{f} {ve} {vp}')
            elif f in ('cd', 'at', 'la2', 'md'):
                try:
                    xs = [float(x) for x in ve.split(',')]
                    ys = [float(x) for x in vp.split(',')]
                    if f in ('cd', 'la2') and xs[0] != 0 and ys[0] != 0:
                        xs = [x - e['t'] for x in xs]
                        ys = [y - p['t'] for y in ys]
                    if max(abs(x - y) for x, y in zip(xs, ys)) > max(tol, (0.5 if f == 'at' else 0.01) if f in ('cd', 'la2', 'at') else tol):
                        diffs.append(f'{name}.{f} {ve} {vp}')
                except (ValueError, TypeError):
                    if ve != vp:
                        diffs.append(f'{name}.{f} {ve} {vp}')
            elif ve != vp:
                diffs.append(f'{name}.{f} {ve} {vp}')
    if diffs:
        print(k, 'exe f', e['frame'], 't %.3f' % e['t'], 'port f', p['frame'], 't %.3f' % p['t'], '; '.join(diffs))
        shown += 1
        if shown >= n:
            break
