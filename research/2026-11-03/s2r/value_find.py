# value_find.py <manifest.json> <st dir> <eid> <stage> <cb> [scalars…]: for each scalar of an oracle
# constant buffer, the slice's agent keys whose float value (or square, 2.2 power, …) matches it.
import json
import math
import struct
import sys

man, st, eid, stage, cbn = sys.argv[1:6]
only = {int(x) for x in sys.argv[6:]}
m = json.load(open(man))
vals = []


def walk(agent, key, v):
    if isinstance(v, bool):
        return
    if isinstance(v, (int, float)):
        vals.append((agent, key, float(v)))
    elif isinstance(v, list) and all(isinstance(x, (int, float)) for x in v):
        for i, x in enumerate(v):
            vals.append((agent, '%s[%d]' % (key, i), float(x)))
    elif isinstance(v, dict):
        for k, x in v.items():
            if not k.startswith('$'):
                walk(agent, key + '.' + k, x)


for a in m['agents']:
    for k, v in (a.get('keys') or {}).items():
        walk(a['name'], k, v)
f32 = lambda x: struct.unpack('<f', struct.pack('<f', x))[0]
for l in open(st + '/frame.jsonl'):
    r = json.loads(l)
    if r['eid'] == int(eid):
        data = open('%s/blob/%s.bin' % (st, r['stages'][stage]['cb'][cbn]), 'rb').read()
fl = struct.unpack('<%df' % (len(data) // 4), data)
xf = {'x': lambda x: x, 'x2': lambda x: x * x, 'x^2.2': lambda x: math.pow(abs(x), 2.2), 'deg2rad': math.radians,
      'cos(deg/2)': lambda x: math.cos(math.radians(x) / 2), '1/x': lambda x: 1 / x if x else 0}
for i, v in enumerate(fl):
    if only and i not in only:
        continue
    if v == 0 or v != v or abs(v) > 1e7 or v in (1.0, -1.0):
        continue
    hits = []
    for a, k, x in vals:
        for n, fn in xf.items():
            try:
                y = fn(x)
            except Exception:
                continue
            if y and abs(f32(y) - v) <= abs(v) * 2e-6:
                hits.append('%s %s(%s)=%g' % (a, n, k, y))
    if hits:
        print(i, v, '|', '; '.join(sorted(set(hits))[:4]))
