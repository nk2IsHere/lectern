import sys, struct, zlib
sys.path.insert(0, sys.argv[1])
from ttprobe import *
for season, path in [('s1','/Users/nk2/Desktop/mcsm/s1/Archives/MCSM_pc_DebugMenu_data.ttarch2'),('s2','/Users/nk2/Desktop/mcsm/s2/Archives/MC2_pc_Spanish202_compressed.ttarch2')]:
    f=open(path,'rb'); hdr=f.read(16); print(season, hdr[:4], struct.unpack('<II',hdr[4:12]))
    c=Container(path, KEYS[season])
    a,b=c.offs[0],c.offs[1]; c.f.seek(a); raw=c.f.read(b-a)
    for name,bf,endian in [('mod-LE',BF(KEYS[season],True),'<'),('std-LE',BF(KEYS[season],False),'<'),('std-BE',BF(KEYS[season],False),'>'),('mod-BE',BF(KEYS[season],True),'>')]:
        d=bf.decrypt(raw,endian)
        try:
            out=zlib.decompress(d,-15); print(' ',name,'inflate OK',len(out),out[:16])
        except Exception as e:
            print(' ',name,'fail',str(e)[:40])
    # also try inflate-then-decrypt order
    try:
        zlib.decompress(raw,-15); print('  raw inflates without decrypt!')
    except Exception as e: print('  raw (no decrypt) inflate fails:',str(e)[:40])
    # other key test
    other = 's2' if season=='s1' else 's1'
    try:
        zlib.decompress(BF(KEYS[other]).decrypt(raw),-15); print('  other key also works?!')
    except Exception as e: print('  other season key fails')
