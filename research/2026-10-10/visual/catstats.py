import json, sys, collections
season=sys.argv[1]
exts={'anm','d3dmesh','d3dtx','skl'}
typecount=collections.defaultdict(collections.Counter)
nfiles=collections.Counter()
unres=collections.defaultdict(collections.Counter)
unres_ex=collections.defaultdict(list)
for line in open('/Volumes/external/mcsm-data/catalog/%s/files.jsonl'%season):
    r=json.loads(line)
    if not r.get('winner'): continue
    cl=r.get('classes')
    if not cl: continue
    for c in cl:
        t=c['type']
        if t is None or t.startswith('#') or c.get('type') is None:
            pass
    for c in cl:
        t=c.get('type') or '#'+c['typeCrc']
        if t.startswith('#'):
            unres[t][r['ext']]+=1
            if len(unres_ex[t])<4: unres_ex[t].append(r['name'])
    if r['ext'] in exts:
        nfiles[r['ext']]+=1
        for c in cl:
            t=c.get('type') or '#'+c['typeCrc']
            typecount[r['ext']][t]+=1
for e in sorted(exts):
    print('==',e,nfiles[e])
    for t,n in typecount[e].most_common(): print('   %6d %s'%(n,t))
print('== unresolved')
for t,c in unres.items(): print(t,dict(c),unres_ex[t])
