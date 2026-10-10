import sys, struct, json, collections
sys.path.insert(0, sys.argv[1])
from ttprobe import *
R=sys.argv[2]
for season, vdb, arcs in [('s1', R+'/data/versiondb/minecraft-story-mode-2015.vdb.json', ['MCSM_pc_Boot_anichore.ttarch2','MCSM_pc_Boot_txmesh.ttarch2','MCSM_pc_Menu_data.ttarch2']), ('s2', R+'/data/versiondb/minecraft-story-mode-season-2-2017.vdb.json', ['MC2_pc_Menu_data.ttarch2','MC2_pc_Boot_data.ttarch2'])]:
    v=json.load(open(vdb)); tab={crc64(k):(k,val) for k,val in v.items()}
    st=collections.Counter(); unknown=collections.Counter()
    for a in arcs:
        c, base, ents, ns = open_tta(f'/Users/nk2/Desktop/mcsm/{season}/Archives/{a}', KEYS[season])
        for e in ents:
            d=c.read(base+e['off'], min(e['size'], 20+12*300))
            if d[:4] not in (b'5VSM',b'6VSM'): continue
            nv=struct.unpack_from('<I',d,16)[0]
            for i in range(nv):
                t,ver=struct.unpack_from('<QI',d,20+12*i)
                if t in tab:
                    st['name+ver match' if tab[t][1]==ver else 'name match, ver differs']+=1
                else:
                    st['unknown hash']+=1; unknown[t]+=1
    print(season, dict(st), 'distinct unknown', len(unknown))
