import zlib, struct, itertools, sys, json
sys.path.insert(0,'/private/tmp/claude-502/-Users-nk2-Desktop-mcsm/bc65cfaa-bea6-4d67-8469-aa97361ba80c/scratchpad/research-visual/scripts')
from hdr import crc64
def vcrc(class_blocked, members):
    # members: list of (name, typename, blocked)
    c=zlib.crc32(struct.pack('<I',0xFFFFFFFF if class_blocked else 0),0)
    for n,t,b in members:
        c=zlib.crc32(n.encode(),c)
        c=zlib.crc32(struct.pack('<Q',crc64(t.lower())),c)
        c=zlib.crc32(bytes([1 if b else 0]),c)
    return c
def solve(target, members, tryblock=None):
    """members: list of (name,type). try all blocked combos for members whose type is in tryblock set (or all if None) up to 2^16"""
    n=len(members)
    idxs=[i for i,(nm,t) in enumerate(members) if tryblock is None or t in tryblock]
    sols=[]
    for cb in (False,True):
        for combo in itertools.product((False,True),repeat=len(idxs)):
            bl=[False]*n
            for i,v in zip(idxs,combo): bl[i]=v
            if vcrc(cb,[(m[0],m[1],bl[i]) for i,m in enumerate(members)])==target:
                sols.append((cb,bl))
    return sols
if __name__=='__main__':
    print(hex(vcrc(False,[('x','float',False),('y','float',False)])), hex(vcrc(True,[('x','float',False),('y','float',False)])))
