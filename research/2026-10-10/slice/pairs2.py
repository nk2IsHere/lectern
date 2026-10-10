# (anm, skeleton) pairs with nested-chore agent remapping, starting from root chores only.
import sys, json, collections; sys.path.insert(0, sys.argv[1])
from resolve import *
SP='/private/tmp/claude-502/-Users-nk2-Desktop-mcsm/bc65cfaa-bea6-4d67-8469-aa97361ba80c/scratchpad'
NULL='0000000000000000'
cl=json.load(open(SP+'/spike2d/chore_closure.json'))
roots=json.load(open(SP+'/spike2d/roots.json'))
skel={}; sceneagents=set()
for a in scene_agents():
    sceneagents.add(a['mAgentName'].lower())
    r=lookup(a['mAgentSceneProps'],'Skeleton File')
    if r and r[0]['$handle']!=NULL: skel[a['mAgentName'].lower()]=r[0].get('file')
pairs=collections.Counter(); unbound=collections.Counter(); noskel=collections.Counter(); nofile=0
remapUsed=0; visited=set(); example=[]
def walk(s, cname, nameMap, depth, trail):
    global nofile, remapUsed
    if depth>12: return
    for ag in s['agents']:
        local=ag['name']; scene=nameMap.get(local, local)
        for i in ag['res']:
            r=s['res'][i]
            if r['type']=='Animation':
                if not r['file']: nofile+=1; continue
                sk=skel.get(scene.lower())
                if scene.lower() not in sceneagents: unbound[scene]+=1
                elif not sk: noskel[(scene, r['file'])]+=1
                else:
                    pairs[(r['file'], sk)]+=1
                    if scene=='Jesse' and depth>0 and len(example)<1: example.append(trail+[(cname,'agent '+local+' -> '+scene,'res',i,r['file'],sk)])
            elif r['type']=='Chore' and (r['file'] or r['embedded']):
                sub = r['embedded'] or cl.get((r['file'] or '').lower())
                if not sub: continue
                # remap: parent agent -> nested agent; invert to nested -> scene
                m={}
                if r['remap']:
                    remapUsed+=1
                    for parent, nested in r['remap'].items(): m[nested]=nameMap.get(parent,parent)
                else:
                    m={k:v for k,v in nameMap.items()}
                key=(r['file'] or cname+'#emb'+str(i), tuple(sorted(m.items())))
                if key in visited: continue
                visited.add(key)
                walk(sub, r['file'] or cname+'#emb', m, depth+1, trail+[(cname,'agent '+local,'res',i,'nested chore')])
for n in roots['dlog']+roots['scene']:
    s=cl.get(n.lower())
    if s: walk(s, n, {}, 0, [])
anms={a for a,s in pairs}
print('distinct anm (bound to a skinned scene agent)', len(anms))
print('distinct (anm, skeleton) pairs', len(pairs))
print('by skeleton', dict(collections.Counter(s for (a,s) in pairs)))
print('nested remaps applied', remapUsed, '; anm handles w/o file', nofile)
print('anim plays on agents not in scene (after remap)', unbound.most_common(25))
print('anim plays on scene agents w/o Skeleton File', len(noskel))
print('example chain', json.dumps(example, indent=0)[:1500])
json.dump(sorted([list(p) for p in pairs]), open(SP+'/spike2d/pairs.json','w'))
