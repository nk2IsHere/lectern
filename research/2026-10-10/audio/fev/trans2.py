import sys
sys.path.insert(0, '/Users/nk2/Desktop/mcsm/research/2026-10-10/audio')
import fev_events as fe
from collections import Counter
b = fe.Bank(sys.argv[1]); it = b.items
c = Counter()
for tl in it['TMLN']:
    tb = tl['TLNB']; mk = {m['guid']: m for m in tb['named_markers']}
    trn = {x['TRNB']['guid']: x['TRNB'] for x in tl['TRNS']}
    for x in tl['TRNS']:
        r = x['TRNB']
        c[('dest==self', r['destination']==r['guid'], 'dest in markers', r['destination'] in mk, 'self in markers', r['guid'] in mk, 'start==end', r['start']==r['end'], 'b', r['legacy_bool_38'])] += 1
        if r['destination'] in mk and r['destination'] != r['guid']:
            print('dest marker', mk[r['destination']]['name'], mk[r['destination']]['position'], 'region', r['start'], r['end'])
    c[('markers', len(tb['named_markers']), 'trns', len(tl['TRNS']))] += 1
for k, v in sorted(c.items(), key=str): print(v, k)
