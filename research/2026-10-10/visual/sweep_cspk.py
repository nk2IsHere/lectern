import sys, random, collections, math, struct
sys.path.insert(0,'/private/tmp/claude-502/-Users-nk2-Desktop-mcsm/bc65cfaa-bea6-4d67-8469-aa97361ba80c/scratchpad/research-visual/scripts')
import cli, anm, cspk1, cspk2
season=sys.argv[1]; N=int(sys.argv[2]); seed=int(sys.argv[3])
names=cli.names(season,'anm'); random.seed(seed); sample=random.sample(names,N)
st=collections.Counter(); fails=[]; maxnormdev=0.0; trange=collections.Counter(); u4e=collections.Counter()
for n in sample:
    try:
        a=anm.parse_anm(data=cli.cat(season,n))
    except Exception as e:
        st['parsefail']+=1; continue
    for v in a['values']:
        if v['kind']=='CompressedSkeletonPoseKeys':
            st['v1']+=1
            try:
                d=v['data']; B,S,V,K=struct.unpack_from('<4i',d,96)
                end=0x80+8*B+B*V*16+B*(S-V)*8+4*S+4*K
                if end!=len(d): st['v1 size mismatch']+=1; fails.append((n,'size',end,len(d))); continue
                r=cspk1.decode(d)
                if sum(r['runs'])+V!=S: st['v1 runs mismatch']+=1
                if B%4: st['v1 B not mult of 4']+=1
                tm=r['times']
                if any(tm[i]>tm[i+1] for i in range(len(tm)-1)): st['v1 times not sorted']+=1
                if abs(tm[-1]-a['length'])>1e-3: st['v1 last time != length']+=1
                dev=max(abs(math.sqrt(sum(c*c for c in p[b][1]))-1) for p in r['poses'] for b in range(B))
                maxnormdev=max(maxnormdev,dev); st['v1 ok']+=1
            except Exception as e: st['v1 fail']+=1; fails.append((n,repr(e)[:120]))
        elif v['kind']=='CompressedSkeletonPoseKeys2':
            st['v2']+=1
            try:
                r=cspk2.decode(v['data'])
                if r['valueStreamEnd']!=r['valueStreamExpectedEnd']: st['v2 stream mismatch']+=1; fails.append((n,'stream',r['valueStreamEnd'],r['valueStreamExpectedEnd'])); continue
                if r['headerBytes']%4: st['v2 header bytes not mult 4']+=1
                firstabs=all(not keys[0][2] or keys[0][1]==((0.0,0.0,0.0,1.0) if ch=='R' else (0.0,0.0,0.0)) for (b,ch),keys in r['tracks'].items())
                st['v2 first key absolute (or identity delta)' if firstabs else 'v2 first key delta']+=1
                ts=[k[0] for keys in r['tracks'].values() for k in keys]
                if ts and max(ts)>a['length']+1e-3: st['v2 key time > length']+=1
                trange['len' if abs(r['timeRange']-a['length'])<1e-3 else '273.0625(=65535/240)' if abs(r['timeRange']-273.0625)<1e-3 else 'other']+=1
                u4e[r['u4e']]+=1
                dev=max([abs(math.sqrt(sum(c*c for c in k[1]))-1) for (b,ch),keys in r['tracks'].items() if ch=='R' for k in keys] or [0])
                maxnormdev=max(maxnormdev,dev); st['v2 ok']+=1
            except Exception as e: st['v2 fail']+=1; fails.append((n,repr(e)[:120]))
print(season,'files',len(sample),dict(st)); print(' max |quat norm-1|',maxnormdev); print(' v2 timeRange field:',trange,' u16@0x4e:',u4e); print(' fails',fails[:10])
