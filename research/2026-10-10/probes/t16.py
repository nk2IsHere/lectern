import sys, glob
sys.path.insert(0, sys.argv[1])
from ttprobe import *
for path in sorted(glob.glob('/Users/nk2/Desktop/mcsm/s2/Archives/*.ttarch2')):
    c, base, ents, ns = open_tta(path, KEYS['s2'])
    offs=sorted(ents,key=lambda e:(e['off'],e['size']))
    bad=[(offs[i]['name'],offs[i]['off'],offs[i]['size'],offs[i+1]['name'],offs[i+1]['off']) for i in range(len(offs)-1) if offs[i]['off']+offs[i]['size']!=offs[i+1]['off']]
    if bad or (offs and offs[0]['off']!=0):
        print(path.split('/')[-1], c.magic, len(ents), 'first', offs[0]['off'] if offs else None, bad[:3])
