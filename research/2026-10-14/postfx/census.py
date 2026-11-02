"""Census of scene-level post/FX/colour keys over the Ep101 slice's scene agents."""
import json, re, sys
import os
SL = os.environ.get('MCSM_DATA', 'data') + '/converted/s1/slices/ep101/'
m = json.load(open(SL + 'manifest.json'))
sym = json.load(open(SL + 'symbols.json'))
PAT = re.compile(r'^(FX |After Effects|Glow Clear|LightEnv Background|HDR|Exposure|Frame Buffer|Specular .*Multiplier|Fog |Ambient Color|Shadow Color|Brightness|Gamma)', re.I)
propcache = {}
def prop(name):
    if name not in propcache:
        try:
            d = json.load(open(SL + 'json/prop/' + name + '.json'))
            propcache[name] = {p['key']['name'] if isinstance(p['key'], dict) and 'name' in p['key'] else sym.get(p['key']['$sym'], p['key']['$sym']): p['value'] for p in d['root']['props']}
        except FileNotFoundError:
            propcache[name] = None
    return propcache[name]
def fmt(v):
    if isinstance(v, float): return '%g' % v
    if isinstance(v, list): return '[' + ','.join(fmt(x) for x in v) + ']'
    if isinstance(v, dict): return json.dumps(v)[:60]
    return str(v)
only3d = '--all' not in sys.argv
for a in m['agents']:
    if a['kind'] != 'scene': continue
    if only3d and not a['name'].startswith('adv_'): continue
    vals = {}
    src = {}
    for p in reversed(a['props']):
        pr = prop(p)
        if pr is None: print('  missing prop', p); continue
        for k, v in pr.items():
            if PAT.match(k): vals[k] = v; src[k] = p
    for h, kv in a['localKeys'].items():
        k = sym.get(h, h)
        if PAT.match(k): vals[k] = kv['value']; src[k] = 'scene'
    print('==', a['name'], 'props:', ','.join(a['props']))
    for k in sorted(vals):
        print('   %-40s %-28s %s' % (k, fmt(vals[k]), src[k]))
