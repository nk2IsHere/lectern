# Minimal PropertySet reader (S2 material internal resources). Values parsed for a small set of types; unknown types abort.
import sys, struct
sys.path.insert(0,'/private/tmp/claude-502/-Users-nk2-Desktop-mcsm/bc65cfaa-bea6-4d67-8469-aa97361ba80c/scratchpad/research-visual/scripts')
from hdr import crc64
from rd import R
def H(n): return crc64(n.lower())
def sphere(r):
    e=r.block(); v=(r.fs(3),r.f32()); r.endblock(e,'sphere'); return v
def bitset(r,n): 
    e=r.block(); v=[r.u32() for _ in range(n)]; r.endblock(e,'bitset'); return v
def dcarr(r,f):
    e=r.block(); n=r.cnt(); v=[f(r) for _ in range(n)]; r.endblock(e,'dcarray'); return v
def matparam(r): return dict(name=r.u64(),ptype=r.i32(),vtype=r.i32(),flags=r.u32(),scalarOff=r.i32(),preOff=r.i32(),nested=r.i32())
def mattex(r):
    d=dict(name=r.u64(),texName=r.u64(),texNameNoExt=r.u64(),ptype=r.i32())
    d['types']=bitset(r,1); d['firstParam']=r.u32(); d['paramCount']=r.u32(); d['texIndex']=r.i32(); d['nested']=r.i32(); return d
def mattrans(r): return dict(prefix=r.u64(),flags=r.u32(),o=[r.i32() for _ in range(5)])
def matpre(r): return dict(vtype=r.i32(),flags=r.u32(),preOff=r.i32(),scalarOff=r.i32())
def matstatic(r): return dict(name=r.u64(),nested=r.i32())
def matpass(r): return dict(passType=r.i32(),blend=r.i32(),crc=r.u64())
def binbuf(r):
    e=r.block(); n=r.u32(); d=r.bytes_(n); r.endblock(e,'binbuf'); return len(d)
def compiled(r):
    d={}
    d['params']=dcarr(r,matparam); d['textures']=dcarr(r,mattex); d['transforms']=dcarr(r,mattrans)
    d['nested']=dcarr(r,lambda r:(_ for _ in ()).throw(Exception('nested materials not handled')))
    d['preShaders']=dcarr(r,matpre); d['static']=dcarr(r,matstatic)
    d['texParams']=dcarr(r,lambda r:(_ for _ in ()).throw(Exception('texparams not handled')))
    d['passes']=dcarr(r,matpass)
    d['blendModes']=bitset(r,1); d['passesBits']=bitset(r,1); d['channels']=bitset(r,2); d['inputs']=bitset(r,2); d['optTypes']=bitset(r,1)
    d['preShaderBuf']=binbuf(r); d['flags']=r.u32(); d['scalarSize']=(r.u32(),r.u32(),r.u32())
    return d
def matdata(r):
    d=dict(materialName=r.u64(),runtimePropsName=r.u64(),legacyRenderTex=r.u64(),legacyBlend=r.u64())
    d['runtimeProps']=dcarr(r,lambda r:(r.u64(),r.u64()))
    d['flags']=r.u32(); d['version']=r.i32()
    # custom tail (TTL D3DMesh.h L167-200): u32 count, then per entry u32 index + T3MaterialCompiledData
    n=r.u32(); d['compiled']=[]
    for i in range(n):
        idx=r.u32(); d['compiled'].append((idx,compiled(r)))
    return d
VALUE={
 H('Symbol'):('Symbol',lambda r:r.u64()),
 H('Handle<T3Texture>'):('Handle<T3Texture>',lambda r:r.u64()),
 H('Handle<PropertySet>'):('Handle<PropertySet>',lambda r:r.u64()),
 H('float'):('float',lambda r:r.f32()),
 H('bool'):('bool',lambda r:r.bool_()),
 H('int'):('int',lambda r:r.i32()),
 H('Color'):('Color',lambda r:r.fs(4)),
 H('Vector2'):('Vector2',lambda r:r.fs(2)),
 H('Vector3'):('Vector3',lambda r:r.fs(3)),
 H('Vector4'):('Vector4',lambda r:r.fs(4)),
 H('T3MaterialData'):('T3MaterialData',matdata),
 H('T3MaterialEnlightenPrecomputeParams'):('T3MaterialEnlightenPrecomputeParams',lambda r:r.fs(2)),
 H('T3MaterialTransform2D'):('T3MaterialTransform2D',mattrans),
}
def propset(r):
    p=dict(version=r.i32(),flags=r.u32())
    e=r.block(); np_=r.u32(); p['parents']=[r.u64() for _ in range(np_)]
    if p['version']==1: raise Exception('propversion1')
    nt=r.u32(); p['props']=[]
    for i in range(nt):
        t=r.u64(); nv=r.u32()
        nm,f=VALUE.get(t,('#%016x'%t,None))
        if f is None: raise Exception('unknown prop type %016x'%t)
        for j in range(nv):
            k=r.u64(); v=f(r); p['props'].append((nm,k,v))
    if p['flags']&0x400: raise Exception('embedded')
    r.endblock(e,'propset')
    return p
