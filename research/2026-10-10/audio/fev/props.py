import sys
sys.path.insert(0, '/Users/nk2/Desktop/mcsm/research/2026-10-10/audio')
import fev_events as fe
from collections import Counter, defaultdict
b = fe.Bank(sys.argv[1]); it = b.items
ctrl = {c['guid']: c for c in it['CTRL']}; curv = {c['guid']: c for c in it['CURV']}
mp = {c['guid']: c for c in it['MAP ']}; mod = {c['guid']: c for c in it['MODU']}
prm = {p['PRMB']['guid']: p['PRMB'] for p in it['PARM']}
tl = {t['TLNB']['guid']: t for t in it['TMLN']}
shown = Counter()
for k in ('WAIT','MUIT','SPIT','EVIT','GBUS','MBUS','SEFF','BEFF','PARM','PRIT'):
    for x in it[k]:
        for p in x['PRPS']:
            key = (k, p['index'] if p['index'] < 100000 else 'big', p['method'], p['type'])
            shown[key] += 1
            if shown[key] > 2: continue
            print(key, 'map', [(round(q['x'],3), round(q['y'],3)) for q in mp[p['mapping']]['points']] if p['mapping'] in mp else p['mapping'])
            for cg in p['controllers']:
                c = ctrl[cg]; inp = c['legacy_input']
                src = ('param ' + prm[inp]['name']) if inp in prm else ('timeline' if inp in tl else inp)
                print('     ctrl owner==this?', c['property_owner'][:9], 'pidx', c['property_index'], 'input', src, 'curve', [(round(q['x'],3), round(q['y'],3), q['shape'], q['type']) for q in curv[cg]['points']])
            for mg in p['modulators']:
                m = mod[mg]; print('     mod type', m['type'], 'pidx', m['property_index'], dict(m['body']))
print(shown)
print('PROP in CTRL property_index == PROP.index:', end=' ')
cc = Counter()
for k in ('WAIT','MUIT','SPIT','EVIT','GBUS','MBUS','SEFF','BEFF','PARM','PRIT'):
    for x in it[k]:
        for p in x['PRPS']:
            for cg in p['controllers']: cc[ctrl[cg]['property_index'] == p['index']] += 1
            for mg in p['modulators']: cc[('mod', mod[mg]['property_index'] == p['index'])] += 1
print(cc)
print('MAP point counts', Counter(len(m['points']) for m in it['MAP ']))
for m in it['MAP ']: print('  MAP', [(round(q['x'],3), round(q['y'],3)) for q in m['points']])
