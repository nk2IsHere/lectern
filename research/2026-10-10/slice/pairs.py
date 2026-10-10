import sys, json, collections; sys.path.insert(0, sys.argv[1])
from resolve import *
SP='/private/tmp/claude-502/-Users-nk2-Desktop-mcsm/bc65cfaa-bea6-4d67-8469-aa97361ba80c/scratchpad'
NULL='0000000000000000'
cl=json.load(open(SP+'/spike2d/chore_closure.json'))
skel={}
for a in scene_agents():
    r=lookup(a['mAgentSceneProps'],'Skeleton File')
    if r and r[0]['$handle']!=NULL: skel[a['mAgentName'].lower()]=r[0].get('file')
sceneagents={a['mAgentName'].lower() for a in scene_agents()}
pairs=collections.Counter(); unknownAgents=collections.Counter(); noSkel=collections.Counter()
anms=set(); anmAgents=collections.defaultdict(set); kinds=collections.Counter(); unboundRes=0
example=None
def walk(s, cname):
    global unboundRes, example
    bound=set()
    for ag in s['agents']:
        an=ag['name']
        for i in ag['res']:
            bound.add(i)
            r=s['res'][i]; kinds[r['type']]+=1
            if r['type']=='Animation':
                f=r['file']; anms.add(f); anmAgents[f].add(an)
                if an.lower() not in sceneagents: unknownAgents[an]+=1
                elif an.lower() not in skel: noSkel[(an,f)]+=1
                else:
                    pairs[(f, skel[an.lower()])]+=1
                    if example is None and an=='Jesse': example=(cname, i, f, an, skel[an.lower()])
    unboundRes+=len(s['res'])-len(bound)
    for r in s['res']:
        if r['embedded']: walk(r['embedded'], cname+'#embedded')
for n,s in cl.items():
    if s: walk(s, n)
print('resource kinds bound to agents', dict(kinds))
print('resources not bound to any agent', unboundRes)
print('distinct anm', len(anms))
print('distinct (anm, skeleton) pairs', len(pairs))
print('by skeleton', collections.Counter(s for (a,s) in pairs))
print('anm played by >1 skeleton:', sum(1 for a in anms if len({s for (x,s) in pairs if x==a})>1))
print('chore agents not in scene', unknownAgents.most_common(30))
print('anims on scene agents w/o skeleton', len(noSkel), list(noSkel)[:15])
print('example', example)
json.dump(sorted(pairs), open(SP+'/spike2d/pairs.json','w'))
