import sys, struct
sys.path.insert(0,'/private/tmp/claude-502/-Users-nk2-Desktop-mcsm/bc65cfaa-bea6-4d67-8469-aa97361ba80c/scratchpad/research-visual/scripts')
from rd import R
import hdr, propset
from hdr import crc64
from propset import sphere, bitset, dcarr
def texidx(r):
    e=r.block(); out={}
    i=r.u32()
    while not (i & 0x80000000):
        x=r.u32(); out[i]=x; i=r.u32()
    r.endblock(e,'texidx'); return out
def batch(r):
    b=dict(bbox=r.bbox(), sphere=sphere(r), usage=r.u32(), minV=r.u32(), maxV=r.u32(), baseIndex=r.u32(), startIndex=r.u32(), nprim=r.u32(), nidx=r.u32())
    b['texIdx']=texidx(r); b['material']=r.i32(); b['adjStart']=r.u32()
    return b
def lod(r, ver):
    l={}
    l['batches0']=dcarr(r,batch); l['batches1']=dcarr(r,batch)
    l['vstreams']=bitset(r,1); l['bbox']=r.bbox(); l['sphere']=sphere(r)
    if ver=='c73ac2d7': l['flags']=r.u32()  # hypothesis for unknown LOD version
    l['vstateIdx']=r.u32(); l['nprim']=r.u32(); l['nbatches']=r.u32()
    if ver=='c73ac2d7': l['vstart']=r.u32(); l['vcount']=r.u32()  # hypothesis
    l['pixelSize']=r.f32()
    l['bones']=dcarr(r,lambda r:r.u64())
    return l
def boneentry(r): return dict(bone=r.u64(), bbox=r.bbox(), sphere=sphere(r), nverts=r.i32())
def material(r):
    e=r.block(); h=r.u64(); r.endblock(e,'handle')
    return dict(hMaterial=h, baseName=r.u64(), legacyRTP=r.u64(), bbox=r.bbox(), sphere=sphere(r), flags=r.u32())
def gfxbuf(r): return dict(resUsage=r.i32(), fmt=r.i32(), usage=r.u32(), count=r.u32(), stride=r.u32())
def parse_mesh(path=None,data=None):
    h,b=hdr.parse(path) if data is None else hdr.parse_bytes(data)
    vers=dict(h['classes'])
    r=R(b,h['hdr'],h['hdr']+h['default'])
    m={'classVersions':vers}
    e=r.block(); m['name']=r.string(); r.endblock(e,'name')
    m['version']=r.i32(); m['toolProps']=r.bool_()
    if vers['D3DMesh']=='45238eef':
        m['lmUVGenType']=r.i32(); m['lmTexelArea']=r.f32(); m['lmGlobalScale']=r.f32(); m['lmTexCoordVersion']=r.i32(); m['lmW']=r.u32(); m['lmH']=r.u32()
    else:
        m['lmGlobalScale']=r.f32(); m['lmTexCoordVersion']=r.i32(); m['lodParamCRC']=r.u64()
    n=r.u32(); m['internal']=[]
    for i in range(n):
        nm=r.u64(); t=r.u64(); e=r.block()
        if t==crc64('propertyset'):
            try: v=propset.propset(r)
            except Exception as ex: v='ERR '+repr(ex)[:80]; r.o=e
        else: v='type %016x'%t; r.o=e
        r.endblock(e,'internal'); m['internal'].append((nm,t,v))
    m['hasToolData']=r.u32(); assert m['hasToolData']==0
    if m['version']>=52: raise Exception('occlusion flag not handled (version %d)'%m['version'])
    e=r.block()
    lv=vers.get('T3MeshLOD')
    md={}
    md['lods']=dcarr(r,lambda r:lod(r,lv))
    md['textures']=dcarr(r,lambda r:(_ for _ in ()).throw(Exception('T3MeshTexture present')))
    md['materials']=dcarr(r,material)
    md['matOverrides']=dcarr(r,lambda r:(_ for _ in ()).throw(Exception('override present')))
    md['bones']=dcarr(r,boneentry)
    md['localTransforms']=dcarr(r,lambda r:(_ for _ in ()).throw(Exception('local transforms present')))
    e2=r.block(); md['matReq']=(bitset(r,1),bitset(r,2),bitset(r,2)); r.endblock(e2,'matreq')
    md['vstreams']=bitset(r,1); md['bbox']=r.bbox(); md['sphere']=sphere(r); md['endian']=r.i32()
    md['posScale']=r.fs(3); md['posWScale']=r.fs(3); md['posOffset']=r.fs(3); md['lmTexelArea']=r.f32(); md['propKeyBase']=r.u64(); md['vertexCount']=r.u32(); md['flags']=r.u32()
    nt=r.u32(); md['tcTransforms']={}
    for i in range(nt):
        idx=r.u32(); md['tcTransforms'][idx]=(r.fs(2),r.fs(2))  # top-level PerformMetaSerializeFull: no block
    if md['flags']&0x10: raise Exception('cpu skinning present')
    nvs=r.u32(); md['vstates']=[]
    for i in range(nvs):
        vs=dict(vcountPerInst=r.u32(), nIB=r.u32(), nVB=r.u32(), nAttr=r.u32())
        vs['attrs']=[]
        for j in range(vs['nAttr']):
            vs['attrs'].append(dict(attr=r.i32(),fmt=r.i32(),attrIndex=r.u32(),buf=r.u32(),off=r.u32()))  # top-level: no block
        vs['ib']=[]; vs['vb']=[]
        for j in range(vs['nIB']):
            vs['ib'].append(gfxbuf(r))
        for j in range(vs['nVB']):
            vs['vb'].append(gfxbuf(r))
        md['vstates'].append(vs)
    r.endblock(e,'meshdata')
    assert r.o==r.end, 'default end %d != %d'%(r.o,r.end)
    # async section: per vertex state: index buffers then vertex buffers, contiguous
    ao=h['hdr']+h['default']+h['debug']
    for vs in md['vstates']:
        for bb in vs['ib']+vs['vb']:
            bb['dataOff']=ao; ao+=bb['count']*bb['stride']
    md['_asyncEnd']=ao; md['_fileEnd']=len(b)
    m['meshData']=md
    return m,b
