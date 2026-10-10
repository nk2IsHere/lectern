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
ev = {e['EVTB']['guid']: e for e in it['EVNT']}
wait = {x['WAIB']['guid']: x for x in it['WAIT']}
wav = {w['guid']: w for w in it['WAV ']}
fsb = b.fsbs[0]['samples']
for tl in it['TMLN']:
    if not tl['TRNS']: continue
    tb = tl['TLNB']; e = tb['legacy_parent']
    print('EVENT', names.get(e, e), 'named markers', [(m['name'], m['position']) for m in tb['named_markers']])
    for bx in tb['timelocked_trigger_boxes']:
        w = wait[bx['instrument']]; s = fsb[wav[w['WAIB']['waveform']]['subsound_index']]
        print('    box', bx['start'], bx['length'], 'frames', s['frames'], s['name'][:50])
    for bx in tb['trigger_boxes']:
        print('    abox', bx['start'], bx['length'], bx['instrument'])
    for x in tl['TRNS']:
        r = x['TRNB']; tt = x['TRTL']
        print('    TRNB self=%s start=%d end=%d cond=%s q=%s chance=%.1f flags=%d b=%d | TRTL len=%d lists=%d/%d/%d leadin=%d leadout=%d curves=%d/%d map=%s' % (
            'Y' if r['destination']==r['guid'] else r['destination'][:9], r['start'], r['end'],
            (r['condition']['parameter'][:9], r['condition']['minimum'], r['condition']['maximum']),
            tuple(r['quantization'].values()), r['chance_percent'], r['flags'], r['legacy_bool_38'],
            tt['length'], len(tt['first_list']), len(tt['timelocked_trigger_boxes']), len(tt['triggered_trigger_boxes']),
            tt['lead_in'], tt['lead_out'], len(tt['lead_in_curves']), len(tt['lead_out_curves']), tt['curve_mapping'][:9]))
