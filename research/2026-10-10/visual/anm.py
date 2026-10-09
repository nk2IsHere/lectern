import sys, struct
sys.path.insert(0,'/private/tmp/claude-502/-Users-nk2-Desktop-mcsm/bc65cfaa-bea6-4d67-8469-aa97361ba80c/scratchpad/research-visual/scripts')
from rd import R
import hdr
from hdr import crc64
def blk(r,f,what=''):
    e=r.block(); v=f(r); r.endblock(e,what); return v
def transform(r): return blk(r,lambda r:(r.fs(4),r.fs(3)),'transform')
def string(r): return blk(r,lambda r:r.string(),'string')
def quat(r): return r.fs(4)
def locinfo(r):
    def f(r): return (string(r), r.u64(), transform(r))
    return blk(r,f,'locinfo')
VALS={'Transform':transform,'String':string,'Vector3':lambda r:r.fs(3),'Vector2':lambda r:r.fs(2),'Quaternion':quat,'float':lambda r:r.f32(),'bool':lambda r:r.bool_(),'int':lambda r:r.i32(),'LocationInfo':locinfo,'Symbol':lambda r:r.u64(),'Color':lambda r:r.fs(4)}
def avibase(r):
    # Baseclass_AnimatedValueInterface<T> (blocked) -> Baseclass_AnimationValueInterfaceBase (blocked) -> mName, mFlags
    def inner(r): return blk(r,lambda r:(r.u64(),r.u32()),'avibase')
    return blk(r,inner,'avi')
def keyframed(T, season):
    vf=VALS[T]
    def f(r):
        name,flags=avibase(r)
        mn=vf(r); mx=vf(r)
        def samples(r):
            n=r.cnt(); out=[]
            for i in range(n):
                t=r.f32(); interp=r.bool_(); tm=r.i32(); v=vf(r)
                out.append((t,interp,tm,v))
            return out
        s=blk(r,samples,'samples')
        return dict(kind='Keyframed<%s>'%T,name=name,flags=flags,min=mn,max=mx,samples=s)
    return f
def skelposevalue(r):
    def avb(r): return blk(r,lambda r:(r.u64(),r.u32()),'avibase')
    name,flags=avb(r)
    def bones(r):
        n=r.cnt(); return [(r.u64(),r.u32()) for _ in range(n)]
    b=blk(r,bones,'bones')
    def samples(r):
        n=r.cnt(); out=[]
        for i in range(n):
            t=r.f32(); rc=r.f32()
            vals=blk(r,lambda r:[(r.fs(4),r.fs(3)) for _ in range(r.cnt())],'vals')  # DCArray elements are not blocked
            tans=blk(r,lambda r:[r.i32() for _ in range(r.cnt())],'tans')
            out.append((t,rc,vals,tans))
        return out
    s=blk(r,samples,'samples')
    return dict(kind='SkeletonPoseValue',name=name,flags=flags,bones=b,samples=s)
def rawkeys(kind):
    def f(r):
        n=r.u32(); d=r.bytes_(n); return dict(kind=kind,size=n,data=d)
    return f
TYPES={}
for T in VALS: TYPES[crc64(('KeyframedValue<%s>'%T).lower())]=('KeyframedValue<%s>'%T,keyframed(T,'s1'))
TYPES[crc64('skeletonposevalue')]=('SkeletonPoseValue',skelposevalue)
for k in ['CompressedSkeletonPoseKeys','CompressedSkeletonPoseKeys2']:
    TYPES[crc64(k.lower())]=(k,rawkeys(k))
def parse_anm(path=None,data=None,season='s1'):
    h,b=hdr.parse(path) if data is None else hdr.parse_bytes(data)
    r=R(b,h['hdr'],h['hdr']+h['default'])
    a={}
    a['version']=r.i32(); a['flags']=r.u32(); a['name']=r.u64(); a['length']=r.f32(); a['additiveMask']=r.f32()
    a['toolProps']=r.bool_()
    e=r.block()
    nvals=r.u32(); a['nvals']=nvals
    if nvals==0:
        a['dataBufferSize']=r.u32(); nt=r.u32(); assert nt==0; a['namesFlag']=r.u16()
        r.endblock(e,'anm'); a['types']=[]; a['values']=[]; return a
    a['dataBufferSize']=r.u32(); ntypes=r.u32(); types=[]
    for i in range(ntypes):
        c=r.u64(); num=r.u16(); ver=r.u16(); types.append((c,num,ver))
    a['types']=[(TYPES.get(c,('#%016x'%c,None))[0],num,ver) for c,num,ver in types]
    vals=[]
    for c,num,ver in types:
        nm,f=TYPES.get(c,(None,None))
        if f is None: raise Exception('unknown anim value type %016x'%c)
        for j in range(num): vals.append(f(r))
    for v in vals: v['flags2']=r.u32()
    a['namesFlag']=r.u16()
    if a['namesFlag']==0:
        for v in vals: v['name2']=r.u64()
    r.endblock(e,'anm block')
    assert r.o==r.end, 'anm end %d != %d'%(r.o,r.end)
    a['values']=vals
    return a
