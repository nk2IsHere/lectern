import sys
sys.path.insert(0, '/Users/nk2/Desktop/mcsm/research/2026-10-10/audio')
import fev_events as fe
from collections import Counter
b = fe.Bank(sys.argv[1]); it = b.items
wait = {x['WAIB']['guid']: x for x in it['WAIT']}
wav = {w['guid']: w for w in it['WAV ']}
fsb = b.fsbs[0]['samples']
for k in ('WAIT','MUIT','SPIT','PRIT','EVIT'):
    X = [x['INST'] for x in it[k]]
    print('==', k, len(X))
    for f in ('volume','pitch','loop_count','flags','offset_3d_distance','trigger_chance_percent','autopitch_reference','initial_seek_position','max_polyphony','polyphony_limit_behavior'):
        print('   %-26s %s' % (f, Counter(round(x[f],3) if isinstance(x[f], float) else x[f] for x in X).most_common(8)))
    print('   %-26s %s' % ('trigger_delay', Counter(tuple(x['trigger_delay']) for x in X).most_common(4)))
    print('   %-26s %s' % ('quantization', Counter(tuple(x['quantization'].values()) for x in X).most_common(4)))
    print('   %-26s %s' % ('routable layout/mask', Counter((x['routable']['channel_layout'], x['routable']['channel_mask']) for x in X).most_common(6)))
print('WAIB legacy loading mode', Counter(x['WAIB']['legacy_loading_mode'] for x in it['WAIT']))
# flags vs box length relation
rel = Counter()
for t in it['TMLN']:
    for bx in t['TLNB']['timelocked_trigger_boxes']:
        w = wait[bx['instrument']]; v = wav[w['WAIB']['waveform']]; s = fsb[v['subsound_index']]
        c = 'eq' if abs(bx['length']-s['frames'])<=1 else ('lt' if bx['length']<s['frames'] else 'gt')
        rel[(c, w['INST']['flags'], w['INST']['initial_seek_position'] != 0)] += 1
print('box-vs-frames, flags, seek!=0:', sorted(rel.items()))
