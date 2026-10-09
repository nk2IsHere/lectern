import sys, random, collections, struct
sys.path.insert(0,'/private/tmp/claude-502/-Users-nk2-Desktop-mcsm/bc65cfaa-bea6-4d67-8469-aa97361ba80c/scratchpad/research-visual/scripts')
import cli, mesh_s1
N=int(sys.argv[1]); seed=int(sys.argv[2])
names=cli.names('s1','d3dmesh'); random.seed(seed); sample=random.sample(names,N)
c=collections.Counter(); ex={}
for n in sample:
    m,b=mesh_s1.parse_mesh(data=cli.cat('s1',n))
    assert m['_end']==m['_sectionEnd']
    v0=m['vbufs'][0]; mn=[1e30]*3; mx=[-1e30]*3
    for k in range(v0['numVerts']):
        p=struct.unpack_from('<3f',b,v0['dataOff']+k*v0['vertSize']); mn=[min(a,q) for a,q in zip(mn,p)]; mx=[max(a,q) for a,q in zip(mx,p)]
    mn0=[min(a,0) for a in mn]; mx0=[max(a,0) for a in mx]
    exact=all(abs(a-q)<1e-3 for a,q in zip(mn+mx,m['bbox'][0]+m['bbox'][1]))
    withorigin=all(abs(a-q)<1e-3 for a,q in zip(mn0+mx0,m['bbox'][0]+m['bbox'][1]))
    c['bbox exact' if exact else 'bbox == verts U origin' if withorigin else 'bbox other']+=1
    if not exact and not withorigin: ex.setdefault('bbox other',n)
    slots={j for v in m['vbufs'] for j,cc in enumerate(v['comps']) if cc['type']}
    tsf=0
    for t in m['trisets']: tsf|=t['flags']
    tex={i for i,s in enumerate(m['textures']) if s}
    c[('slot7', 7 in slots, 'normalmap tex', 2 in tex)]+=1
    c[('slot8', 8 in slots, 'toon-outline flag 0x300000', bool(tsf&0x300000))]+=1
    c[('slot5 color', 5 in slots, 'triset 0x20000 or 0x400', bool(tsf&0x20400))]+=1
    c[('slot3 weights', 3 in slots, 'single-matrix flag', bool(tsf&0x1000000))]+=1
    c[('slot4 idx', 4 in slots, 'skinned(bonepal)', bool(m['bonePalettes']))]+=1
    if 10 in slots:
        # compare slot10 with slot1/slot9
        vb=[v for v in m['vbufs'] if v['comps'][10]['type']][0]; c10=vb['comps'][10]
        vals=[struct.unpack_from('<2e',b,vb['dataOff']+k*vb['vertSize']+c10['offset']) for k in range(vb['numVerts'])]
        rng=(min(x for x,_ in vals),max(x for x,_ in vals),min(y for _,y in vals),max(y for _,y in vals))
        c[('slot10 in [0,1]', all(0<=v<=1 for v in rng), 'has lightmap tex', 1 in tex)]+=1
        ex.setdefault('slot10',(n,rng,sorted(tex)))
    if 3 in slots:
        vb=m['vbufs'][0]; c3=vb['comps'][3]
        w=[struct.unpack_from('<4h',b,vb['dataOff']+k*vb['vertSize']+c3['offset']) for k in range(vb['numVerts'])]
        ex.setdefault('weights',(n,w[:3],[struct.unpack_from('<4B',b,vb['dataOff']+k*vb['vertSize']+vb['comps'][4]['offset']) for k in range(3)]))
for k,v in sorted(c.items(),key=str): print(k,v)
print(ex)
