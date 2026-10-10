import sys
sys.path.insert(0, '/Users/nk2/Desktop/mcsm/research/2026-10-10/audio')
import fev_events as fe
from collections import Counter
b = fe.Bank(sys.argv[1]); it = b.items
wait = {x['WAIB']['guid']: x for x in it['WAIT']}
wav = {w['guid']: w for w in it['WAV ']}
fsb = b.fsbs[0]['samples']
ratios = Counter(); rows = []
for t in it['TMLN']:
    for bx in t['TLNB']['timelocked_trigger_boxes']:
        w = wait[bx['instrument']]; v = wav[w['WAIB']['waveform']]
        s = fsb[v['subsound_index']] if v['sound_bank_index'] == 0 and v['subsound_index'] < len(fsb) else None
        if s is None: continue
        rows.append((bx['start'], bx['length'], s['frames'], s['rate'], w['INST']['loop_count'], s.get('name')))
        ratios['eq' if bx['length']==s['frames'] else ('lt' if bx['length']<s['frames'] else 'gt')] += 1
print(ratios)
for r in rows[:25]: print(r)
print('loop counts', Counter(w['INST']['loop_count'] for w in it['WAIT']))
print('wav bank idx', Counter(v['sound_bank_index'] for v in it['WAV ']), 'max sub', max(v['subsound_index'] for v in it['WAV ']), 'fsb n', len(fsb))
# name GUID vs WAV guid
m = Counter()
for v in it['WAV ']:
    s = fsb[v['subsound_index']]; n = s['name']
    g = n[n.rfind('{'):] if '{' in n else None
    m[g == v['guid']] += 1
print('FSB name {guid} == WAV guid:', m)
print('subsound indices unique', len(set(v['subsound_index'] for v in it['WAV '])), len(it['WAV ']))
