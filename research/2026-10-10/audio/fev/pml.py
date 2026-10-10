import sys
sys.path.insert(0, '/Users/nk2/Desktop/mcsm/research/2026-10-10/audio')
import fev_events as fe
import stdt_layout as sl
from collections import Counter
b = fe.Bank(sys.argv[1]); it = b.items
data = open(sys.argv[2],'rb').read()
ch = [c for c in sl.riff_chunks(data) if c[0].endswith('/STDT')][0]
t = sl.parse_stdt(data[ch[1]+8:ch[1]+8+ch[2]]); strs, _ = sl.verify(t)
names = {sl.guid_str(g): s for g, s in zip(t['guids'], strs)}
prm = {p['PRMB']['guid']: p['PRMB'] for p in it['PARM']}
inst = {}
for k, body in (('MUIT','MUIB'),('SPIT','SPIB'),('PRIT','PRIB'),('EVIT','EVIB'),('WAIT','WAIB')):
    for x in it[k]: inst[x[body]['guid']] = (k, x)
for p in it['PMLO']:
    pb = p['PMLB']
    if pb['trigger_boxes']:
        pr = prm[pb['parameter']]
        print(names.get(pb['legacy_parent'], pb['legacy_parent']), 'param', pr['name'], pr['type'], (pr['minimum'], pr['maximum'], pr['default']))
        for bx in pb['trigger_boxes']:
            k, x = inst[bx['instrument']]
            print('    ', k, bx['start'], bx['length'], x.get('PRIB', {}).get('name'), 'inst.timeline', x['INST']['timeline'][:9])
print('param types', Counter(p['PRMB']['type'] for p in it['PARM']))
print('param names', Counter(p['PRMB']['name'] for p in it['PARM']).most_common(30))
print('PRMB bools', Counter((p['PRMB']['legacy_bool_a'], p['PRMB']['legacy_bool_b']) for p in it['PARM']))
print('velocity/seek', Counter((p['PRMB']['velocity'], p['PRMB']['seek_speed']) for p in it['PARM']).most_common(5))
print('event props', Counter((e['EVTB']['max_polyphony'], e['EVTB']['priority'], e['EVTB']['legacy_u8'], e['EVTB']['scheduling_mode'], e['EVTB']['doppler_scale'], e['EVTB']['polyphony_limit_behavior']) for e in it['EVNT']).most_common(10))
print('user props', [e['EVTB']['user_floats'] + e['EVTB']['user_strings'] for e in it['EVNT'] if e['EVTB']['user_floats'] or e['EVTB']['user_strings']][:5])
