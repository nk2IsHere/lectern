import sys, json, collections; sys.path.insert(0, sys.argv[1])
from resolve import *
SP='/private/tmp/claude-502/-Users-nk2-Desktop-mcsm/bc65cfaa-bea6-4d67-8469-aa97361ba80c/scratchpad'
cl=json.load(open(SP+'/spike2d/chore_closure.json'))
sceneagents={a['mAgentName'].lower() for a in scene_agents()}
# who owns each nested chore (parent chore, parent agent)
owners=collections.defaultdict(set)
for n,s in cl.items():
    if not s: continue
    for ag in s['agents']:
        for i in ag['res']:
            r=s['res'][i]
            if r['type']=='Chore' and r['file']: owners[r['file'].lower()].add(ag['name'])
for n,s in cl.items():
    if not s: continue
    names=[a['name'] for a in s['agents']]
    odd=[x for x in names if x.lower() not in sceneagents]
    if odd: print(n, 'agents', names, '| owners', sorted(owners.get(n,[])), '| via', s['via'])
