import sys, json, os, collections; sys.path.insert(0, sys.argv[1])
from glbjson import glbjson
SP='/private/tmp/claude-502/-Users-nk2-Desktop-mcsm/bc65cfaa-bea6-4d67-8469-aa97361ba80c/scratchpad'
M='/Volumes/external/mcsm-data/converted/s1/meshes'; T='/Volumes/external/mcsm-data/converted/s1/textures'
meshes=json.load(open(SP+'/spike2d/meshes.json'))
named=[m for m in meshes if not m.startswith('#') and m.endswith('.d3dmesh')]
have={f.lower():f for f in os.listdir(M)}
texs=set(); missingGlb=[]; extrasTex=set(); samplerC=collections.Counter()
for m in named:
    f=have.get(m[:-8].lower()+'.glb')
    if not f: missingGlb.append(m); continue
    j=glbjson(os.path.join(M,f))
    for im in j.get('images',[]): texs.add(im.get('uri'))
    for s in j.get('samplers',[]): samplerC[(s.get('magFilter'),s.get('wrapS'))]+=1
    for mat in j.get('materials',[]):
        ex=mat.get('extras') or {}
        for k,v in ex.items():
            if isinstance(v,str) and v.endswith('.d3dtx'): extrasTex.add(v)
            if isinstance(v,dict):
                for vv in v.values():
                    if isinstance(vv,str) and vv.endswith(('.d3dtx','.png')): extrasTex.add(vv)
print('named meshes', len(named), 'unnamed handles', len(meshes)-len(named), 'missing glb', missingGlb[:5])
print('distinct texture image uris', len(texs), list(texs)[:4])
tf={x.lower() for x in os.listdir(T)}
print('uris without png present', [u for u in texs if os.path.basename(u).lower() not in tf][:5])
print('sampler kinds', samplerC.most_common(6))
print('extras texture refs (lightmap/detail etc.)', len(extrasTex), list(extrasTex)[:4])
j=glbjson(os.path.join(M, have['adv_foresttreehouse_meshesa.glb']))
print('meshesA material extras sample', json.dumps(j['materials'][0].get('extras'))[:600])
