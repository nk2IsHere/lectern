"""For every S1 scene (typed-JSON mirror), list agents whose prop chain includes a mesh family with outline
materials, with the agent's effective "Render Toon Outline" (scene agent props over parent props over
module_renderable). Only agents whose effective value is true can submit an outline draw (0x6a3e45).
Usage: scene_outline_agents.py <json dir with scene/ and prop/> [family-regex]"""
import collections, json, os, re, sys
J = sys.argv[1]
FAM = re.compile(sys.argv[2] if len(sys.argv) > 2 else
    r'skM0_(creeper|enderman|ghast|spiderCave)|skM1_(aiden|ellie|gabriel102|ivor|lukas|magnus|nohr|petra|skeleton|slab|zombie|zombie107|zombieBaby|zombiePigman|whitePumpkin|genericFemaleGriefer|genericMaleGriefer|gladiatorFemaleC)\b|skM5_(horse|reuben)|obj_(blockStone|creeperFlat|zombieFlat|zombieWalking)')
cache = {}
def load(fn):
    if fn not in cache:
        p = os.path.join(J, 'prop', fn + '.json')
        cache[fn] = json.load(open(p))['root'] if os.path.exists(p) else None
    return cache[fn]
def chain(ps, seen=()):
    out = []
    for par in ps.get('parents', []) or []:
        f = par.get('file') if isinstance(par, dict) else None
        if f and f not in seen:
            out.append(f); pp = load(f)
            if pp: out += chain(pp, seen + (f,))
    return out
def flatten(ps, seen=()):
    out = {}
    for par in ps.get('parents', []) or []:
        f = par.get('file') if isinstance(par, dict) else None
        if f and f not in seen:
            pp = load(f)
            if pp: out.update(flatten(pp, seen + (f,)))
    for p in ps.get('props', []):
        out[p['key'].get('name') or p['key'].get('$sym')] = p['value']
    return out
tally = collections.Counter()
for fn in sorted(os.listdir(os.path.join(J, 'scene'))):
    agents = json.load(open(os.path.join(J, 'scene', fn)))['root']['$extra']['agents']
    for a in agents:
        ps = a['mAgentSceneProps']; ch = chain(ps)
        fams = sorted({m.group(0) for c in ch for m in [FAM.search(c)] if m})
        if not fams: continue
        v = flatten(ps).get('Render Toon Outline', True)
        tally[(fams[0], v)] += 1
        if v: print('%-45s %-28s %-30s Render Toon Outline = %s' % (fn[:-11], a['mAgentName'], fams[0], v))
print('(family, effective Render Toon Outline) -> agents over all S1 scenes')
for k, n in sorted(tally.items()): print('  ', k, n)
