"""Independent numpy-free reference of S1's scene post colour (FX_PostColor, effect 22) and FX Color
(VAR_COLOR_CORRECTION), written from the disassembly only (float32 rounding emulated with struct where it
matters little; values are compared at 1e-5 in the Dart tests).

CPU side (GameApp.exe):
  0x659390  builds the post-param struct P from the scene agent (+0x1b0.. keys)
  0x97dac0  fills BufferPost (sTonemapParams, RGB toe/shoulder/cutoff, white, vignette, levels)
  0x9f2880  one filmic curve (toe/shoulder rational segments) from (black, white, pivot, shoulder, toe, sign)
  0x66e040  feature selection (POST_TONEMAP 31, _INTENSITY 32, _FILMIC 33, _RGB 34, VIGNETTE 36, LEVELS 29)
GPU side: ps 4073 / 4076 / 4080 / 4084 / 4088 / 4124 / 4149 (MCSM_pc_Shaders_mem.t3fxpack).
"""
import json, math, struct, sys

def f32(x):
    return struct.unpack('<f', struct.pack('<f', x))[0]

# ---------------------------------------------------------------- 0x9f2880
def filmic(black, white, pivot, shoulder, toe, negative):
    b = max(black, 0.0)
    p = pivot if pivot - (b + 0.001) >= 0 else b + 0.001
    w = white if white - (p + 0.001) >= 0 else p + 0.001
    t1 = max(1.0 - toe, 0.0)
    tt = 0.99 if t1 - 0.99 >= 0 else t1
    s0 = max(shoulder, 0.0)
    ss = 0.99 if s0 - 0.99 >= 0 else s0
    if not negative:
        k = (p - b) * (1 - tt) / ((w - p) * (1 - ss) + (p - b) * (1 - tt))
        toe_c = [(1 - tt) * k, -k * b * (1 - tt), -tt, p - (1 - tt) * b]
        sh_c = [k * ss + (1 - k), k * w * (1 - ss) - (1 - k) * p - k * p, ss, (1 - ss) * w - p]
    else:
        k = (p - b) * (1 - ss) / ((w - p) * (1 - tt) + (p - b) * (1 - ss))
        toe_c = [k, -k * b, tt, (1 - tt) * p - b]
        sh_c = [(1 - k) * (1 - ss) - k * ss, k * w - p * (1 - ss), -ss, w - (1 - ss) * p]
    return {'toe': toe_c, 'shoulder': sh_c, 'cutoff': p}

def curve_eval(c, x, white_clamp):
    x = min(white_clamp, x)
    s = 1.0 if x - c['cutoff'] >= 0 else 0.0
    t, h = c['toe'], c['shoulder']
    co = [t[i] + s * (h[i] - t[i]) for i in range(4)]
    num = x * co[0] + co[1]
    den = x * co[2] + co[3]
    return num / max(den, 1e-4)

LUM = (0.3, 0.59, 0.11)
def lum(c):
    return sum(a * b for a, b in zip(c, LUM))

# ---------------------------------------------------------------- 0x97dac0 + 0x66e040
def post_params(k):
    """k: scene keys after their setters (dict of python values)."""
    I = max(k['tonemapIntensity'], 0.0)                         # setter 0x493c70
    W = k['tonemapWhite'] if k['tonemapWhite'] - 1e-6 >= 0 else 1e-6  # 0x493ca0
    B = max(k['tonemapBlack'], 0.0)                             # 0x493ce0
    if I > 0.01:
        i = max(I, 0.01)
        px = (1 / i + W) / (W - B)
        tp = [px, (1 / i + W) - px * W, 0.0, 1 / i]
    else:
        d = 1 / (W - B)
        tp = [-B * d, -B * d, -B * d, d]
    feats = set()
    if k['tonemapEnabled']:
        feats.add('POST_TONEMAP')
        if k['tonemapType'] == 2:
            feats.add('POST_TONEMAP_FILMIC')
        elif I > 0.01:
            feats.add('POST_TONEMAP_INTENSITY')
    if k['rgbEnabled']:
        feats.add('POST_TONEMAP_RGB')
    lw, lb, li = k['levelsWhite'], k['levelsBlack'], k['levelsIntensity']
    if k['levelsEnabled'] and (lw != 1 or lb != 0 or li != 1):
        feats.add('POST_LEVELS')
    if k['vignetteEnabled']:
        feats.add('POST_VIGNETTE_TINT')
    rgb = [filmic(max(k['rgbBlack'][c], 0.0), max(k['rgbWhite'][c], 0.0), k['rgbPivot'][c],
                  k['rgbShoulder'][c], k['rgbToe'][c], k['rgbSign'][c] < 0) for c in range(3)]
    return {
        'features': sorted(feats), 'tonemap': tp, 'rgb': rgb, 'rgbWhite': W,
        'levelScalar': 1 / (lw - lb), 'levelAdder': -(1 / (lw - lb)) * lb,
        'levelIntensity': 1 / (li if li - 0.01 >= 0 else 0.01),
        'vigStart': k['vignetteCenter'], 'vigRange': max(k['vignetteCorners'] - k['vignetteCenter'], 0.0),
        'vigFalloff': k['vignetteFalloff'], 'vigTint': k['vignetteTint'],
    }

def post_apply(P, c, uv):
    f = P['features']
    c = list(c)
    if 'POST_TONEMAP_RGB' in f:
        c = [curve_eval(P['rgb'][i], c[i], P['rgbWhite']) for i in range(3)]
    l = lum(c)
    if 'POST_TONEMAP' in f:
        tp = P['tonemap']
        if 'POST_TONEMAP_INTENSITY' in f:
            c = [(x * tp[0] + tp[1]) / (l + tp[3]) for x in c]
        elif 'POST_TONEMAP_FILMIC' in f:
            raise NotImplementedError('filmic luminance curve: no Ep101 scene uses it')
        else:
            c = [x * tp[3] + tp[i] for i, x in enumerate(c)]
    if 'POST_VIGNETTE_TINT' in f:
        qx, qy = uv[0] * 2 - 1, uv[1] * 2 - 1
        r = 0.5 * (qx * qx + qy * qy)
        pw = min(max(r ** P['vigFalloff'] if r > 0 else 0.0, 0.0), 1.0)
        v = (P['vigStart'] + P['vigRange'] * pw) * P['vigTint'][3]
        c = [x + v * (P['vigTint'][i] * l - x) for i, x in enumerate(c)]
    if 'POST_LEVELS' in f:
        c = [min(max(x * P['levelScalar'] + P['levelAdder'], 0.0), 1.0) ** P['levelIntensity'] for x in c]
    return [min(max(x, 0.0), 1.0) for x in c]  # RT0 is RGBA8: the write saturates

# ---------------------------------------------------------------- FX Color (ps 22, 30, 918, 4007)
def color_correct(c, w, plane):
    k = (1 - w) * plane[3]
    l = lum(c)
    return [x + k * (l * plane[i] - x) for i, x in enumerate(c)]

def outline_correct(c, plane):
    l = lum(c)
    return [x + plane[3] * (l * plane[i] - x) for i, x in enumerate(c)]

# ---------------------------------------------------------------- Ep101 scenes (census values)
DEF = dict(tonemapEnabled=False, tonemapType=1, tonemapIntensity=0.0, tonemapBlack=0.0, tonemapWhite=1.0,
           rgbEnabled=False, rgbBlack=[0, 0, 0], rgbWhite=[1, 1, 1], rgbPivot=[0.1] * 3, rgbShoulder=[0] * 3,
           rgbToe=[1] * 3, rgbSign=[1, -1, 1], levelsEnabled=True, levelsBlack=0.0, levelsWhite=1.0,
           levelsIntensity=1.0, vignetteEnabled=False, vignetteTint=[0, 0, 0, 1], vignetteFalloff=1.0,
           vignetteCenter=0.0, vignetteCorners=1.0)
SCENES = {
    'wilderness': dict(DEF, tonemapEnabled=True, tonemapIntensity=1.0, tonemapBlack=0.02, tonemapWhite=0.806,
                       rgbEnabled=True, rgbPivot=[0.5] * 3, rgbShoulder=[0.3] * 3, rgbToe=[0.7] * 3,
                       rgbSign=[1, 1, -1], vignetteEnabled=True, vignetteFalloff=2.0, vignetteCorners=0.75),
    'forestStage': dict(DEF, tonemapEnabled=True, tonemapIntensity=0.4, rgbEnabled=True, rgbPivot=[0.5] * 3,
                        rgbShoulder=[0.3] * 3, rgbToe=[0.7] * 3, rgbSign=[1, 1, -1], vignetteEnabled=True,
                        vignetteFalloff=2.0, vignetteCorners=0.75),
    'theNetherArrival': dict(DEF, tonemapEnabled=True, tonemapIntensity=2.0, tonemapBlack=0.02, rgbEnabled=True,
                             rgbPivot=[0.5] * 3, rgbShoulder=[0.4] * 3, rgbToe=[0.6] * 3, rgbSign=[1, 1, -1],
                             vignetteEnabled=True, vignetteFalloff=0.65, vignetteCenter=-0.3, vignetteCorners=1.0),
    'townFairHall': dict(DEF, tonemapEnabled=True, tonemapIntensity=0.0, rgbEnabled=True, rgbPivot=[0.5] * 3,
                         rgbShoulder=[0.3] * 3, rgbToe=[0.7] * 3, rgbSign=[1, 1, -1], vignetteEnabled=True,
                         vignetteFalloff=2.0, vignetteCenter=-0.1, vignetteCorners=0.75),
    'theEndLevels': dict(DEF, levelsBlack=-5.0),
    'treehouse': dict(DEF),
}
SAMPLES = [((0.5, 0.5), (0.2, 0.4, 0.6)), ((0.0, 0.0), (0.9, 0.8, 0.1)), ((0.25, 0.8), (0.05, 0.02, 0.3)),
           ((1.0, 0.5), (1.0, 1.0, 1.0)), ((0.6, 0.1), (0.7, 0.35, 0.5))]

if __name__ == '__main__':
    out = {}
    for name, k in SCENES.items():
        P = post_params(k)
        out[name] = {'features': P['features'], 'tonemap': P['tonemap'],
                     'rgb': [{'toe': c['toe'], 'shoulder': c['shoulder'], 'cutoff': c['cutoff']} for c in P['rgb']],
                     'levels': [P['levelScalar'], P['levelAdder'], P['levelIntensity']],
                     'vignette': [P['vigStart'], P['vigRange'], P['vigFalloff']],
                     'samples': [{'uv': uv, 'in': c, 'out': post_apply(P, c, uv)} for uv, c in SAMPLES]}
    plane = [0.098039, 0.2, 0.419608, 0.8]
    out['colorCorrection'] = [
        {'in': c, 'w': w, 'plane': plane, 'out': color_correct(c, w, plane)}
        for c, w in [((0.6, 0.5, 0.3), 0.0), ((0.6, 0.5, 0.3), 0.5), ((0.6, 0.5, 0.3), 1.25), ((0.1, 0.9, 0.2), 0.3)]]
    out['outlineCorrection'] = [{'in': [0.2, 0.1, 0.05], 'plane': plane, 'out': outline_correct([0.2, 0.1, 0.05], plane)}]
    json.dump(out, open(sys.argv[1] if len(sys.argv) > 1 else '/dev/stdout', 'w'), indent=1)
