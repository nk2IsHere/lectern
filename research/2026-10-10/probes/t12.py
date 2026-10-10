import sys, json, struct, collections, os, time
sys.path.insert(0, sys.argv[1])
from ttprobe import *
for season, arcs in [('s1',['MCSM_pc_Menu_data.ttarch2','MCSM_pc_Boot_data.ttarch2','MCSM_pc_UI_txmesh.ttarch2']),('s2',['MC2_pc_Menu_data.ttarch2','MC2_pc_Boot_data.ttarch2','MC2_pc_UI_txmesh.ttarch2'])]:
    flags=collections.Counter(); mags=collections.Counter(); ex=[]
    for a in arcs:
        p=f'/Users/nk2/Desktop/mcsm/{season}/Archives/{a}'
        if not os.path.exists(p): print('missing',a); continue
        t=time.time()
        c, base, ents, ns = open_tta(p, KEYS[season])
        for e in ents:
            d=c.read(base+e['off'], min(20,e['size']))
            mags[d[:4]]+=1
            if d[:4] in (b'5VSM',b'6VSM') and len(d)>=20:
                dflt,dbg,asy,nv=struct.unpack_from('<IIII',d,4)
                f=tuple(bool(x&0x80000000) for x in (dflt,dbg,asy))
                flags[f]+=1
                if any(f) and len(ex)<4: ex.append((e['name'],hex(dflt),hex(dbg),hex(asy)))
        print(' ',a,os.path.getsize(p),'%.1fs'%(time.time()-t))
    print(season, dict(mags), 'compressed-section flags (default,debug,async):', dict(flags), ex)
