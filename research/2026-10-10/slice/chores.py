import sys, json, os, collections; sys.path.insert(0, sys.argv[1])
from crc import crc64
J='/Volumes/external/mcsm-data/converted/s1/json/chore'
types={crc64(t):t for t in ['Animation','Chore','LanguageRes','SoundEventData','PropertySet','D3DMesh','Skeleton','SoundData','Dlg','T3Texture','WalkBoxes','Scene','Rule','ActingPaletteClass']}
c=collections.Counter(); withfile=collections.Counter(); flags=collections.Counter(); emb=0
for f in sorted(os.listdir(J)):
    d=json.load(open(os.path.join(J,f)))
    for r in d['$extra']['resources']:
        h=r['mhObject']
        t=types.get(h.get('typeCrc'), h.get('typeCrc') or ('null' if h['$handle']=='0000000000000000' else '?'))
        key=(t, r['mbIsAgentResource'], r['mbEmbedded'])
        c[key]+=1
        if 'file' in h: withfile[t]+=1
        if r['mbIsAgentResource']: flags[r['mFlags']]+=1
print('resource kinds (type, isAgentRes, embedded):'); [print(' ',k,v) for k,v in c.most_common()]
print('handles with file names:', withfile)
print('agent-resource flags:', flags)
