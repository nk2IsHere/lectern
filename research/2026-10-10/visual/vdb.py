import json, sys
G='/private/tmp/claude-502/-Users-nk2-Desktop-mcsm/bc65cfaa-bea6-4d67-8469-aa97361ba80c/scratchpad/repos/iMrShadow_TelltaleToolKit/data/versiondb/global.vdb.json'
g=json.load(open(G))
idx={}
for e in g: idx.setdefault(e['type'],{})[e['crc32']]=e
def show(t,crc):
    e=idx.get(t,{}).get(crc)
    if not e:
        print('  %s %08x: NOT IN global.vdb (have: %s)'%(t,crc,[ '%08x'%c for c in idx.get(t,{})])); return
    print('  %s %08x:'%(t,crc))
    for m in e['members']: print('      %-40s %-50s flags=%s'%(m['name'],m['type'],m.get('flags')))
if __name__=='__main__':
    season=sys.argv[1]
    d=json.load(open('/Volumes/external/mcsm-data/catalog/%s/summary.json'%season))['typeVersions']
    for t in sys.argv[2:]:
        for v in d.get(t,[]): show(t,int(v,16))
