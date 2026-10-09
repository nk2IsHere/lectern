import sys, random, collections
sys.path.insert(0,'/private/tmp/claude-502/-Users-nk2-Desktop-mcsm/bc65cfaa-bea6-4d67-8469-aa97361ba80c/scratchpad/research-visual/scripts')
import cli, skl_s1, tex_s1, tex_s2
season=sys.argv[1]; N=int(sys.argv[2]); seed=int(sys.argv[3])
BPP={0:32,10:32,64:4,65:8,66:8,67:4,68:8,0x11:8,0x10:8,0xe:8,0x22:64,0x25:128,0x24:64,0x23:32,0x21:32,0x20:16,9:16,2:16,3:16,4:16,1:64,8:64,0x13:16}
BC={64,65,66,67,68,0x46,0x47}
def mipsize(fmt,w,h):
    if fmt in BC: return max(1,(w+3)//4)*max(1,(h+3)//4)*(8 if fmt in (64,67) else 16)
    return w*h*BPP[fmt]//8
names=cli.names(season,'d3dtx'); random.seed(seed); sample=random.sample(names,min(N,len(names)))
st=collections.Counter(); fmts=collections.Counter(); types=collections.Counter(); layouts=collections.Counter(); order=collections.Counter(); fails=[]; mips=collections.Counter(); gam=collections.Counter(); vers=collections.Counter(); sizeok=collections.Counter(); pitchok=collections.Counter(); ex={}
for n in sample:
    try:
        d=cli.cat(season,n)
        t,b=(tex_s1 if season=='s1' else tex_s2).parse_tex(data=d)
        assert t['_end']==t['_sectionEnd']
        assert sum(x['dataSize'] for x in t['regions'])==t['totalDataSize']==t['_async'], 'sizes'
        st['ok']+=1; vers[t['version']]+=1
        fmts[t['format']]+=1; types[t['type']]+=1; layouts[(t['layout'],t.get('arraySize',1))]+=1; mips[t['mips']>1]+=1; gam[t['gamma']]+=1
        ex.setdefault(('fmt',t['format']),n); ex.setdefault(('type',t['type']),n)
        mipseq=[x['mip'] for x in t['regions']]
        order['descending(smallest first)' if mipseq==sorted(mipseq,reverse=True) else 'ascending' if mipseq==sorted(mipseq) else 'other']+=1
        for x in t['regions']:
            w=max(1,t['width']>>x['mip']); h=max(1,t['height']>>x['mip'])
            if t['format'] in BPP or t['format'] in BC:
                sizeok[mipsize(t['format'],w,h)==x['dataSize']]+=1
    except Exception as e:
        st['fail']+=1; fails.append((n,repr(e)[:150]))
print('TEX',season,len(sample),dict(st),'versions',vers)
print(' formats',fmts.most_common(),[(k,ex[('fmt',k)]) for k in fmts]); print(' types',types.most_common()); print(' layout(layout,arraySize)',layouts); print(' has mips',mips,'region order',order,'gamma',gam)
print(' region size == computed:',sizeok)
print(' fails',fails[:10])
# skeletons: all
sk=cli.names(season,'skl'); st=collections.Counter(); fails=[]; nb=collections.Counter(); bt=collections.Counter(); fl=collections.Counter(); parentok=0
for n in sk:
    try:
        e=skl_s1.parse_skl(data=cli.cat(season,n)); st['ok']+=1; nb[len(e)//10*10]+=1
        ok=True
        for i,x in enumerate(e):
            bt[x['constraints'][0]]+=1; fl[x['flags']]+=1
            if x['parentIdx']>=i: ok=False
            if x['parentIdx']>=0 and e[x['parentIdx']]['joint']!=x['parent']: ok=False
        parentok+=ok
    except Exception as ex_:
        st['fail']+=1; fails.append((n,repr(ex_)[:150]))
print('SKL',season,len(sk),dict(st),'parentIdx<i and parentName matches parent joint in',parentok,'files'); print(' bone counts (bucketed)',sorted(nb.items())); print(' boneType',bt,' flags',fl); print(' fails',fails[:10])
