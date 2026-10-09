import sys, random, collections, struct, traceback
sys.path.insert(0,'/private/tmp/claude-502/-Users-nk2-Desktop-mcsm/bc65cfaa-bea6-4d67-8469-aa97361ba80c/scratchpad/research-visual/scripts')
import cli, mesh_s1
N=int(sys.argv[1]); seed=int(sys.argv[2]) if len(sys.argv)>2 else 1
names=cli.names('s1','d3dmesh'); random.seed(seed); sample=random.sample(names,min(N,len(names)))
st=collections.Counter(); comps=collections.Counter(); fails=[]; vers=collections.Counter(); flags=collections.Counter(); ifmt=collections.Counter(); tsflags=collections.Counter(); texslots=collections.Counter(); alpha=collections.Counter(); strides=collections.Counter(); bboxok=0; idxok=0; lt=0; uvgen=collections.Counter()
for n in sample:
    try:
        d=cli.cat('s1',n)
        m,b=mesh_s1.parse_mesh(data=d)
        assert m['_end']==m['_sectionEnd'], 'end %d != %d'%(m['_end'],m['_sectionEnd'])
        st['ok']+=1; vers[m['version']]+=1; flags['%08x'%m['flags']]+=1; ifmt[m['ibuf']['format']]+=1
        for i,v in enumerate(m['vbufs']):
            strides[(i,v['vertSize'])]+=1
            for j,c in enumerate(v['comps']):
                if c['type']: comps[(i,j,c['count'],c['type'])]+=1
        for t in m['trisets']:
            tsflags['%x'%t['flags']]+=1; alpha[t['alphaMode']]+=1; uvgen[t['uvGenMode']]+=1
            if t['triStrips']: st['tristrips_nonempty']+=1
        for i,s in enumerate(m['textures']):
            if s: texslots[i]+=1
        if m['ltPalettes']: lt+=1
        # bbox check
        v0=m['vbufs'][0]; pc=v0['comps'][0]
        if pc['type']==1 and v0['numVerts']>0:
            mn=[1e30]*3; mx=[-1e30]*3
            for k in range(v0['numVerts']):
                p=struct.unpack_from('<3f',b,v0['dataOff']+k*v0['vertSize']+pc['offset'])
                mn=[min(a,c) for a,c in zip(mn,p)]; mx=[max(a,c) for a,c in zip(mx,p)]
            if all(abs(a-c)<1e-3 for a,c in zip(mn,m['bbox'][0])) and all(abs(a-c)<1e-3 for a,c in zip(mx,m['bbox'][1])): bboxok+=1
            else: st['bbox_mismatch']+=1
        nv=v0['numVerts']
        if not m['indices'] or max(m['indices'])<nv: idxok+=1
        if v0['numVerts']!=m['vbufs'][1]['numVerts'] and m['vbufs'][1]['numVerts']: st['vb_count_differs']+=1
        if m['vbufs'][1]['numVerts']==0: st['vb1_empty']+=1
    except Exception as e:
        st['fail']+=1; fails.append((n,repr(e)[:200]))
print('sample',len(sample),dict(st)); print('bboxok',bboxok,'idxok',idxok,'lt',lt)
print('versions',vers); print('mesh flags',flags.most_common(20)); print('index fmt',ifmt)
print('strides',sorted(strides.items()))
print('components (vb,slot,count,type):'); [print('   ',k,v) for k,v in sorted(comps.items())]
print('triset flags',tsflags.most_common(30)); print('alpha',alpha); print('uvgen',uvgen); print('tex slots',sorted(texslots.items()))
print('fails',fails[:15])
