import sys
sys.path.insert(0,'/private/tmp/claude-502/-Users-nk2-Desktop-mcsm/bc65cfaa-bea6-4d67-8469-aa97361ba80c/scratchpad/research-visual/scripts')
from rd import R
import hdr
def transform(r):
    e=r.block(); q=r.fs(4); t=r.fs(3); r.endblock(e,'transform'); return (q,t)
def parse_skl(path=None,data=None):
    h,b=hdr.parse(path) if data is None else hdr.parse_bytes(data)
    r=R(b,h['hdr'],h['hdr']+h['default'])
    e=r.block(); n=r.cnt(); ents=[]
    for i in range(n):
        x={}
        x['joint']=r.u64(); x['parent']=r.u64(); x['parentIdx']=r.i32(); x['mirror']=r.u64(); x['mirrorIdx']=r.i32()
        x['localPos']=r.fs(3); x['localQuat']=r.fs(4)
        x['restXform']=transform(r)
        x['globalTransScale']=r.fs(3); x['localTransScale']=r.fs(3); x['animTransScale']=r.fs(3)
        e2=r.block(); k=r.cnt(); x['resGroups']={}
        for j in range(k):
            s=r.string(); x['resGroups'][s]=r.f32()
        r.endblock(e2,'resgroups')
        e2=r.block(); bt=r.i32(); ax=r.fs(3); e3=r.block(); rng=[r.fs(2) for _ in range(3)]; r.endblock(e3,'axisrange'); r.endblock(e2,'constraints')
        x['constraints']=(bt,ax,rng)
        x['flags']=r.u32()
        ents.append(x)
    r.endblock(e,'entries')
    assert r.o==r.end
    return ents
