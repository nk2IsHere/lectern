"""Census of the per-agent outline keys over every S1 prop (typed-JSON mirror from `mcsm json --glob '*.prop'`):
"Render Toon Outline" (render object +0x440, gates the outline draw at 0x6a3e45), "Override Toon Outline Color",
"Toon Outline Color", and the dead "Render Outline Modify/Min/Max Size" keys. Also cross-checks the
props of every S1 mesh family that carries outline materials (outline_census.py) and reports their flattened
"Render Toon Outline" value through parent props.
Usage: toonkey_census.py <json/prop dir> [outline_census --list output]"""
import collections, json, os, re, sys
D = sys.argv[1]
KEYS = ('Render Toon Outline', 'Override Toon Outline Color', 'Toon Outline Color',
        'Render Outline Modify Size', 'Render Outline Min Size', 'Render Outline Max Size')
cache = {}
def load(fn):
    if fn not in cache:
        p = os.path.join(D, fn + '.json')
        cache[fn] = json.load(open(p))['root'] if os.path.exists(p) else None
    return cache[fn]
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
own = collections.Counter(); vals = collections.defaultdict(collections.Counter)
for fn in sorted(os.listdir(D)):
    r = load(fn[:-5])
    if not r: continue
    for p in r.get('props', []):
        k = p['key'].get('name')
        if k in KEYS:
            own[k] += 1; vals[k][json.dumps(p['value'])] += 1
print('props scanned:', len(os.listdir(D)))
for k in KEYS: print('%-30s set in %4d props  values %s' % (k, own[k], dict(vals[k])))
for m in ('module_renderable.prop',):
    r = load(m); print(m, {k: v for k, v in flatten(r).items() if k in KEYS} if r else 'missing')
# mesh families with outline materials -> their <family>.prop flattened value
fams = ['skM0_creeper', 'skM0_enderman', 'skM0_ghast', 'skM0_spiderCave', 'skM1_aiden', 'skM1_ellie', 'skM1_gabriel102',
        'skM1_ivor', 'skM1_lukas', 'skM1_magnus', 'skM1_nohr', 'skM1_petra', 'skM1_skeleton', 'skM1_slab', 'skM1_zombie',
        'skM1_zombie107', 'skM1_zombieBaby', 'skM1_zombiePigman', 'skM5_horse', 'skM5_reuben', 'obj_blockStone',
        'obj_creeperFlat', 'obj_zombieFlat', 'obj_zombieWalking', 'skM1_whitePumpkin', 'skM1_genericFemaleGriefer',
        'skM1_genericMaleGriefer', 'skM1_gladiatorFemaleC']
for f in fams:
    r = load(f + '.prop')
    print('  %-28s Render Toon Outline = %s' % (f + '.prop', flatten(r).get('Render Toon Outline', '(module default)') if r else '(no prop)'))
