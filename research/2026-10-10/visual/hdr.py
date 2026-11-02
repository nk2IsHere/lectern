import sys, struct, json
import os
SUM=os.environ.get('MCSM_DATA', 'data') + '/catalog/%s/summary.json'
names={}
# build hash->name map using crc64 of lowercase name
POLY=0x42F0E1EBA9EA3693
T=[]
for i in range(256):
    c=i<<56
    for _ in range(8):
        c=((c<<1)^POLY)&0xFFFFFFFFFFFFFFFF if c&(1<<63) else (c<<1)&0xFFFFFFFFFFFFFFFF
    T.append(c)
def crc64(s):
    c=0
    for b in s.encode() if isinstance(s,str) else s:
        c=T[((c>>56)^b)&0xff]^((c<<8)&0xFFFFFFFFFFFFFFFF)
    return c
for s in ('s1','s2'):
    d=json.load(open(SUM%s))
    for k in d['typeVersions']:
        if not k.startswith('#'): names[crc64(k.lower())]=k
def parse(path):
    return parse_bytes(open(path,'rb').read())
def parse_bytes(b):
    magic,ds,dbg,asz,n=struct.unpack_from('<4sIIII',b,0)
    off=20; cls=[]
    for i in range(n):
        tc,vc=struct.unpack_from('<QI',b,off); off+=12
        cls.append((names.get(tc,'#%016x'%tc),'%08x'%vc))
    return dict(magic=magic,default=ds,debug=dbg,async_=asz,classes=cls,hdr=off,size=len(b)), b
if __name__=='__main__':
    for p in sys.argv[1:]:
        h,b=parse(p)
        print(p.split('/')[-1], h['magic'], 'def',h['default'],'dbg',h['debug'],'async',h['async_'],'hdr',h['hdr'],'size',h['size'], 'ok' if h['hdr']+h['default']+h['debug']+h['async_']==h['size'] else 'MISMATCH')
        for c in h['classes']: print('   ',c)
