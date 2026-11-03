# draw_programs.py <st dir> <checksum map> <programs.json> [pass…]: for each oracle draw, the
# programs of the slice whose pass draws with that vertex and pixel shader, with their features.
import json
import sys

st, cmap, pj = sys.argv[1], json.load(open(sys.argv[2])), json.load(open(sys.argv[3]))
passes = {int(x) for x in sys.argv[4:]}
meshes = json.load(open(st + '/../meshes.json'))
by = {}
for p in pj['programs']:
    for ps in p['passes']:
        by.setdefault((ps.get('vertex'), ps.get('pixel')), []).append(p)


def sid(name):
    if not name:
        return None
    h = name.split('.')[-1].split('_')[-1]
    return 'mem_%d' % cmap[h] if h in cmap else name


for line in open(st + '/frame.jsonl'):
    r = json.loads(line)
    if 'draw' not in r or (passes and r['pass'] not in passes):
        continue
    s = r['stages']
    key = (sid(s.get('Vertex', {}).get('shader')), sid(s.get('Pixel', {}).get('shader')))
    progs = by.get(key, [])
    m = (meshes.get(str(r['eid'])) or [None])[0]
    print('%d p%d %s %s %s' % (r['eid'], r['pass'], key[0], key[1], m))
    for p in progs[:6]:
        print('     %s crc=%s q%d %s' % (p['effectName'], p['crc'], p['quality'], ' '.join(p['features'])))
    if len(progs) > 6:
        print('     … %d programs' % len(progs))
