import sys, glob, collections, os
sys.path.insert(0, sys.argv[1])
from ttprobe import *
for season in ('s1','s2'):
    st=collections.Counter()
    for path in sorted(glob.glob(f'/Users/nk2/Desktop/mcsm/{season}/Archives/*.ttarch2')):
        c, base, ents, ns = open_tta(path, KEYS[season])
        st['sorted' if all(ents[i]['crc']<ents[i+1]['crc'] for i in range(len(ents)-1)) else 'unsorted']+=1
        offs=sorted(ents,key=lambda e:e['off'])
        st['contig' if all(offs[i]['off']+offs[i]['size']==offs[i+1]['off'] for i in range(len(offs)-1)) and (not offs or offs[0]['off']==0) else 'gaps']+=1
        st['offsets in table order' if [e['off'] for e in ents]==[e['off'] for e in offs] else 'offsets not in table order']+=1
        if c.magic==b'NCTT':
            st['nctt size==stream' if c.size==base+(offs[-1]['off']+offs[-1]['size'] if offs else 0) else 'nctt size mismatch']+=1
            st['nctt filesize==12+size' if os.path.getsize(path)==12+c.size else 'nctt filesize mismatch']+=1
        else:
            end=base+(offs[-1]['off']+offs[-1]['size'] if offs else 0)
            st['chunked: n == ceil(stream/64K)' if c.n==-(-end//c.chunk) else 'chunked: extra chunks']+=1
            st['chunked: last off==filesize' if c.offs[-1]==os.path.getsize(path) else 'chunked: last off!=filesize']+=1
            st['chunked: off0==hdrlen' if c.offs[0]==12+8*(c.n+1) else 'chunked: off0!=hdr']+=1
    print(season, dict(st))
