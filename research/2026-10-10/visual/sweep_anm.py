import sys, random, collections, struct
sys.path.insert(0,'/private/tmp/claude-502/-Users-nk2-Desktop-mcsm/bc65cfaa-bea6-4d67-8469-aa97361ba80c/scratchpad/research-visual/scripts')
import cli, anm
season=sys.argv[1]; N=int(sys.argv[2]); seed=int(sys.argv[3])
names=cli.names(season,'anm'); random.seed(seed); sample=random.sample(names,min(N,len(names)))
st=collections.Counter(); types=collections.Counter(); kinds=collections.Counter(); vers=collections.Counter(); fails=[]; ex={}
hdrs=[]; tangent=collections.Counter(); namesflag=collections.Counter(); unknown=collections.Counter()
for n in sample:
    try:
        d=cli.cat(season,n)
        a=anm.parse_anm(data=d,season=season)
        st['ok']+=1; vers[a['version']]+=1; namesflag[a.get('namesFlag')]+=1
        for t,num,ver in a['types']:
            types[(t,ver)]+=1
            ex.setdefault((t,ver),n)
        for v in a['values']:
            kinds[(v['kind'],(v['flags2']>>24)&0xff)]+=1
            if v['kind'].startswith('CompressedSkeletonPoseKeys') and len(hdrs)<30:
                hdrs.append((n,v['size'],v['data'][:128]))
            for s in v.get('samples',[]) or []:
                if len(s)==4 and isinstance(s[2],int): tangent[s[2]]+=1
    except Exception as e:
        msg=repr(e)
        if 'unknown anim value type' in msg: unknown[msg[-20:]]+=1; ex.setdefault(msg[-20:],n)
        st['fail']+=1; fails.append((n,msg[:160]))
print('sample',len(sample),dict(st)); print('versions',vers); print('namesFlag',namesflag)
print('types (name,ver):files'); [print('   ',k,v,ex[k]) for k,v in types.most_common()]
print('value kinds (kind,valueKindByte)'); [print('   ',k,v) for k,v in kinds.most_common()]
print('tangent modes',tangent)
print('unknown',[(k,v,ex[k]) for k,v in unknown.items()])
print('fails',fails[:12])
import pickle; pickle.dump(hdrs,open('/private/tmp/claude-502/-Users-nk2-Desktop-mcsm/bc65cfaa-bea6-4d67-8469-aa97361ba80c/scratchpad/research-visual/%s_cspk_hdrs.pkl'%season,'wb'))
