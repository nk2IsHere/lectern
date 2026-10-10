import sys, struct, glob, os, collections, json
sys.path.insert(0, sys.argv[1])
from ttprobe import *
for season, arcs in [('s1',['MCSM_pc_Engine_Lua_data.ttarch2','MCSM_pc_PC_103_Boot_compressed.ttarch2','MCSM_pc_Menu_data.ttarch2']),('s2',['MC2_pc_Engine_Lua_data.ttarch2','MC2_pc_Menu_data.ttarch2'])]:
    stats=collections.Counter(); hdrs=collections.Counter()
    for a in arcs:
        p=f'/Users/nk2/Desktop/mcsm/{season}/Archives/{a}'
        if not os.path.exists(p): print('missing',p); continue
        c, base, ents, ns = open_tta(p, KEYS[season])
        for e in ents:
            if not e['name'].lower().endswith('.lua'): continue
            d=c.read(base+e['off'], e['size'])
            m=d[:4]
            if m==b'\x1bLEn': dec=b'\x1bLua'+BF(KEYS[season]).decrypt(d[4:])
            elif m==b'\x1bLEo': dec=BF(KEYS[season]).decrypt(d[4:])
            else: dec=d
            stats[(m, dec[:5])]+=1
            hdrs[dec[:18].hex()]+=1
    print(season, dict(stats)); print('  headers:', dict(hdrs))
