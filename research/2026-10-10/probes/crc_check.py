# Throwaway probe: which CRC-64 variant produces TTA4 name hashes?
import sys, struct
def crc64_ecma(data, init=0, xorout=0):
    poly=0x42F0E1EBA9EA3693; crc=init
    for b in data:
        crc ^= b<<56
        for _ in range(8):
            crc = ((crc<<1)^poly)&0xFFFFFFFFFFFFFFFF if crc&(1<<63) else (crc<<1)&0xFFFFFFFFFFFFFFFF
    return crc^xorout
path=sys.argv[1]
with open(path,'rb') as f:
    f.read(12); assert f.read(4)==b'4ATT'
    nts,cnt=struct.unpack('<II',f.read(8))
    ents=[struct.unpack('<QQIIHH',f.read(28)) for _ in range(cnt)]
    names=f.read(nts)
ok={'raw':0,'lower':0,'lower_ff':0}; n=0
for crc,off,size,unk,blk,noff in ents[:500]:
    p=blk*0x10000+noff; nm=names[p:names.index(b'\0',p)]
    n+=1
    ok['raw']+= crc64_ecma(nm)==crc
    ok['lower']+= crc64_ecma(nm.lower())==crc
    ok['lower_ff']+= crc64_ecma(nm.lower(),2**64-1,2**64-1)==crc
print(n, ok); print('sample', ents[0][:4], names[ents[0][4]*0x10000+ents[0][5]:][:40])
# also check whether table is sorted by crc and offsets layout
crcs=[e[0] for e in ents]; print('sorted by crc:', crcs==sorted(crcs))
print('first offsets', [(e[1],e[2],e[3]) for e in ents[:4]])
