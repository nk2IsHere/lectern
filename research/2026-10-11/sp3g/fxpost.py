"""Dump MCSM S1 shader-pack programs/shaders with every constant register named, including BufferPost
members (offsets from the exe's effect-parameter table, sp3e paramtable_all.txt).
Usage: fxpost.py --program N [N...] | --shader N [N...]
Pack json/stream: the sp3 look extraction on the data drive (game-derived, not in the repo)."""
import json, re, struct, sys
sys.path.insert(0, '/Users/nk2/Desktop/mcsm/research/2026-10-10/sp3/look')
from d3d9dis import disasm
FX = '/Volumes/external/mcsm-data/research/2026-10-10/sp3/look/fx/'
PT = '/Volumes/external/mcsm-data/research/2026-10-10/sp3e/paramtable_all.txt'
d = json.load(open(FX + 'MCSM_pc_Shaders_mem.json')); s = open(FX + 'main.stream', 'rb').read()
BASE = 0xe02f58
slots = {}
post = {}
for ln in open(PT):
    m = re.match(r'(0x[0-9a-f]+) (\S+)\s+type=(\S+) a=(\S+) b=(\S+) off=(\S+)', ln)
    if not m: continue
    addr, name = int(m.group(1), 16), m.group(2)
    idx = (addr - BASE) // 0x18
    if name.startswith(('Buffer', 'Sampler')):
        slots.setdefault(idx, name)
# sampler descriptors 56..63 (0xe03498..0xe03540) are registered at 0x66794d..0x667b1b as Sampler_sPostInput0..7
for k in range(8): slots[56 + k] = 'Sampler_sPostInput%d' % k
sys.path.insert(0, '/Users/nk2/Desktop/mcsm/research/2026-10-10/sp3e')
src = open('/Users/nk2/Desktop/mcsm/research/2026-10-10/sp3e/fxnamed.py').read()
MEMBERS = eval(src[src.index('MEMBERS = {') + 10: src.index('\n}\n', src.index('MEMBERS = {')) + 2])
MEMBERS['BufferPost'] = {0: 'sFxaaConsoleRcpFrameOpt', 4: 'sFxaaConsoleRcpFrameOpt2', 8: 'sFxaaConsole360RcpFrameOpt2',
  12: 'sFxaaConsole360ConstDir', 16: 'sTonemapParams', 20: 'sTonemapToeCoeff', 24: 'sTonemapShoulderCoeff',
  28: 'sTonemapFarToeCoeff', 32: 'sTonemapFarShoulderCoeff', 36: 'sTonemapCutoff', 37: 'sTonemapFarCutoff',
  38: 'sBloomThreshold', 39: 'sBloomIntensity', 40: 'sLevelScalar', 41: 'sLevelAdder', 42: 'sLevelIntensity',
  43: 'sScreenSpaceDepthOffset', 44: 'sDepthOfFieldNear', 45: 'sDepthOfFieldFar', 46: 'sDepthOfFieldNearRamp',
  47: 'sDepthOfFieldFarRamp', 48: 'sDepthOfFieldNearMax', 49: 'sDepthOfFieldFarMax', 50: 'sDepthOfFieldVignetteMax',
  51: 'sDofResolutionFraction', 52: 'sDofNearBlurRadiusPixels', 53: 'sDofInvNearBlurRadiusPixels', 54: 'sZRange',
  55: 'sDofMaxCocRadiusPixels', 56: 'sDofFarRadiusRescale', 57: 'sDofDebug', 58: 'sDofNearBlurryPlaneZ',
  59: 'sDofNearSharpPlaneZ', 60: 'sDofFarSharpPlaneZ', 61: 'sDofFarBlurryPlaneZ', 62: 'sDofNearScale', 63: 'sDofFarScale',
  64: 'sVignetteTint', 68: 'sRadialBlurTint', 72: 'sRadialBlurInRadius', 73: 'sRadialBlurInvDeltaRadius',
  74: 'sRadialBlurIntensity', 75: 'sRadialBlurScale', 76: 'sTonemapRGBToeCoeffs', 92: 'sTonemapRGBShoulderCoeffs',
  108: 'sTonemapRGBCutoffs', 112: 'sTonemapRGBFarCutoffs', 116: 'sTonemapRGBFarToeCoeffs', 132: 'sTonemapRGBFarShoulderCoeffs',
  148: 'sTonemapRGBWhitePoint', 151: 'sTonemapWhitePoint', 152: 'sTonemapRGBFarWhitePoint', 155: 'sTonemapFarWhitePoint',
  156: 'sVignetteStart', 157: 'sVignetteRange', 158: 'sVignetteFalloff', 159: 'sMotionBlurScale', 160: 'sMotionBlurIntensity',
  161: 'sScreenSpaceDepthScale', 162: 'sDofFarResolutionFraction', 163: 'sDofCoverageBoost', 164: 'sGaussianWeights',
  172: 'sDofFarGaussianWeights', 180: 'sDofFarBlurRadius', 181: 'sZNearClip', 182: 'sDofStrength'}
MEMBERS['BufferSimple'] = {0: 'sSimpleColor', 8: 'sTextSmoothness', 9: 'sMipLevel'}
def member(buf, foff):
    tab = MEMBERS.get(buf, {})
    best = max((o for o in tab if o <= foff), default=None)
    if best is None: return '?%d' % foff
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
        name = slots.get(slot, ('Sampler_slot%d' if slot >= 14 else 'slot%d') % slot)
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
        if ln.lstrip().startswith(('def ', 'dcl_texcoord', 'dcl_position')): out.append(ln); continue
        out.append(re.sub(r'\b([cs]\d+)(\.[xyzw]{1,4})?', sub, ln))
    hdr = '// params: ' + ', '.join('%s@%s%d+%d' % (slots.get(sl, sl), 's' if slots.get(sl, '').startswith('Sampler') else 'c', rg, ct) for sl, rg, ct in recs)
    return hdr + '\n' + '\n'.join(out)
def shader(j):
    sh = d['shaders'][j]
    return annotate(s[sh['offset']:sh['offset'] + sh['size']])
args = sys.argv[1:]
if args[0] == '--program':
    for i in map(int, args[1:]):
        p = d['programs'][i]
        print('# program', i, 'effect', p['effect'], 'quality', p['quality'], p['features'], 'samplers', p['samplers'])
        for k, ps in enumerate(p['passes']):
            print('# pass', k, 'rs', [hex(x) for x in ps['rs']], 'mask', [hex(x) for x in ps['rsMask']])
            for sl in ('vs', 'ps'):
                j = ps[sl]
                if j < 0: continue
                print('## %s shader %d' % (sl, j)); print(shader(j))
elif args[0] == '--shader':
    for j in map(int, args[1:]):
        print('## shader %d' % j); print(shader(j))
