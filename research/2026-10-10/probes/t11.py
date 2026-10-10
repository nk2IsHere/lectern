import sys, json, struct, collections, random
sys.path.insert(0, sys.argv[1])
from ttprobe import *
random.seed(1)
for season in ('s1','s2'):
    n=json.load(open(f'names_{season}.json'))
    wavs=[x for x in n if x[2].lower().endswith('.wav')]
    arch=collections.Counter(x[1] for x in wavs)
    samp=random.sample(wavs, 400)
    byarc=collections.defaultdict(list)
    for x in samp: byarc[x[0]].append(x)
    modes=collections.Counter(); magics=collections.Counter(); chans=collections.Counter(); freqs=collections.Counter()
    for a,items in byarc.items():
        c, base, ents, ns = open_tta(f'/Users/nk2/Desktop/mcsm/{season}/Archives/{a}', KEYS[season])
        idx={e['name']:e for e in ents}
        for x in items:
            e=idx[x[2]]; d=c.read(base+e['off'], 72)
            magics[d[:4]]+=1
            if d[:4]==b'FSB5':
                ver,nsam,shs,nts,ds,mode=struct.unpack_from('<IIIIII',d,4)
                modes[(ver,nsam,mode)]+=1
                hdrlen = 0x3c if ver==1 else 0x40
                bits=struct.unpack_from('<Q',d,hdrlen)[0]
                freqs[(bits>>1)&0xf]+=1; chans[((bits>>5)&1)+1]+=1
    print(season, 'wav archive types', dict(arch), 'magics', dict(magics), 'ver/samples/mode', dict(modes), 'freq nibble', dict(freqs), 'channels', dict(chans))
