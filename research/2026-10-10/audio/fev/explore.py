import sys, os
sys.path.insert(0, '/Users/nk2/Desktop/mcsm/research/2026-10-10/audio')
import fev_events as fe
from collections import Counter, defaultdict
b = fe.Bank(sys.argv[1])
it = b.items
idx = {}
def add(kind, g):
    idx.setdefault(g, []).append(kind)
for e in it['EVNT']: add('EVTB', e['EVTB']['guid'])
for t in it['TMLN']: add('TLNB', t['TLNB']['guid'])
for p in it['PMLO']: add('PMLB', p['PMLB']['guid'])
for p in it['PARM']: add('PRMB', p['PRMB']['guid'])
for k, body in (('MUIT','MUIB'),('SPIT','SPIB'),('PRIT','PRIB'),('EVIT','EVIB'),('WAIT','WAIB')):
    for x in it[k]: add(k, x[body]['guid'])
for w in it['WAV ']: add('WAV', w['guid'])
for k, body in (('IBUS','IBSB'),('GBUS','GBSB'),('RBUS','RBSB'),('MBUS','MBSB')):
    for x in it[k]: add(k, x[body]['guid'])
for k, body in (('BEFF','BEFB'),('SEFF','SEFB')):
    for x in it[k]: add(k, x[body]['guid'])
for c in it['CTRL']: add('CTRL', c['guid'])
for c in it['CURV']: add('CURV', c['guid'])
for c in it['MAP ']: add('MAP', c['guid'])
for c in it['MODU']: add('MODU', c['guid'])
for t in it['TRAN']: add('TRNB', t['TRNB']['guid'])
dup = Counter(tuple(v) for v in idx.values() if len(v) > 1)
print('guid collisions across tables:', dup)
def kind(g):
    if g == fe.ZERO: return 'ZERO'
    return '+'.join(idx.get(g, ['?']))
def tally(name, gs):
    print('%-40s %s' % (name, dict(Counter(kind(g) for g in gs))))
E = it['EVNT']
tally('EVTB.snapshot', [e['EVTB']['snapshot'] for e in E])
tally('EVTB.timeline', [e['EVTB']['timeline'] for e in E])
tally('EVTB.input_bus', [e['EVTB']['input_bus'] for e in E])
tally('EVTB.master_track', [e['EVTB']['master_track'] for e in E])
tally('EVTB.parameter_layouts', [g for e in E for g in e['EVTB']['parameter_layouts']])
T = it['TMLN']
tally('TLNB.legacy_parent', [t['TLNB']['legacy_parent'] for t in T])
tally('TLNB.trigger_boxes.inst', [x['instrument'] for t in T for x in t['TLNB']['trigger_boxes']])
tally('TLNB.timelocked.inst', [x['instrument'] for t in T for x in t['TLNB']['timelocked_trigger_boxes']])
tally('TMLN.CTRO', [g for t in T for g in t['CTRO']])
tally('TRNB.destination', [x['TRNB']['destination'] for t in T for x in t['TRNS']])
tally('TRNB.cond.param', [x['TRNB']['condition']['parameter'] for t in T for x in t['TRNS']])
tally('TRTL.tl.inst', [y['instrument'] for t in T for x in t['TRNS'] for y in x['TRTL']['timelocked_trigger_boxes']])
tally('TRTL.trig.inst', [y['instrument'] for t in T for x in t['TRNS'] for y in x['TRTL']['triggered_trigger_boxes']])
P = it['PMLO']
tally('PMLB.parameter', [p['PMLB']['parameter'] for p in P])
print('PMLB guid==parameter', Counter(p['PMLB']['guid']==p['PMLB']['parameter'] for p in P))
tally('PMLB.legacy_parent', [p['PMLB']['legacy_parent'] for p in P])
tally('PMLB.boxes.inst', [x['instrument'] for p in P for x in p['PMLB']['trigger_boxes']])
tally('PMLO.CTRO', [g for p in P for g in p['CTRO']])
tally('PRMB.legacy_guids', [g for p in it['PARM'] for g in p['PRMB']['legacy_guids']])
print('PRMB legacy==[self]', Counter(p['PRMB']['legacy_guids']==[p['PRMB']['guid']] for p in it['PARM']))
I = [(k, x) for k in ('MUIT','SPIT','PRIT','EVIT','WAIT') for x in it[k]]
for k in ('MUIT','SPIT','PRIT','EVIT','WAIT'):
    tally('INST.timeline (%s)' % k, [x['INST']['timeline'] for x in it[k]])
    tally('INST.routable (%s)' % k, [x['INST']['routable']['output'] for x in it[k]])
    tally('INST.control_param (%s)' % k, [x['INST']['control_parameter'] for x in it[k]])
tally('PLST entries', [e['instrument'] for k in ('MUIT','SPIT') for x in it[k] for e in x['PLST']['entries']])
tally('EVIB.event', [x['EVIB']['event'] for x in it['EVIT']])
tally('EVIB.stub.param', [s['parameter'] for x in it['EVIT'] for s in x['EVIB']['parameter_stubs']])
tally('WAIB.waveform', [x['WAIB']['waveform'] for x in it['WAIT']])
tally('CTRL.property_owner', [c['property_owner'] for c in it['CTRL']])
tally('CTRL.legacy_input', [c['legacy_input'] for c in it['CTRL']])
tally('CTRL.curve', [c['curve'] for c in it['CTRL']])
print('CTRL curve==self', Counter(c['curve']==c['guid'] for c in it['CTRL']))
tally('CURV.owner', [c['owner'] for c in it['CURV']])
tally('MODU.owner', [c['owner'] for c in it['MODU']])
props = []
for k, v in it.items():
    if isinstance(v, list):
        for x in v:
            if isinstance(x, dict) and 'PRPS' in x:
                for p in x['PRPS']: props.append((k, p))
tally('PROP.mapping', [p['mapping'] for k,p in props])
tally('PROP.controllers', [g for k,p in props for g in p['controllers']])
tally('PROP.modulators', [g for k,p in props for g in p['modulators']])
print('PROP owner kind x index:', Counter((k, p['index'], p['method'], p['type']) for k,p in props).most_common(40))
for k in ('IBUS','GBUS','RBUS'):
    body = {'IBUS':'IBSB','GBUS':'GBSB','RBUS':'RBSB'}[k]
    tally('%s.routable' % k, [x[body]['routable']['output'] for x in it[k]])
tally('SEFB.return', [x['SEFB']['return_bus'] for x in it['SEFF']])
tally('BUS.prefader', [g for k in ('IBUS','GBUS','RBUS','MBUS') for x in it[k] for g in x['BUS ']['prefader_effects']])
tally('BUS.postfader', [g for k in ('IBUS','GBUS','RBUS','MBUS') for x in it[k] for g in x['BUS ']['postfader_effects']])
