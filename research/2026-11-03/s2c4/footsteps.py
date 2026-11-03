# footsteps.py <exe events with onscreen> <port events> <slice>: each port
# footstep (agent, frame), whether the exe started the same footstep sound in
# the same frame, and whether the exe had the agent on screen then.
import json, sys, collections
A = 'env_orderhalltreasureroom_intro_cs_enter_1.chore'
names = json.load(open(sys.argv[3] + '/audio/events.json'))
ex = [json.loads(l) for l in open(sys.argv[1]) if l.strip()]
po = [json.loads(l) for l in open(sys.argv[2]) if l.strip()]
ea = next(e for e in ex if e.get('type') == 'chore_start' and e.get('file', '').lower() == A)
pa = next(e for e in po if e.get('type') == 'chore_start' and e.get('file', '').lower() == A)
ef = lambda e: e['frame'] - ea['frame']
pf = lambda e: round((e['t'] - pa['t']) * 30)
vis = collections.defaultdict(list)
for e in ex:
    if e['type'] == 'onscreen':
        vis[e['agent']].append((ef(e), e['on']))
def on(agent, f):
    s = None
    for fr, v in vis[agent]:
        if fr <= f: s = v
    return s
exe_fs = collections.Counter()
for e in ex:
    if e['type'] == 'sound' and e.get('state') == 'start' and '/Footsteps/' in names.get(e.get('guid', ''), ''):
        exe_fs[ef(e)] += 1
port_fs = [(pf(e) + 1, e['agent']) for e in po if e['type'] == 'footstep']
stats = collections.Counter()
for f, agent in port_fs:
    m = exe_fs[f] > 0
    if m: exe_fs[f] -= 1
    stats[(m, on(agent, f - 1))] += 1
    if not m and len(sys.argv) > 4: print(f / 30, agent, 'on' if on(agent, f - 1) else 'off')
print('port footsteps: (matched in exe, agent on screen in exe) ->', dict(stats))
print('exe-only footsteps left:', sum(exe_fs.values()))
