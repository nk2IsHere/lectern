import sys, json, collections; sys.path.insert(0, sys.argv[1])
from resolve import *
NULL='0000000000000000'
c=collections.Counter(); ex={}
def walk(o, ctx):
    if isinstance(o, dict):
        if '$handle' in o and o['$handle']!=NULL and 'file' not in o:
            c[ctx]+=1; ex.setdefault(ctx, o['$handle'])
        for v in o.values(): walk(v, ctx)
    elif isinstance(o, list):
        for v in o: walk(v, ctx)
for a in scene_agents():
    for pr in a['mAgentSceneProps']['props']:
        walk(pr['value'], ('scene', pr['type']))
    for p in a['mAgentSceneProps']['parents']:
        if 'file' not in p: c[('scene-parent',)]+=1
seen=set()
for a in scene_agents():
    for f in allparents(a['mAgentSceneProps']):
        if f in seen: continue
        seen.add(f); d=loadprop(f)
        if d:
            for pr in d['props']: walk(pr['value'], ('prop', pr['type']))
print(c); print(ex)
