import sys, random, collections, struct
sys.path.insert(0,'/private/tmp/claude-502/-Users-nk2-Desktop-mcsm/bc65cfaa-bea6-4d67-8469-aa97361ba80c/scratchpad/research-visual/scripts')
import cli, mesh_s2
N=int(sys.argv[1]); seed=int(sys.argv[2])
names=cli.names('s2','d3dmesh'); random.seed(seed); sample=random.sample(names,min(N,len(names)))
extra=sys.argv[3:]
sample=extra+sample
st=collections.Counter(); attrs=collections.Counter(); ibf=collections.Counter(); vers=collections.Counter(); flags=collections.Counter(); nlods=collections.Counter(); fails=[]; tct=collections.Counter(); posscale=collections.Counter(); internal=collections.Counter(); bbox=collections.Counter(); idxok=collections.Counter(); nvs=collections.Counter(); ibcount=collections.Counter(); usage=collections.Counter(); ex={}
for n in sample:
    try:
        d=cli.cat('s2',n)
        m,b=mesh_s2.parse_mesh(data=d)
        md=m['meshData']
        assert md['_asyncEnd']==md['_fileEnd'], 'async %d != %d'%(md['_asyncEnd'],md['_fileEnd'])
        st['ok']+=1; vers[(m['version'],m['classVersions']['D3DMesh'])]+=1; flags['%x'%md['flags']]+=1; nlods[len(md['lods'])]+=1; nvs[len(md['vstates'])]+=1
        for k in md['tcTransforms']: tct[k]+=1
        posscale[(md['posScale']==(1.0,1.0,1.0), md['posOffset']==(0.0,0.0,0.0), md['posWScale']==(0.0,0.0,0.0))]+=1
        for (nm,t,v) in m['internal']:
            internal['ok' if isinstance(v,dict) else str(v)[:60]]+=1
        for vs in md['vstates']:
            ibcount[len(vs['ib'])]+=1
            for a in vs['attrs']:
                attrs[(a['attr'],a['attrIndex'],a['fmt'])]+=1; ex.setdefault((a['attr'],a['attrIndex'],a['fmt']),n)
            for x in vs['ib']: ibf[(x['fmt'],x['stride'],x['usage'])]+=1
            for x in vs['vb']: usage[x['usage']]+=1
        # bbox + index check on first vertex state
        vs=md['vstates'][0]; pa=[a for a in vs['attrs'] if a['attr']==0][0]
        vb=vs['vb'][pa['buf']]
        if pa['fmt']==3:
            mn=[1e30]*3; mx=[-1e30]*3
            for k in range(vb['count']):
                p=struct.unpack_from('<3f',b,vb['dataOff']+k*vb['stride']+pa['off'])
                mn=[min(x,y) for x,y in zip(mn,p)]; mx=[max(x,y) for x,y in zip(mx,p)]
            bbox[all(abs(x-y)<1e-3 for x,y in zip(mn,md['bbox'][0])) and all(abs(x-y)<1e-3 for x,y in zip(mx,md['bbox'][1]))]+=1
        else: bbox['posfmt%d'%pa['fmt']]+=1
        ib=vs['ib'][0]
        if ib['stride']==2:
            idx=struct.unpack_from('<%dH'%ib['count'],b,ib['dataOff']); idxok[max(idx)<vb['count'] if idx else True]+=1
        # batch index coverage
        for l in md['lods']:
            s0=sum(x['nidx'] for x in l['batches0'])
            st['b0sum==IB0' if s0==md['vstates'][l['vstateIdx']]['ib'][0]['count'] else 'b0sum!=IB0']+=1
    except Exception as e:
        st['fail']+=1; fails.append((n,repr(e)[:200]))
print('S2 MESH sample',len(sample),dict(st)); print(' versions',vers); print(' meshdata flags',flags); print(' nLODs',nlods,' nVertexStates',nvs,' nIB',ibcount)
print(' posScale==1,posOffset==0,posWScale==0:',posscale)
print(' tcTransform slots present',tct); print(' internal resources',internal.most_common(8))
print(' bbox matches verts',bbox,' idx<count',idxok)
print(' IB (fmt,stride,usage)',ibf); print(' VB usage',usage)
print(' attributes (attr,attrIndex,fmt):'); [print('    ',k,v,ex[k]) for k,v in sorted(attrs.items())]
print(' fails',fails[:12])
