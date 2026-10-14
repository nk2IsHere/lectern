import json, collections
SL = '/Volumes/external/mcsm-data/converted/s1/slices/ep101/'
m = json.load(open(SL + 'manifest.json')); sym = json.load(open(SL + 'symbols.json'))
cache = {}
def prop(n):
    if n not in cache:
        try:
            d = json.load(open(SL + 'json/prop/' + n + '.json'))
            cache[n] = {(p['key'].get('name') or sym.get(p['key']['$sym'], p['key']['$sym'])): p['value'] for p in d['root']['props']}
        except FileNotFoundError: cache[n] = {}
    return cache[n]
KEYS = ['Light Color Correction', 'Render Color Correction', 'Render FX Color Enabled', 'FX Color Enabled', 'FX Color Tint', 'FX Color Opacity', 'FX Levels Enabled', 'FX Radial Blur Enabled', 'FX Motion Blur Enabled', 'Exposure']
off = collections.Counter(); cams = []
for a in m['agents']:
    val = {}; src = {}
    for p in reversed(a['props']):
        for k, v in prop(p).items():
            if k in KEYS: val[k] = v; src[k] = p
    for h, kv in a['localKeys'].items():
        k = sym.get(h, h)
        if k in KEYS: val[k] = kv['value']; src[k] = 'local'
    if val.get('Render FX Color Enabled') is False:
        off[(a.get('scene'), src['Render FX Color Enabled'])] += 1
        print('RFX off', a['name'], a.get('scene'), a['kind'], src['Render FX Color Enabled'])
    if a['kind'] == 'camera' or 'FX Color Enabled' in val and a['kind'] != 'scene':
        nondef = {k: v for k, v in val.items() if k != 'Render FX Color Enabled' and src[k] not in ('module_camera.prop',)}
        if nondef: print('CAM', a['name'], a.get('scene'), nondef, {k: src[k] for k in nondef})
print(off)
