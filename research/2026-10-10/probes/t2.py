import sys, struct, zlib, collections, time
sys.path.insert(0, sys.argv[1])
from ttprobe import *
paths = sys.argv[2:]
for path in paths:
    season = 's1' if '/s1/' in path else 's2'
    t=time.time()
    c, base, ents, names_size = open_tta(path, KEYS[season])
    crc_ok = sum(1 for e in ents if crc64(e['name'])==e['crc'])
    crc_ok_case = sum(1 for e in ents if crc64(e['name'],lower=False)==e['crc'])
    unk = collections.Counter(e['unk'] for e in ents)
    sorted_by_crc = all(ents[i]['crc']<=ents[i+1]['crc'] for i in range(len(ents)-1))
    offs = sorted(ents, key=lambda e:e['off'])
    contiguous = all(offs[i]['off']+offs[i]['size']==offs[i+1]['off'] for i in range(len(offs)-1))
    first_off = offs[0]['off'] if offs else None
    end = offs[-1]['off']+offs[-1]['size'] if offs else 0
    if c.magic in (b'ECTT',b'ZCTT'):
        total = c.chunk*c.n
        rem = collections.Counter((c.offs[i+1]-c.offs[i])%8 for i in range(c.n))
        rawchunks = sum(1 for i in range(c.n) if c.offs[i+1]-c.offs[i]==c.chunk)
        first = c.offs[0]; hdrlen = 12+8*(c.n+1)
    else:
        total = c.size; rem=None; rawchunks=None; first=None; hdrlen=None
    print(f"{path.split('/')[-1]}: {c.magic} files={len(ents)} names_size={names_size:#x} crc_lower_ok={crc_ok} crc_case_ok={crc_ok_case} unk={dict(unk)} sortedcrc={sorted_by_crc} contiguous={contiguous} first_off={first_off} base={base} base+end={base+end} streamsize={total} chunkrem={dict(rem) if rem else rem} rawchunks={rawchunks} off0={first} hdrlen={hdrlen} t={time.time()-t:.1f}s")
    exts = collections.Counter(e['name'].rsplit('.',1)[-1].lower() for e in ents)
    print('   exts:', dict(exts.most_common(25)))
