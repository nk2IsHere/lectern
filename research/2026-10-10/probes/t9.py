import sys, json, collections, struct
sys.path.insert(0, sys.argv[1])
from ttprobe import *
for season in ('s1','s2'):
    n=json.load(open(f'names_{season}.json'))
    by=collections.defaultdict(list)
    for a,m,name,size,unk in n:
        ext=name.rsplit('.',1)[-1].lower() if '.' in name else ''
        by[ext].append((size,a,name))
    picks=collections.defaultdict(list)
    for ext,l in by.items():
        l.sort()
        # smallest, median
        for x in {l[0], l[len(l)//2]}: picks[x[1]].append((ext,x[2],x[0]))
    res={}
    for a,items in picks.items():
        c, base, ents, ns = open_tta(f'/Users/nk2/Desktop/mcsm/{season}/Archives/{a}', KEYS[season])
        idx={e['name']:e for e in ents}
        for ext,name,size in items:
            e=idx[name]
            d=c.read(base+e['off'], min(48, e['size']))
            res.setdefault(ext,[]).append((name, size, d[:4], d[4:48].hex()))
    print('==',season)
    for ext in sorted(res):
        for name,size,mg,rest in res[ext]:
            print(f'  {ext:18s} {name[:45]:45s} {size:9d} {mg!r:22s} {rest[:72]}')
