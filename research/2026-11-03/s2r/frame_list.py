# frame_list.py <st dir> <checksum map.json>: rdc_state.py's frame.jsonl as a readable list, each
# shader named by its `_mem` pack index (mem_checksums.json from tools/mcsm/tool/xlate_one.dart --map).
import json
import sys

st, cmap = sys.argv[1], json.load(open(sys.argv[2]))


def sid(name):
    if not name:
        return '-'
    h = name.split('.')[-1].split('_')[-1]
    return 'mem_%d' % cmap[h] if h in cmap else name


tex = json.load(open(st + '/tex.json'))
for line in open(st + '/frame.jsonl'):
    r = json.loads(line)
    s = r.get('stages', {})
    sh = ' '.join('%s=%s' % (k[0], sid(v['shader'])) for k, v in s.items())
    extra = ''
    if 'draw' in r:
        d = r['draw']
        extra = 'idx=%d inst=%d first=%d base=%d' % (d['numIndices'], d['numInstances'], d['indexOffset'],
                                                     d['baseVertex'])
        outs = ','.join('%s:%s' % (o['res'], tex.get(o['res'], {}).get('fmt', '?')) for o in r.get('outputs', []))
        extra += ' -> ' + outs
    if 'dispatch' in r:
        extra = 'grid=%s' % r['dispatch']
    print('%4d p%-3d %-40s %s %s' % (r['eid'], r['pass'], r['name'][:40], sh, extra))
