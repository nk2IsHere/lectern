import sys, json, itertools, zlib, struct
sys.path.insert(0,'/private/tmp/claude-502/-Users-nk2-Desktop-mcsm/bc65cfaa-bea6-4d67-8469-aa97361ba80c/scratchpad/research-visual/scripts')
from hdr import crc64
import vdb
INTR={'int32','uint32','float','bool','int','uint64','unsigned__int64','unsignedint','long','__int64','uint8','int8','short','ushort','unsignedshort','double','unsigned__int32','__int32','char'}
ALIASES={'int32':['int32','int','long','__int32'],'uint32':['uint32','unsignedint','unsigned__int32','unsignedlong'],'uint64':['uint64','unsigned__int64'],'int':['int','int32']}
def hashes(t):
    return [struct.pack('<Q',crc64(a.lower())) for a in ALIASES.get(t,[t])]
def solve(target, members):
    mem=[m for m in members if not (m.get('flags',0)&1)]
    var=[i for i,m in enumerate(mem) if m['type'] not in INTR]
    # alias choice per intrinsic: try per-member alias combos only for first alias set (assume consistent naming)
    for aliasidx in range(4):
        hs=[]
        ok=True
        for m in mem:
            h=hashes(m['type'])
            hs.append(h[min(aliasidx,len(h)-1)])
        for cb in (False,True):
            for combo in itertools.product((False,True),repeat=len(var)):
                bl=[False]*len(mem)
                for i,v in zip(var,combo): bl[i]=v
                c=zlib.crc32(struct.pack('<I',0xFFFFFFFF if cb else 0))
                for m,h,b in zip(mem,hs,bl):
                    c=zlib.crc32(m['name'].encode(),c); c=zlib.crc32(h,c); c=zlib.crc32(b'\x01' if b else b'\x00',c)
                if c==target: return cb,[(m['name'],m['type'],b) for m,b in zip(mem,bl)],aliasidx
    return None
if __name__=='__main__':
    d=json.load(open('/Volumes/external/mcsm-data/catalog/s2/summary.json'))['typeVersions']
    for t in sys.argv[1:]:
        for v in d.get(t,[]):
            e=vdb.idx.get(t,{}).get(int(v,16))
            if not e: print(t,v,'no vdb entry'); continue
            r=solve(int(v,16),e['members'])
            if not r: print(t,v,'NO SOLUTION'); continue
            cb,ms,ai=r
            print('%s %s classBlocked=%s alias=%d'%(t,v,cb,ai))
            for n,ty,b in ms: print('     %-36s %-44s %s'%(n,ty,'BLOCKED' if b else '-'))
