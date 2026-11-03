# cb_show.py <st dir> <exe_tables.json> <eid> [stage] [block]: one oracle draw's constant buffers
# decoded by the exe's member table (name, offset in scalars, floats and hex).
import json
import struct
import sys

st, tables, eid = sys.argv[1], json.load(open(sys.argv[2])), int(sys.argv[3])
want_stage = sys.argv[4] if len(sys.argv) > 4 else None
want_block = sys.argv[5] if len(sys.argv) > 5 else None
params = {p['name']: p['id'] for p in tables['parameters']}
members = {}
for m in tables['members']:
    members.setdefault(m['buffer'], []).append(m)
for line in open(st + '/frame.jsonl'):
    r = json.loads(line)
    if r['eid'] != eid:
        continue
    for sname, s in r.get('stages', {}).items():
        if want_stage and sname != want_stage:
            continue
        for bname, h in s['cb'].items():
            if want_block and bname != want_block:
                continue
            data = open('%s/blob/%s.bin' % (st, h), 'rb').read()
            n = len(data) // 4
            f = struct.unpack('<%df' % n, data)
            u = struct.unpack('<%dI' % n, data)
            print('== %s %s (%d scalars) %s' % (sname, bname, n, h))
            names = {}
            for m in members.get(params.get(bname, -1), []):
                cnt = max(m['count'], 1)
                names.setdefault(m['offset'], []).append('%s%s' % (m['name'], '[%d]' % cnt if cnt > 1 else ''))
            for row in range(0, n, 4):
                lab = ' '.join(sum((names.get(row + k, []) for k in range(4)), []))
                vals = ' '.join('%12.6g' % f[row + k] if row + k < n else '' for k in range(4))
                hx = ' '.join('%08x' % u[row + k] for k in range(4) if row + k < n)
                print('%4d %s | %s  %s' % (row, vals, hx, lab))
