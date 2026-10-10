"""Census of render-relevant overrides across S1 scenes (scene agent props + per-agent render keys).
Usage: scenecensus.py <dir of *.scene.json>"""
import collections, glob, json, os, sys

KEYS = ['Fog Enabled', 'LightEnv Enabled', 'HDR lightmaps Enabled', 'FX Tonemap Enabled', 'FX Tonemap RGB Enabled',
        'FX DOF Enabled', 'FX Brush Outline Enable', 'FX Bloom Intensity', 'FX Ambient Occlusion Enabled',
        'FX Sharp Shadows Enabled', 'FX Levels Enabled', 'FX Color Enabled', 'FX Vignette Tint Enabled',
        'After Effects Enabled', 'Ambient Color', 'Shadow Color', 'Specular Multiplier Enabled']
AGENT = ['Render Toon Outline', 'Override Toon Outline Color', 'Cast Shadow', 'Receive Shadows',
         'Render LightEnv Enable', 'Fog Override settings', 'Fog Mesh Enabled', 'Render Brush Force Enable',
         'Depth Of Field Enabled', 'FX Motion Blur Enabled', 'FX Radial Blur Enabled', 'Exposure']

def name(p):
    return p['key'].get('name', p['key']['$sym'])

scene_vals = collections.defaultdict(collections.Counter)
agent_vals = collections.defaultdict(collections.Counter)
n = 0
for f in sorted(glob.glob(os.path.join(sys.argv[1], '*.json'))):
    d = json.load(open(f))
    agents = d['root'].get('$extra', {}).get('agents', [])
    if not agents: continue
    n += 1
    for a in agents:
        props = {name(p): p['value'] for p in a['mAgentSceneProps']['props']}
        is_scene = a['mAgentName'].endswith('.scene')
        for k in (KEYS if is_scene else AGENT):
            if k in props:
                v = props[k]
                if isinstance(v, list): v = tuple(round(x, 3) for x in v)
                (scene_vals if is_scene else agent_vals)[k][v] += 1
print('scenes', n)
for k in KEYS: print('scene', k, dict(scene_vals[k]))
for k in AGENT: print('agent', k, dict(agent_vals[k]))
