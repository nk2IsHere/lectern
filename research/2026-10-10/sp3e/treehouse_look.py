"""Resolve the treehouse scene's light and render agent properties (with parent-prop inheritance)
from the slice's typed-JSON mirror, and compute the engine-derived light values (final colour,
selection brightness, attenuation constants, wrap constants) per the rules in REPORT-look-re.md.
Usage: treehouse_look.py <slice json dir> <out.json>"""
import json, os, sys
J = sys.argv[1]
props = {}
def load_prop(fn):
    if fn in props: return props[fn]
    p = os.path.join(J, 'prop', fn + '.json')
    props[fn] = json.load(open(p))['root'] if os.path.exists(p) else None
    return props[fn]
def flatten(ps, seen=()):
    out = {}
    for par in ps.get('parents', []) or []:
        f = par.get('file') if isinstance(par, dict) else None
        if f and f not in seen:
            pp = load_prop(f)
            if pp: out.update(flatten(pp, seen + (f,)))
    for p in ps.get('props', []):
        out[p['key'].get('name') or p['key'].get('$sym')] = p['value']
    return out
scene = json.load(open(os.path.join(J, 'scene', 'adv_forestTreehouse.scene.json')))['root']['$extra']['agents']
lum = lambda c: 0.3 * c[0] + 0.59 * c[1] + 0.11 * c[2]
TYPES = {0: 'directional', 1: 'point', 2: 'local ambient', 3: 'directional shadow'}
lights, meshes, sceneprops = [], [], None
for a in scene:
    name = a['mAgentName']
    f = flatten(a['mAgentSceneProps'])
    if name.endswith('.scene'): sceneprops = f; continue
    if 'Light Type' in f:
        t = f['Light Type']['mLightType']
        col, dark = f.get('Light Color', [1, 1, 1, 1]), f.get('Light Color Dark', [0, 0, 0, 1])
        I, D = f.get('Light Intensity', 1.0), f.get('Light Dimmer', 1.0)
        final = [(dark[k] + (col[k] - dark[k]) * D) * I for k in range(3)]
        mn, mx, w = f.get('Light Min Distance', 0.01), f.get('Light Max Distance', 2.0), f.get('Light Wrap Around', 0.0)
        w = max(w, -0.999999)
        rng = max(mx - mn, 0.0)
        if mx <= 0.01: c0, c1 = 0.0, 0.0
        elif rng <= 0.01: c0, c1 = 256.0, -256.0 / mx
        else: c0, c1 = 1 + mn / rng, -1 / rng
        loc = f.get('Scene: Location Info') or {}
        lights.append({'name': name, 'type': t, 'typeName': TYPES.get(t, str(t)), 'groups': [g.get('name', g.get('$sym')) for g in f.get('Light Groups', [])],
            'color': col, 'colorDark': dark, 'intensity': I, 'dimmer': D, 'finalColor': final,
            'intensityDiffuse': f.get('Light Intensity Diffuse', 1.0), 'intensitySpecular': f.get('Light Intensity Specular', 1.0),
            'selectBrightness': lum(col) * I * D, 'minDist': mn, 'maxDist': mx, 'attC0': c0, 'attC1': c1,
            'wrap': w, 'wrapA': 1 / (1 + w), 'wrapB': w / (1 + w), 'keyLight': f.get('Light Key Light', False),
            'dynamicOnLightmap': f.get('Dynamic on LightMap', False), 'turnedOn': f.get('Light Turned On', True),
            'toonPriority': f.get('Light Toon Priority', 1.0), 'attach': loc.get('mAttachmentAgent'),
            'localTransform': loc.get('mInitialLocalTransform')})
    elif 'D3D Mesh' in f or 'D3D Mesh List' in f:
        lg = f.get('Render Lighting Groups', {}).get('$map', [])
        meshes.append({'name': name, 'lightingGroups': lg, 'lightEnv': f.get('Render LightEnv Enable', False),
            'lightEnvNode': (f.get('Render LightEnv Node') or {}).get('name'), 'castShadow': f.get('Cast Shadow', False),
            'receiveShadows': f.get('Receive Shadows', True), 'receiveShadowIntensity': f.get('Receive Shadow Intensity', 1.0),
            'fogOverride': f.get('Fog Override settings', False), 'fogMeshEnabled': f.get('Fog Mesh Enabled', False),
            'fogNear': f.get('Fog Mesh Near Plane'), 'fogFar': f.get('Fog Mesh Far Plane'), 'toonOutline': f.get('Render Toon Outline', True),
            'sortedAlphaRef': f.get('Render Sorted Alpha Ref', 0.5), 'diffuseColor': f.get('Render Diffuse Color'), 'emissionColor': f.get('Render Emission Color')})
keys = ['Ambient Color', 'Shadow Color', 'Fog Enabled', 'Fog Color', 'Fog Near Plane', 'Fog Far Plane', 'LightEnv Enabled', 'LightEnv Intensity',
        'LightEnv Saturation', 'LightEnv Tint', 'FX Levels Enabled', 'FX Levels Black Point', 'FX Levels White Point', 'FX Levels Intensity',
        'HDR lightmaps Enabled', 'HDR lightmaps Intensity', 'FX Brush Outline Enable', 'FX Brush DOF Enable', 'FX Tonemap Enabled', 'FX Tonemap RGB Enabled']
sc = {k: sceneprops.get(k) for k in keys}
json.dump({'scene': sc, 'lights': lights, 'meshes': meshes}, open(sys.argv[2], 'w'), indent=1)
print(json.dumps(sc))
for l in lights:
    print('%-40s %-18s grp=%-22s fin=(%.3f,%.3f,%.3f) B=%.3f min=%.2f max=%.1f c0=%.3f c1=%.4f wrap=%.2f key=%s dyn=%s on=%s att=%s' % (
        l['name'], l['typeName'], ','.join(map(str, l['groups'])), *l['finalColor'], l['selectBrightness'], l['minDist'], l['maxDist'],
        l['attC0'], l['attC1'], l['wrap'], l['keyLight'], l['dynamicOnLightmap'], l['turnedOn'], l['attach']))
from collections import Counter
print('meshes', len(meshes), 'lightEnv', sum(m['lightEnv'] for m in meshes), 'castShadow', sum(bool(m['castShadow']) for m in meshes),
      'fogOverride', [(m['name'], m['fogMeshEnabled']) for m in meshes if m['fogOverride']])
print('group values', Counter(v for m in meshes for kv in m['lightingGroups'] for v in [json.dumps(kv)[:0] or (kv[1].get('name') or kv[1].get('$sym') if isinstance(kv, list) else str(kv))]).most_common(30))
