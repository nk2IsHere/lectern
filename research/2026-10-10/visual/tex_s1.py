import sys, struct
sys.path.insert(0,'/private/tmp/claude-502/-Users-nk2-Desktop-mcsm/bc65cfaa-bea6-4d67-8469-aa97361ba80c/scratchpad/research-visual/scripts')
from rd import R
from hdr import parse
def parse_tex(path=None, data=None, season='s1'):
    if data is None: data=open(path,'rb').read()
    import hdr
    h,b=hdr.parse_bytes(data)
    r=R(b,h['hdr'],h['hdr']+h['default'])
    t={}
    t['version']=r.i32()
    e=r.block(); t['sampler']=r.u32(); r.endblock(e,'sampler')
    e=r.block(); t['platform']=r.i32(); r.endblock(e,'platform')
    e=r.block(); t['name']=r.string(); r.endblock(e,'name')
    e=r.block(); t['importName']=r.string(); r.endblock(e,'importName')
    t['importScale']=r.f32(); t['importSpecPow']=r.f32()
    t['toolProps']=r.bool_()
    t['mips']=r.u32(); t['width']=r.u32(); t['height']=r.u32()
    t['format']=r.i32(); t['layout']=r.i32(); t['gamma']=r.i32(); t['usage']=r.i32(); t['type']=r.i32()
    t['normalMapFormat']=r.i32()
    t['specGlossExp'],t['hdrLightmapScale'],t['toonGradientCutoff']=r.fs(3)
    t['alphaMode']=r.i32(); t['colorMode']=r.i32()
    t['uvOffset']=r.fs(2); t['uvScale']=r.fs(2)
    e=r.block(); n=r.cnt(); t['toonRegions']=n; assert n==0; r.endblock(e,'toon')
    t['_membersEnd']=r.o
    t['regionCount']=r.i32(); t['auxCount']=r.i32(); t['totalDataSize']=r.i32()
    t['regions']=[]
    for i in range(t['regionCount']):
        t['regions'].append(dict(face=r.i32(),mip=r.i32(),mipCount=r.i32(),dataSize=r.i32(),pitch=r.i32()))
    assert t['auxCount']==0
    t['_end']=r.o; t['_sectionEnd']=r.end; t['_async']=h['async_']; t['_asyncOff']=h['hdr']+h['default']+h['debug']
    return t,b
