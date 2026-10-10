"""Dump an MCSM S1 effect program's VS/PS with every constant register named from the engine's
parameter tables (buffer slot -> name, member float offset -> name), recovered from GameApp.exe
(paramtable.py output). Telltale shader wrapper: u32 0x13375005, u32 nParams, u32 codeSize,
[VS only: u32 vertex-attribute mask], nParams x (u32 slot, u32 firstReg, u32 count), D3D9 bytecode.
Usage: fxnamed.py <pack.json> <pack.stream> <paramtable.txt> <effect> <quality> FEATURE ...  | --program N"""
import json, re, struct, sys
sys.path.insert(0, '/Users/nk2/Desktop/mcsm/research/2026-10-10/sp3/look')
from d3d9dis import disasm
d = json.load(open(sys.argv[1])); s = open(sys.argv[2], 'rb').read()
BASE = 0xe02f58
slots, members = {}, {}
for ln in open(sys.argv[3]):
    m = re.match(r'(0x[0-9a-f]+) (\S+)\s+type=(\S+) a=(\S+) b=(\S+) off=(\S+)', ln)
    if not m: continue
    addr, name = int(m.group(1), 16), m.group(2)
    idx = (addr - BASE) // 0x18
    if name.startswith(('Buffer', 'Sampler')): slots[idx] = name
    else: members[addr] = (name, m.group(3), m.group(6))
# member -> buffer assignment is not in the table; we list candidates by offset per buffer via a manual map
BUFS = {'BufferCamera': 0, 'BufferScene': 1, 'BufferObject': 2, 'BufferLights': 3, 'BufferTexture': 4, 'BufferMaterial': 5}
MEMBERS = {
 'BufferCamera': {0:'sViewProjectionMatrix',16:'sTransposeViewZ',20:'sCameraParams',24:'sCameraPosition',27:'sSharpDetailFilter',28:'sViewport',32:'sBackbufferParams',36:'sInvGameSize',38:'sCameraFilterSize',40:'sProjectionMatrix',56:'sViewMatrix',72:'sInvViewMatrix',88:'sPrevViewProjectionMatrix',104:'sUnprojectDepthParam',106:'sExposure',107:'sInvExposure'},
 'BufferScene': {0:'sColorPlaneColor',4:'sFogColor',8:'sShadowColor',11:'sBrushMipBias',12:'sFogParams',14:'sHDRRange'},
 'BufferObject': {0:'sWorldMatrix',12:'sPrevWorldMatrix',24:'sObjectBrushNearDetailBias',25:'sObjectBrushFarDetailBias',26:'sObjectBrushScale',27:'sObjectBrushScaleByVertex',28:'sRecieveShadowsDoublesided'},
 'BufferLights': {0:'sLightMinDistance',4:'sLightInvDeltaDistance',8:'sLightPositionX',12:'sLightPositionY',16:'sLightPositionZ',20:'sSHParam0',24:'sSHParam123',36:'sSHParam45678',56:'sSHMin',60:'sLightPrimaryShadowDirection',64:'sLightWrapAroundA',68:'sLightWrapAroundB',72:'sLightToonOpacity',76:'sLightAmbientOcclusion',80:'sLightColorCorrection',84:'sLight0Color',88:'sLight0SpecularColor',92:'sLightPrimaryRimDirection',95:'sLightPrimaryRimWrapAround',96:'sLightPrimaryRimColor',99:'sLightPrimaryRimOcclusion',100:'sLightColorR',104:'sLightColorG',108:'sLightColorB',112:'sLightSpecularColorR',116:'sLightSpecularColorG',120:'sLightSpecularColorB',124:'sLightRimColorR',128:'sLightRimColorG',132:'sLightRimColorB',136:'sLightRimWrapAround',140:'sLightRimOcclusion',144:'sLightReflectionSHParams',148:'sLightReflectionColor',151:'sLightReflectionMipCount',152:'sLightmapSpecularPosition',155:'sLightmapSpecularIntensity'},
 'BufferTexture': {0:'sTextureMatrix0',4:'sTextureMatrix1',8:'sTextureMatrix2',12:'sLightmapMatrix',16:'sShadowmapMatrix',20:'sScaledUVMatrix',22:'sTextureSize0'},
 'BufferMaterial': {0:'sVertexColorScale',1:'sVertexColorGamma',2:'sVertexAlpha',3:'sMaterialBumpDepth',4:'sMaterialDiffuseColor',8:'sMaterialAmbientColor',12:'sLightMapColor',15:'sLightMapGamma',16:'sMaterialSpecularColor',19:'sMaterialSpecularIntensity',20:'sMaterialSpecularFactorA',21:'sMaterialSpecularFactorB',22:'sMaterialSpecularToonThreshold',23:'sMaterialSpecularGloss',24:'sMaterialSpecularOnAlpha',25:'sMaterialGlossExponent',26:'sMaterialToonGradientCutoff',27:'sMaterialSoftDepthOpacity',28:'sGlowIntensity',29:'sMaterialRimBumpScale',30:'sMaterialEmissiveIntensity',31:'sAlphaRef',32:'sDetailAlpha',33:'sMaterialShadowIntensity',34:'sMaterialAOIntensity',35:'sMaterialAOFalloff'},
 'BufferOutline': {0:'sMaterialSilhouetteColor',4:'sMaterialSilhouetteInvertColor',8:'sMaterialSilhouetteParams'},
 'BufferShadow': {0:'sShadowDirection',3:'sShadowLightIntensity',4:'sShadowLightColor',8:'sShadowGutterColor',12:'sShadowMatrixRow0',16:'sShadowMatrixRow1',20:'sShadowMatrixRow2',24:'sShadowMatrixRow3',28:'sShadowPCFKernel',44:'sShadowTextureMatrix0',48:'sShadowTextureMatrix1',50:'sShadowMapOffset',52:'sShadowMapSize'},
}
def member(buf, foff):
    tab = MEMBERS.get(buf, {})
    best = max((o for o in tab if o <= foff), default=None)
    if best is None: return '?'
    return tab[best] + ('' if best == foff else '+%d' % (foff - best))
def records(code):
    magic, n, size = struct.unpack_from('<3I', code, 0)
    p = 12
    ver_at = code.find(b'\x00\x03\xfe\xff'); is_vs = ver_at == 12 + 4 + 12 * n
    if is_vs: p += 4
    return [struct.unpack_from('<3I', code, p + 12 * k) for k in range(n)]
def annotate(code):
    regs = {}
    recs = records(code)
    for slot, reg, cnt in recs:
        name = slots.get(slot, 'slot%d' % slot)
        if name.startswith('Sampler'): regs['s%d' % reg] = name; continue
        for r in range(cnt):
            regs['c%d' % (reg + r)] = (name, r * 4)
    txt = disasm(code)
    def sub(m):
        r, comp = m.group(1), m.group(2) or ''
        v = regs.get(r)
        if v is None: return m.group(0)
        if isinstance(v, str): return m.group(0) + '{' + v[8:] + '}'
        buf, base = v
        k = 'xyzw'.index(comp[1]) if comp and comp[1] in 'xyzw' else 0
        return m.group(0) + '{' + buf[6:] + '.' + member(buf, base + k) + '}'
    out = []
    for ln in txt.split('\n'):
        if ln.startswith('def '): out.append(ln); continue
        out.append(re.sub(r'\b([cs]\d+)(\.[xyzw]{1,4})?', sub, ln))
    hdr = '// params: ' + ', '.join('%s@%s%d+%d' % (slots.get(sl, sl), 's' if slots.get(sl, '').startswith('Sampler') else 'c', rg, ct) for sl, rg, ct in recs)
    return hdr + '\n' + '\n'.join(out)
args = sys.argv[4:]
if args[0] == '--program':
    sel = [int(args[1])]
else:
    eff, q = int(args[0]), int(args[1]); want = set(f for f in args[2:] if f != '-')
    sel = [i for i, p in enumerate(d['programs']) if p['effect'] == eff and p['quality'] == q and set(p['features']) == want][:1]
for i in sel:
    p = d['programs'][i]
    print('# program', i, 'effect', p['effect'], 'quality', p['quality'], p['features'])
    for k, ps in enumerate(p['passes']):
        print('# pass', k, 'rs', [hex(x) for x in ps['rs']], 'mask', [hex(x) for x in ps['rsMask']])
        for slot in ('vs', 'ps'):
            j = ps[slot]
            if j < 0: continue
            sh = d['shaders'][j]
            print('## %s shader %d' % (slot, j))
            print(annotate(s[sh['offset']:sh['offset'] + sh['size']]))
if not sel: print('no such program')
