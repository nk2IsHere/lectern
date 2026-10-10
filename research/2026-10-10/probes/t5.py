import sys, struct, json, collections
sys.path.insert(0, sys.argv[1])
from ttprobe import *
def check(path, filt, limit=12):
    season = 's1' if '/s1/' in path else 's2'
    c, base, ents, ns = open_tta(path, KEYS[season])
    res=collections.Counter(); shown=0
    for e in ents:
        if not filt(e): continue
        d = c.read(base+e['off'], 20)
        if d[:4] not in (b'5VSM', b'6VSM'):
            res['notmsv']+=1; continue
        dflt, dbg, asy, nv = struct.unpack_from('<IIII', d, 4)
        hdr = 20 + 12*nv
        sync = hdr + (dflt&0x7fffffff) + (dbg&0x7fffffff)
        total = sync + (asy&0x7fffffff)
        k = ('unk==hdr+default+debug' if e['unk']==sync else 'unk==size' if e['unk']==e['size'] else 'unk==0' if e['unk']==0 else 'other')
        res[(k, 'sizes_sum_ok' if total==e['size'] else 'sizes_sum_BAD', 'compressedflag' if (dflt|dbg|asy)&0x80000000 else '')]+=1
        if shown<3 and e['unk'] not in (0,e['size']):
            print('   ', e['name'], e['size'], e['unk'], hex(dflt), hex(dbg), hex(asy), nv); shown+=1
    print(path.split('/')[-1], dict(res))
check('/Users/nk2/Desktop/mcsm/s1/Archives/MCSM_pc_Boot_txmesh.ttarch2', lambda e: True)
check('/Users/nk2/Desktop/mcsm/s1/Archives/MCSM_pc_Boot_anichore.ttarch2', lambda e: True)
check('/Users/nk2/Desktop/mcsm/s1/Archives/MCSM_pc_Menu_data.ttarch2', lambda e: True)
