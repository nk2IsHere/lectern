import json, glob, re, os, collections
D = '/Volumes/external/mcsm-data/converted/s1/slices/ep101/json/chore/'
PAT = re.compile(r'^(Render FX Color Enabled|FX |After Effects|Exposure|Glow Clear|LightEnv Background)')
agg = collections.defaultdict(list)
def chore(ex, f, depth):
    owner = {}
    for a in ex['agents']:
        for i in a['mResources']: owner[i] = a['mAgentName']
    for i, res in enumerate(ex['resources']):
        ca = (res.get('mControlAnimation') or {}).get('$extra') or {}
        for v in ca.get('values', []):
            b = v.get('Baseclass_AnimatedValueInterface<T>', {}).get('Baseclass_AnimationValueInterfaceBase', {})
            name = (b.get('mName') or {}).get('name', '')
            if PAT.match(name):
                agg[(name, owner.get(i))].append(os.path.basename(f)[:-11] + ('/emb' if depth else '') + ('' if res.get('mbEnabled') else '(off)'))
        find(res, f, depth + 1)
def find(o, f, depth):
    if isinstance(o, dict):
        if isinstance(o.get('resources'), list) and isinstance(o.get('agents'), list):
            chore(o, f, depth); return
        for v in o.values(): find(v, f, depth)
    elif isinstance(o, list):
        for v in o: find(v, f, depth)
for f in sorted(glob.glob(D + '*.json')):
    t = open(f).read()
    if 'FX ' not in t and 'Exposure' not in t and 'After Effects' not in t: continue
    find(json.loads(t)['root']['$extra'], f, 0)
for (k, a), fs in sorted(agg.items()):
    print('%-34s %-30s %2d  %s' % (k, a, len(fs), ', '.join(sorted(set(fs)))[:240]))
