import sys
sys.path.insert(0, '/Users/nk2/Desktop/mcsm/research/2026-10-10/audio')
import fev_events as fe
from collections import Counter
strings = fe.load_strings(sys.argv[2])
b = fe.Bank(sys.argv[1]); ix = fe.Index(b)
def kind(g):
    if g == fe.ZERO: return 'ZERO'
    ks = [k for k, t in ix.by.items() if g in t]
    return '+'.join(ks) or ('str:' + strings[g] if g in strings else '?')
c = Counter()
for g, v in ix.by['EVNT'].items():
    e = v['EVTB']
    c[(e['snapshot'] != fe.ZERO, 'snap==guid' if e['snapshot']==g else 'snap!=guid', kind(e['input_bus'])[:30], kind(e['master_track'])[:20], kind(e['timeline']))] += 1
for k, v in c.items(): print(v, k)
# mixer: GBUS outputs, MBUS w/o events
evm = {v['EVTB']['master_track'] for v in ix.by['EVNT'].values()}
print('MBUS not an event master track:', [(g, strings.get(g)) for g in ix.by['MBUS'] if g not in evm])
print('GBUS outputs:', Counter(kind(v['GBSB']['routable']['output'])[:40] for v in ix.by['GBUS'].values()))
print('GBUS with paths:', sum(1 for g in ix.by['GBUS'] if g in strings), 'of', len(ix.by['GBUS']))
print('IBUS:', [(g, strings.get(g), kind(v['IBSB']['routable']['output'])) for g, v in ix.by['IBUS'].items()])
print('RBUS:', [(g, strings.get(g)) for g in ix.by['RBUS']])
print('VCA:', [(g, strings.get(g)) for g in ix.by['VCA ']][:3])
print('5 events:', [(strings.get(g), v['EVTB']['snapshot']==fe.ZERO) for g, v in ix.by['EVNT'].items() if v['EVTB']['snapshot']==fe.ZERO])
sn = list(ix.by['SNAP'].values())[0]['SNAB']
print('snapshot entry targets:', Counter(kind(x['target'])[:30] for v in ix.by['SNAP'].values() for x in v['SNAB']['entries']))
print('snapshot property idx:', Counter(x['property_index'] for v in ix.by['SNAP'].values() for x in v['SNAB']['entries']).most_common(10))
