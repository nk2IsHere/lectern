import sys, json, collections, re; sys.path.insert(0, sys.argv[1])
from resolve import *
NULL='0000000000000000'
J='/Volumes/external/mcsm-data/converted/s1/json'
def handles(o, out, path=''):
    if isinstance(o, dict):
        if '$handle' in o and o['$handle']!=NULL:
            out.append((o.get('file'), o['$handle'], path))
        for k,v in o.items(): handles(v, out, path+'/'+k if not k.startswith('$') else path)
    elif isinstance(o, list):
        for v in o: handles(v, out, path)
dl=json.load(open(J+'/dlog/env_forestTreehouse.dlog.json'))
out=[]; handles(dl, out)
ext=collections.Counter((f.rsplit('.',1)[-1] if f else '?') for f,h,p in out)
print('dlog handle kinds', ext)
dlchores=sorted({f for f,h,p in out if f and f.endswith('.chore')})
print('dlog distinct chores', len(dlchores))
print('dlog unnamed handles sample', [(h,p) for f,h,p in out if not f][:10])
# scene agent props + prop chains
sc=json.load(open(J+'/scene/adv_forestTreehouse.scene.json'))
out2=[]; handles(sc, out2)
print('scene handle kinds', collections.Counter((f.rsplit('.',1)[-1] if f else '?') for f,h,p in out2))
seen=set(); out3=[]
for a in scene_agents():
    for f in allparents(a['mAgentSceneProps']):
        if f in seen: continue
        seen.add(f); d=loadprop(f)
        if d: handles(d, out3)
print('prop-chain handle kinds', collections.Counter((f.rsplit('.',1)[-1] if f else '?') for f,h,p in out3))
scchores=sorted({f for f,h,p in out2+out3 if f and f.endswith('.chore')})
print('scene+prop chores', len(scchores))
exp=set(os.listdir(J+'/chore'))
roots=sorted(set(dlchores)|set(scchores))
print('roots', len(roots), 'of which in existing slice export', sum(1 for r in roots if r+'.json' in exp))
json.dump({'dlog':dlchores,'scene':scchores}, open(sys.argv[2],'w'))
print('slice export chores not in roots:', sorted(e[:-5] for e in exp if e[:-5] not in roots)[:40])
