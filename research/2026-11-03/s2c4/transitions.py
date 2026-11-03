# transitions.py <slice> <exe events> <port events>: every Start Transition of
# a StyleIdleTransitionsRes in the chores the run played: agent, time, the
# transition's name, the agent's current idle (the exe's last idle start),
# its next Style Idle key, and the idles each side started in that frame.
import json, sys, re
slice_, exe_p, port_p = sys.argv[1:4]
A = 'env_orderhalltreasureroom_intro_cs_enter_1.chore'
def load(p):
    es = [json.loads(l) for l in open(p) if l.strip()]
    a = next(e for e in es if e.get('type') == 'chore_start' and str(e.get('file', '')).lower() == A)
    for e in es:
        e['rf'] = (e['frame'] - a['frame']) if 'frame' in a else round((e['t'] - a['t']) * 30)
    return es
exe, port = load(exe_p), load(port_p)
def idles(es, agent):
    pre = 'skm1_idle_' + agent.lower()
    return [(e['rf'], e['file'][len(pre):-6]) for e in es if e.get('type') == 'chore_start' and str(e.get('file', '')).lower().startswith(pre) and len(e['file']) > len(pre) + 6]
cache = {}
for e in port:
    if e.get('type') != 'chore_start': continue
    f = e['file']
    if not re.match(r'env_.*_cs_.*\.chore', f, re.I): continue
    try:
        d = json.load(open(f'{slice_}/json/chore/{f}.json'))
    except FileNotFoundError:
        continue
    ex = d['root']['$extra']
    for ag in ex['agents']:
        name = ag['mAgentName']
        keys, trans = [], []
        for i in ag['mResources']:
            r = ex['resources'][i]
            for v in r['mControlAnimation']['$extra']['values']:
                if v['$type'] != 'KeyframedValue<String>': continue
                nm = v['Baseclass_AnimatedValueInterface<T>']['Baseclass_AnimationValueInterfaceBase']['mName'].get('name')
                if nm == 'Style Idle':
                    keys += [(s['mTime'], s['mValue']) for s in v['mSamples']]
                elif r.get('$extra', {}).get('embeddedType') == 'StyleIdleTransitionsRes':
                    trans += [(s['mTime'], s['mValue']) for s in v['mSamples'] if s['mValue'].endswith(':Start Transition')]
        for t, val in trans:
            fr = e['rf'] + int(t * 30) + 1
            ei = idles(exe, name); pi = idles(port, name)
            cur = [x for x in ei if x[0] < fr]
            cur = cur[-1][1] if cur else None
            nxt = [k for k in keys if k[0] > t]
            nxt = nxt[0][1] if nxt else None
            es_ = [x[1] for x in ei if abs(x[0] - fr) <= 1]
            ps_ = [x[1] for x in pi if abs(x[0] - fr) <= 1]
            flag = '' if es_ == ps_ else '  <-- DIFF'
            print(f'{f[33:]:28} {name:7} t={t:6.3f} f{fr:5d} named={val.split(":")[0]:10} cur={cur} next={nxt} keys={[(round(a,2),b) for a,b in keys]} exe={es_} port={ps_}{flag}')
