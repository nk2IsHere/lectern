import sys, json; sys.path.insert(0, sys.argv[1])
from resolve import *
NULL='0000000000000000'
out={}
for a in scene_agents():
    ps=a['mAgentSceneProps']
    r=lookup(ps,'Skeleton File')
    if not (r and r[0]['$handle']!=NULL): continue
    sk=r[0]['file']
    m=lookup(ps,'D3D Mesh'); ml=lookup(ps,'D3D Mesh List')
    ms=([m[0]['file']] if m and m[0]['$handle']!=NULL and 'file' in m[0] else [])+[x['file'] for x in (ml[0] if ml else []) if 'file' in x]
    out.setdefault(sk,set()).update(ms)
json.dump({k:sorted(v) for k,v in out.items()}, open(sys.argv[2],'w'), indent=0)
print({k:len(v) for k,v in out.items()})
