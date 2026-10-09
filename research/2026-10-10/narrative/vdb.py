import json,sys
G='/private/tmp/claude-502/-Users-nk2-Desktop-mcsm/bc65cfaa-bea6-4d67-8469-aa97361ba80c/scratchpad/repos/iMrShadow_TelltaleToolKit/data/versiondb/global.vdb.json'
g=json.load(open(G))
idx={}
for e in g: idx.setdefault(e['type'],{})[e['crc32']]=e['members']
cat={}
for s in ['s1','s2']:
    cat[s]=json.load(open(f'/Volumes/external/mcsm-data/catalog/{s}/summary.json'))['typeVersions']
def show(t):
    for s in ['s1','s2']:
        vs=cat[s].get(t)
        if not vs: print(f'  {s}: absent'); continue
        for v in vs:
            m=idx.get(t,{}).get(int(v,16))
            if m is None: print(f'  {s} {v}: NOT IN global.vdb (known crcs: {[hex(c) for c in idx.get(t,{})][:6]})'); continue
            print(f'  {s} {v}: '+', '.join(f"{x['name']}:{x['type']}{'' if x['flags']==0 else '/f'+hex(x['flags'])}" for x in m))
if __name__=='__main__':
    for t in sys.argv[1:]:
        print(t); show(t)
