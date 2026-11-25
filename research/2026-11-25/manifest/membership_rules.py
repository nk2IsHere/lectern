# Whether an episode's membership of its season's files (today the
# manifest's assets' outputs) follows from its file names (the manifest's
# `files`, by Telltale type) by the converter's naming rules
# (formats/port/slice.md). Prints, per episode, the season files the two
# disagree on.
#
#   python3 membership_rules.py <game folder>
import collections, json, os, sys

G = sys.argv[1]
EPS = {'s1': ['ep101', 'ep102', 'ep103', 'ep104', 'ep105', 'ep106', 'ep107', 'ep108', 'adv_forestTreehouse'],
       's2': ['ep201', 'ep202', 'ep203', 'ep204', 'ep205', 'adv_orderHallTreasureRoom201']}

def stem(b): return b.split('.')[0]

def rules(m, agents):
    names = collections.defaultdict(set)
    for t, v in m['files'].items():
        for n in v: names[t].add(n.lower())
    for a in m['assets']:
        s = a['source'].lower()
        if '.' in s: names[s.rsplit('.', 1)[-1]].add(s)
    lua = {f.lower() for rs in m.get('resourceSets', []) if rs.get('enabled') for f in rs.get('files', []) if f.lower().endswith('.lua')}
    rigs = {(a.get('outputs') or {}).get('rig', '').lower() for a in agents}
    scenes = {s['name'].lower() for s in m['scenes']} | {m['scene'].lower()}
    def held(p):
        q = p.lower(); parts = q.split('/'); b = parts[-1]; st = stem(b); top = parts[0]
        if top == 'json' and b.endswith('.json'): return b[:-5] in names[parts[1]]
        if top == 'flows': return st + '.dlog' in names['dlog']
        if top == 'animations': return st + '.anm' in names['anm'] and (parts[1] == '_props' or parts[1] + '.skl' in names['skl'])
        if top == 'textures': return st + '.d3dtx' in names['d3dtx']
        if top == 'meshes': return st + '.d3dmesh' in names['d3dmesh']
        if top == 'rigs': return q in rigs
        if top == 'skeletons': return st + '.skl' in names['skl']
        if top == 'probes': return st + '.probe' in names['probe']
        if top == 'fonts': return parts[1] + '.font' in names['font'] if len(parts) > 2 else st + '.font' in names['font']
        if top == 'particles': return b[:-5] in names['particle'] if b.endswith('.json') else st + '.particle' in names['particle']
        if top == 'audio' and parts[1] == 'voice': return st + '.wav' in names['wav']
        if top == 'audio' and parts[1] == 'banks': return parts[2] + '.bank' in names['bank']
        if top == 'audio': return bool(names['bank'])
        if top == 'scripts': return st + '.lua' in lua or b == 'index.json'
        if top == 'enlighten': return len(parts) == 2 or parts[1] + '.scene' in scenes
        if top == 'materials': return b[:-5] in names['prop'] if b.endswith('.gltf') else None
        if top == 'estores': return b[:-5] in names['estore'] if b.endswith('.json') else None
        return None
    return held

for season, eps in EPS.items():
    files = []
    for root, _, fs in os.walk(f'{G}/{season}'):
        for f in fs:
            rel = os.path.relpath(os.path.join(root, f), f'{G}/{season}')
            if rel != 'metadata.yml': files.append(rel)
    for e in eps:
        m = json.load(open(f'{G}/{e}/manifest.json'))
        agents = json.load(open(f'{G}/{e}/cooked/agents.json'))
        outs = {o.lower() for a in m['assets'] for o in a['outputs']}
        held = rules(m, agents)
        bad = collections.Counter(); ex = {}
        for p in files:
            a = p.lower() in outs; r = held(p)
            if a != r:
                k = (p.split('/')[0] + ('/' + p.split('/')[1] if p.startswith(('json/', 'audio/')) else ''), a, r)
                bad[k] += 1; ex.setdefault(k, p)
        print(e, 'agree' if not bad else dict(bad))
        for k, p in list(ex.items())[:6]: print('   ', k, p)
