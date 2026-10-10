import sys, json, collections; sys.path.insert(0, sys.argv[1])
from resolve import *
NULL='0000000000000000'
kinds=collections.Counter(); bykind=collections.defaultdict(list)
meshes=set(); skels=collections.Counter(); charmeshes={}; lighttypes=collections.Counter(); missingprops=set()
rows=[]
for a in scene_agents():
    ps=a['mAgentSceneProps']; name=a['mAgentName']
    anc=allparents(ps)
    for f in anc:
        if f.endswith('.prop') and loadprop(f) is None: missingprops.add(f)
    def val(k):
        r=lookup(ps,k); return r[0] if r else None
    m=val('D3D Mesh'); ml=val('D3D Mesh List') or []
    sk=val('Skeleton File')
    ms=[]
    if m and m.get('$handle')!=NULL: ms.append(m.get('file') or m['$handle'])
    ms+= [x.get('file') or x['$handle'] for x in ml if x.get('$handle')!=NULL]
    skn = sk.get('file') if sk and sk.get('$handle')!=NULL else None
    if 'module_light.prop' in anc: k='light'
    elif 'module_camera.prop' in anc: k='camera'
    elif skn and ms: k='skinned(character/animal/prop)'
    elif ms: k='mesh'
    elif 'group.prop' in anc: k='group'
    elif name.endswith('.scene'): k='scene-agent'
    else: k='other:'+(','.join(p.get('file','?') for p in ps['parents']))
    kinds[k.split(':')[0]]+=1; bykind[k].append(name)
    meshes.update(ms)
    if skn: skels[skn]+=1; charmeshes[name]=(skn,ms)
    if k=='light':
        lt=val('Light Type'); lighttypes[lt['mLightType']]+=1
print('kinds', dict(kinds))
for k,v in bykind.items():
    if k.startswith('other') : print(' ',k, v)
print('skinned agents:', len(charmeshes))
for n,(s,ms) in charmeshes.items(): print('  ',n,s,len(ms),'meshes')
print('distinct skeletons', dict(skels))
print('distinct meshes', len(meshes))
print('light types', dict(lighttypes))
print('missing prop files in chains', sorted(missingprops))
json.dump(sorted(meshes), open(sys.argv[2],'w'))
