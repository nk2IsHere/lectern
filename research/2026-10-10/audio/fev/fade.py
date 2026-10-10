import sys
sys.path.insert(0, '/Users/nk2/Desktop/mcsm/research/2026-10-10/audio')
import fev_events as fe
from collections import Counter
b = fe.Bank(sys.argv[1]); it = b.items
ctrl = {c['guid']: c for c in it['CTRL']}; curv = {c['guid']: c for c in it['CURV']}
tl = {t['TLNB']['guid']: t for t in it['TMLN']}
boxes = {}
for t in it['TMLN']:
    for bx in t['TLNB']['timelocked_trigger_boxes'] + t['TLNB']['trigger_boxes']:
        boxes[bx['instrument']] = bx
n = 0
for x in it['WAIT']:
    for p in x['PRPS']:
        if p['index'] != 4: continue
        bx = boxes.get(x['WAIB']['guid'])
        print('WAIT box', bx and (bx['start'], bx['length']), 'ctrls', len(p['controllers']))
        for cg in p['controllers']:
            print('    ', [(q['x'], q['y'], q['shape'], q['type']) for q in curv[cg]['points']], 'input tl', ctrl[cg]['legacy_input'] in tl, ctrl[cg]['legacy_input'] == x['INST']['timeline'])
        n += 1
    if n > 8: break
# timeline-driven controllers on BEFF
for c in it['CTRL']:
    if c['legacy_input'] in tl and c['property_index'] != 4:
        print('TL ctrl pidx', c['property_index'], [(q['x'], q['y']) for q in curv[c['guid']]['points']])
