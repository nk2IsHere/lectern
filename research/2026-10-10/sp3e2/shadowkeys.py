"""Dump the shadow/specular/glow/outline-related keys of every agent in a slice's scene (with parent-prop
inheritance), plus the module defaults, from the slice typed-JSON mirror.
Usage: shadowkeys.py <slice json dir> <scene name> <regex> [--modules]"""
import json, os, re, sys
J, SCENE, PAT = sys.argv[1], sys.argv[2], re.compile(sys.argv[3], re.I)
props = {}
def load_prop(fn):
    if fn in props: return props[fn]
    p = os.path.join(J, 'prop', fn + '.json')
    props[fn] = json.load(open(p))['root'] if os.path.exists(p) else None
    return props[fn]
def flatten(ps, seen=()):
    out, src = {}, {}
    for par in ps.get('parents', []) or []:
        f = par.get('file') if isinstance(par, dict) else None
        if f and f not in seen:
            pp = load_prop(f)
            if pp:
                o, s = flatten(pp, seen + (f,)); out.update(o); src.update(s)
    for p in ps.get('props', []):
        k = p['key'].get('name') or p['key'].get('$sym'); out[k] = p['value']; src[k] = 'own'
    return out, src
def short(v):
    s = json.dumps(v); return s if len(s) < 140 else s[:137] + '...'
if '--modules' in sys.argv:
    for fn in sorted(os.listdir(os.path.join(J, 'prop'))):
        if not fn.startswith(('module_', 'project_')): continue
        f, _ = flatten(load_prop(fn[:-5]))
        hits = {k: v for k, v in f.items() if PAT.search(k)}
        if hits: print('##', fn[:-5]); [print('   %-40s %s' % (k, short(v))) for k, v in hits.items()]
    sys.exit()
agents = json.load(open(os.path.join(J, 'scene', SCENE + '.scene.json')))['root']['$extra']['agents']
for a in agents:
    f, src = flatten(a['mAgentSceneProps'])
    hits = {k: v for k, v in f.items() if PAT.search(k)}
    if hits:
        print('##', a['mAgentName'], '[parents: %s]' % ','.join(p.get('file', '?') for p in a['mAgentSceneProps'].get('parents', []) if isinstance(p, dict)))
        for k, v in hits.items(): print('   %-40s %-5s %s' % (k, src[k], short(v)))
