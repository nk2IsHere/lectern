"""Writes packages/mcsm_look/test/support/post_vectors.dart from postfx_ref.py (run from this folder:
python3 postfx_ref.py vectors.json && python3 gen_dart_vectors.py vectors.json OUT.dart)."""
import json, sys
from postfx_ref import SCENES
d = json.load(open(sys.argv[1]))
def L(x): return '[' + ', '.join(repr(float(round(v, 9))) for v in x) + ']'
names = {'tonemapEnabled': 'FX Tonemap Enabled', 'tonemapIntensity': 'FX Tonemap Intensity', 'tonemapBlack': 'FX Tonemap Black Point',
         'tonemapWhite': 'FX Tonemap White Point', 'rgbEnabled': 'FX Tonemap RGB Enabled', 'rgbBlack': 'FX Tonemap RGB Black Points',
         'rgbWhite': 'FX Tonemap RGB White Points', 'rgbPivot': 'FX Tonemap RGB Pivots', 'rgbShoulder': 'FX Tonemap RGB Shoulder Intensities',
         'rgbToe': 'FX Tonemap RGB Toe Intensities', 'rgbSign': 'FX Tonemap RGB Signs', 'levelsEnabled': 'FX Levels Enabled',
         'levelsBlack': 'FX Levels Black Point', 'levelsWhite': 'FX Levels White Point', 'levelsIntensity': 'FX Levels Intensity',
         'vignetteEnabled': 'FX Vignette Tint Enabled', 'vignetteTint': 'FX Vignette Tint', 'vignetteFalloff': 'FX Vignette Falloff',
         'vignetteCenter': 'FX Vignette Center', 'vignetteCorners': 'FX Vignette Corners'}
out = ["// Generated from research/2026-10-14/postfx/postfx_ref.py (an\n// independent Python reference of 0x97dac0/0x9f2880 and ps 4072–4149).\nconst postScenes = <String, Map<String, Object>>{"]
for name, k in SCENES.items():
    out.append(f"  '{name}': {{")
    for kk, vv in k.items():
        if kk == 'tonemapType': out.append(f"    'FX Tonemap Type': {{'mVal': {vv}}},"); continue
        if isinstance(vv, bool): out.append(f"    '{names[kk]}': {'true' if vv else 'false'},")
        elif isinstance(vv, list): out.append(f"    '{names[kk]}': {L(vv)},")
        else: out.append(f"    '{names[kk]}': {float(vv)!r},")
    out.append("  },")
out.append("};\n")
out.append("const postVectors = <String, ({List<String> features, List<double> tonemap, List<List<double>> toe, List<List<double>> shoulder, List<double> cutoff, List<double> levels, List<double> vignette, List<(List<double>, List<double>, List<double>)> samples})>{")
for name in SCENES:
    v = d[name]
    out.append(f"  '{name}': (")
    out.append(f"    features: {json.dumps(v['features'])},".replace('"', "'"))
    out.append(f"    tonemap: {L(v['tonemap'])},")
    out.append(f"    toe: [{', '.join(L(c['toe']) for c in v['rgb'])}],")
    out.append(f"    shoulder: [{', '.join(L(c['shoulder']) for c in v['rgb'])}],")
    out.append(f"    cutoff: {L([c['cutoff'] for c in v['rgb']])},")
    out.append(f"    levels: {L(v['levels'])},")
    out.append(f"    vignette: {L(v['vignette'])},")
    out.append("    samples: [")
    for s in v['samples']:
        out.append(f"      ({L(s['uv'])}, {L(s['in'])}, {L(s['out'])}),")
    out.append("    ],\n  ),")
out.append("};\n")
out.append("const colorCorrectionVectors = <(List<double>, double, List<double>)>[")
for c in d['colorCorrection']:
    out.append(f"  ({L(c['in'])}, {float(c['w'])!r}, {L(c['out'])}),")
out.append("];\n")
out.append(f"const colorCorrectionPlane = {L(d['colorCorrection'][0]['plane'])};")
out.append(f"const outlineCorrectionVector = ({L(d['outlineCorrection'][0]['in'])}, {L(d['outlineCorrection'][0]['out'])});")
open(sys.argv[2], 'w').write('\n'.join(out) + '\n')
