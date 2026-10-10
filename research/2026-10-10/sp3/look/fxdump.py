"""Dump the VS/PS of MCSM effect programs matching an effect index and exact feature set.
Usage: fxdump.py <pack.json> <pack.stream> <effect> <quality> FEATURE ...   ('-' = no features)"""
import json, sys
sys.path.insert(0, '/Users/nk2/Desktop/mcsm/research/2026-10-10/sp3/look')
from d3d9dis import disasm
d = json.load(open(sys.argv[1])); s = open(sys.argv[2], 'rb').read()
eff, q = int(sys.argv[3]), int(sys.argv[4])
want = set(f for f in sys.argv[5:] if f != '-')
for i, p in enumerate(d['programs']):
    if p['effect'] == eff and p['quality'] == q and set(p['features']) == want:
        print('# program', i, 'effect', eff, 'quality', q, sorted(want), 'samplers', p['samplers'])
        for k, ps in enumerate(p['passes']):
            print('# pass', k, 'renderstate', [hex(x) for x in ps['rs']], 'mask', [hex(x) for x in ps['rsMask']])
            for slot in ('vs', 'ps'):
                j = ps[slot]
                if j < 0: continue
                sh = d['shaders'][j]
                print('## %s shader %d (%d bytes)' % (slot, j, sh['size']))
                print(disasm(s[sh['offset']:sh['offset'] + sh['size']]))
        break
else:
    print('no such program')
