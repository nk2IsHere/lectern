import sys, json, os; sys.path.insert(0, sys.argv[1])
from glbjson import glbjson
SP='/private/tmp/claude-502/-Users-nk2-Desktop-mcsm/bc65cfaa-bea6-4d67-8469-aa97361ba80c/scratchpad'
C='/Volumes/external/mcsm-data/converted/s1'
meshes=[m for m in json.load(open(SP+'/spike2d/meshes.json')) if m.endswith('.d3dmesh')]
mh={f.lower():f for f in os.listdir(C+'/meshes')}
ms=0; uris=set()
for m in meshes:
    f=os.path.join(C,'meshes',mh[m[:-8].lower()+'.glb']); ms+=os.path.getsize(f)
    j=glbjson(f)
    for im in j.get('images',[]): uris.add(im['uri'])
    for mat in j.get('materials',[]):
        def w(o):
            if isinstance(o,dict): [w(v) for v in o.values()]
            elif isinstance(o,list): [w(v) for v in o]
            elif isinstance(o,str) and o.endswith('.png'): uris.add(o)
        w(mat.get('extras'))
th={f.lower():f for f in os.listdir(C+'/textures')}
ts=sum(os.path.getsize(os.path.join(C,'textures',th[os.path.basename(u).lower()])) for u in uris)
ah={f.lower():f for f in os.listdir(C+'/animations')}
pairs=json.load(open(SP+'/spike2d/pairs.json'))
js=[os.path.getsize(os.path.join(C,'animations',ah[a[:-4].lower()+'.glb'])) for a,s in pairs if a[:-4].lower()+'.glb' in ah]
avg=sum(js)/len(js) if js else 0
print(f'meshes {len(meshes)} {ms/1e6:.1f} MB; textures {len(uris)} {ts/1e6:.1f} MB; clips {len(pairs)} est {avg*len(pairs)/1e6:.1f} MB (avg {avg/1e3:.0f} KB from {len(js)} existing)')
