import sys, random, collections, struct
sys.path.insert(0,'/private/tmp/claude-502/-Users-nk2-Desktop-mcsm/bc65cfaa-bea6-4d67-8469-aa97361ba80c/scratchpad/research-visual/scripts')
import cli, mesh_s1, tex_s1, names
nm=names.namemap('s1')
N=int(sys.argv[1]); seed=int(sys.argv[2])
allm=cli.names('s1','d3dmesh'); random.seed(seed); sample=random.sample(allm,N)
seen=collections.defaultdict(list); texinfo={}
bbox_bad=[]
for n in sample:
    m,b=mesh_s1.parse_mesh(data=cli.cat('s1',n))
    for i,s in enumerate(m['textures']):
        if i==0: continue
        for t in s:
            tn=nm.get(t['name'],'?')
            if len(seen[i])<6: seen[i].append((n,tn,t['flags']))
            if tn!='?' and tn not in texinfo and len(texinfo)<80:
                try:
                    tx,_=tex_s1.parse_tex(data=cli.cat('s1',tn)); texinfo[tn]=(tx['type'],tx['format'],tx['width'],tx['height'],tx['mips'],tx['gamma'],tx['alphaMode'])
                except Exception as e: texinfo[tn]=repr(e)[:80]
    comps=[(i,j,c['count'],c['type']) for i,v in enumerate(m['vbufs']) for j,c in enumerate(v['comps']) if c['type']]
    if any(c[1] in (5,7,8,10,12,3) for c in comps) and len(seen['c'])<12: seen['c'].append((n,comps,[(i,len(s)) for i,s in enumerate(m['textures']) if s],[('%x'%t['flags'],t['txIndex'][:12]) for t in m['trisets'][:2]]))
for k,v in seen.items():
    print('== slot',k)
    for x in v: print('   ',x, texinfo.get(x[1]) if len(x)==3 else '')
