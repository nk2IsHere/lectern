"""Resolve the glow/bloom/post-related props of the treehouse slice (scene agent, every camera, and every
agent with a glow-relevant key) with parent-prop inheritance, from the slice's typed-JSON mirror.
Usage: glowprops.py <slice json dir>"""
import json, os, re, sys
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
            else: out.setdefault('__missing_parents', []).append(f)
    for p in ps.get('props', []):
        out[p['key'].get('name') or p['key'].get('$sym')] = p['value']
    return out
scene = json.load(open(os.path.join(J, 'scene', 'adv_forestTreehouse.scene.json')))['root']['$extra']['agents']
PAT = re.compile(r'glow|bloom|after effects|fx |exposure|tonemap|levels|emission|render layer|fog override|fog mesh', re.I)
for a in scene:
    name = a['mAgentName']; f = flatten(a['mAgentSceneProps'])
    keys = {k: v for k, v in f.items() if isinstance(k, str) and PAT.search(k)}
    is_cam = any(k.startswith('Field of View') or k == 'Exposure' for k in f)
    if name.endswith('.scene') or is_cam or 'sun' in name.lower() or 'sky' in name.lower() or any('Glow' in k for k in keys):
        print('==', name, '(camera)' if is_cam else '', f.get('__missing_parents', ''))
        for k in sorted(keys): print('   %s = %s' % (k, json.dumps(keys[k])[:120]))
