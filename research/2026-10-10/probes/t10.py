import sys, json, struct
sys.path.insert(0, sys.argv[1])
from ttprobe import *
for season in ('s1','s2'):
    n=json.load(open(f'names_{season}.json'))
    banks=[x for x in n if x[2].endswith('.bank')]
    banks.sort(key=lambda x:x[3])
    for a,m,name,size,unk in [banks[0], banks[len(banks)//2], banks[-1]]:
        c, base, ents, ns = open_tta(f'/Users/nk2/Desktop/mcsm/{season}/Archives/{a}', KEYS[season])
        e=[e for e in ents if e['name']==name][0]
        d=c.read(base+e['off'], min(e['size'], 4*1024*1024))
        # walk top-level RIFF chunks within LIST? just search
        i=d.find(b'SND '); j=d.find(b'FSB5')
        info=''
        if j>=0:
            ver,ns_,shs,nts,ds,mode=struct.unpack_from('<IIIIII',d,j+4); info=f'FSB5 v{ver} samples={ns_} mode={mode}'
        print(season, m, name, size, d[:4], d[8:16], 'fmtver', struct.unpack_from('<II', d, 20), 'SND at', i, 'FSB5 at', j, info)
