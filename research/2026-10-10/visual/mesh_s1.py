import sys, struct
sys.path.insert(0,'/private/tmp/claude-502/-Users-nk2-Desktop-mcsm/bc65cfaa-bea6-4d67-8469-aa97361ba80c/scratchpad/research-visual/scripts')
from rd import R
from hdr import parse
VERBOSE=False
def log(*a):
    if VERBOSE: print(*a)
def sphere(r):
    e=r.block(); c=r.fs(3); rad=r.f32(); r.endblock(e,'sphere'); return (c,rad)
def color(r):
    return r.fs(4)
def triset(r):
    t={}
    t['flags']=r.u32()
    t['bonePal']=r.i32(); t['ltPal']=r.i32(); t['ltIdx']=r.i32()
    t['minV']=r.i32(); t['maxV']=r.i32(); t['start']=r.i32(); t['nprim']=r.i32()
    t['bbox']=r.bbox(); t['sphere']=sphere(r)
    e=r.block(); t['txIndex']=[r.i32() for _ in range(14)]; r.endblock(e,'txIndex')
    e=r.block(); n=r.cnt(); t['triStrips']=[r.u16() for _ in range(n)]; r.endblock(e,'tristrips')
    t['numTotalIdx']=r.i32()
    t['bump'],t['detailBump'],t['specPow']=r.fs(3)
    t['specColor']=color(r); t['ambColor']=color(r); t['toonOutline']=color(r); t['toonOutlineInv']=color(r)
    t['toonOutlineSize'],t['toonMaxZ'],t['toonMinZ'],t['glow'],t['recvShadow']=r.fs(5)
    t['alphaMode']=r.i32(); t['reflectivity']=r.f32(); t['toonShades']=r.i32(); t['uvGenMode']=r.i32()
    t['uvScreenSpaceScaling'],t['specOnAlpha'],t['sss']=r.fs(3)
    t['diffuseColor']=color(r)
    return t
def texture(r):
    t={}
    e=r.block(); t['name']=r.u64(); r.endblock(e,'handle')   # Handle<T3Texture> -> blocked u64 crc64 of file name
    t['flags']=r.u32()
    t['nameSymbol']=r.u64()
    t['bbox']=r.bbox(); t['sphere']=sphere(r)
    t['maxObjAreaPerUV'],t['avgObjAreaPerUV']=r.fs(2)
    return t
def palette_entry(r):
    return dict(bone=r.u64(), bbox=r.bbox(), sphere=sphere(r), nverts=r.i32())
def transform(r):
    e=r.block(); q=r.fs(4); t=r.fs(3); r.endblock(e,'transform'); return (q,t)
def vcomp(r):
    return dict(offset=r.u32(),count=r.u32(),type=r.i32())
def vbuf(r):
    v=dict(numVerts=r.i32(), vertSize=r.i32(), flags=r.u32(), usage=r.i32())
    e=r.block(); v['comps']=[vcomp(r) for _ in range(13)]; r.endblock(e,'vcomps')
    return v
def ibuf(r):
    return dict(format=r.i32(), numIdx=r.i32(), flags=r.u32(), usage=r.i32())
def parse_mesh(path=None, data=None):
    import hdr
    h,b=hdr.parse(path) if data is None else hdr.parse_bytes(data)
    r=R(b,h['hdr'],h['hdr']+h['default'])
    m={}
    e=r.block(); m['name']=r.string(); r.endblock(e,'name')
    m['version']=r.i32(); m['flags']=r.u32()
    m['bbox']=r.bbox(); m['sphere']=sphere(r)
    e=r.block(); n=r.cnt(); m['trisets']=[triset(r) for _ in range(n)]; r.endblock(e,'trisets')
    e=r.block(); n=r.cnt(); m['nVertexAnims']=n; assert n==0,'vertex anims %d'%n; r.endblock(e,'vanims')
    e=r.block(); n=r.cnt(); pals=[]
    for i in range(n):
        k=r.cnt(); pals.append([palette_entry(r) for _ in range(k)])
    m['bonePalettes']=pals; r.endblock(e,'bonepal')
    e=r.block(); n=r.cnt(); assert n==0,'skinning %d'%n; r.endblock(e,'skin')
    e=r.block(); n=r.cnt(); assert n==0,'bonedata %d'%n; r.endblock(e,'bonedata')
    e=r.block(); n=r.cnt(); lts=[]
    for i in range(n):
        k=r.cnt(); lts.append([(transform(r), r.i32()) for _ in range(k)])
    m['ltPalettes']=lts; r.endblock(e,'ltpal')
    m['triStripState']=r.i32(); m['animVertCount']=r.i32()
    e=r.block(); texs=[]
    for i in range(14):
        k=r.cnt(); texs.append([texture(r) for _ in range(k)])
    m['textures']=texs; r.endblock(e,'textures')
    m['diffuseScale']=r.fs(2); m['lightMapScale']=r.fs(2); m['shadowMapScale']=r.fs(2); m['detailScale']=r.fs(2); m['scaledUVScale']=r.fs(2)
    e=r.block(); n=r.cnt(); assert n==0; r.endblock(e,'toolanimverts')
    e=r.block(); n=r.cnt(); assert n==0; r.endblock(e,'toolanimgroups')
    m['toolProps']=r.bool_()  # ToolProps{bool mbHasProps}, NOT blocked
    m['_endOfMembers']=r.o
    # custom async part: index buffer, then 2 vertex buffers
    m['ibuf']=ibuf(r)
    m['ibufDataOff']=r.o
    nidx=m['ibuf']['numIdx']
    m['indices']=struct.unpack_from('<%dH'%nidx,b,r.o) if m['flags']&1 else (); 
    if m['flags']&1: r.o+=2*nidx
    m['vbufs']=[]
    for i in range(2):
        v=vbuf(r); v['dataOff']=r.o; r.o+=v['numVerts']*v['vertSize']; m['vbufs'].append(v)
    m['_end']=r.o; m['_sectionEnd']=r.end
    return m,b
