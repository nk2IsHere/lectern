import sys, json, collections; sys.path.insert(0, sys.argv[1])
from crc import crc64
from resolve import *
NULL='0000000000000000'
def lookup_h(ps, h):
    for pr in ps['props']:
        if pr['key']['$sym']==h: return pr['value']
    for p in ps['parents']:
        f=p.get('file'); d=loadprop(f) if f else None
        if d:
            r=lookup_h(d,h)
            if r is not None: return r
    return None
inst=0; vis=0; nokey=0; distinctVis=set(); agentsStartHidden=0; perAgent=[]
for a in scene_agents():
    ps=a['mAgentSceneProps']
    sv=lookup(ps,'Scene: Start Visibility')[0]
    if not sv: agentsStartHidden+=1
    m=lookup(ps,'D3D Mesh'); ml=lookup(ps,'D3D Mesh List')
    ms=([m[0]['file']] if m and m[0]['$handle']!=NULL and 'file' in m[0] else [])+[x['file'] for x in (ml[0] if ml else []) if 'file' in x]
    v=0
    for f in ms:
        inst+=1
        r=lookup_h(ps, crc64('Mesh %s - Visible'%f[:-8]))
        if r is None: nokey+=1; r=True
        if r: vis+=1; v+=1; distinctVis.add(f.lower())
    if ms: perAgent.append((a['mAgentName'], len(ms), v, sv))
print('agent-mesh instances', inst, 'visible by key', vis, '(no key -> assumed visible:', nokey, ')')
print('distinct meshes visible at start', len(distinctVis))
print('agents with Scene: Start Visibility = false', agentsStartHidden)
for r in perAgent:
    if r[0] in ('Jesse','Axel','Olivia','Reuben','Sheep01','obj_sugarCaneBlocks','obj_montageFlowerTileForegroundForestTreehouseABlocks','obj_montageSandABlocks','obj_montageStonePunchingMineForestTreehouseBlocks','adv_forestTreehouse_meshesA'): print('  ',r)
