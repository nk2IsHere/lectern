# Second-pass chore census: roles (dialog exchange / idle node / prop AnimOrChore / nested-only), sawtooth loops,
# blocks past chore end, agent-track usage per chore, "default" agents, chore flags.
# usage: python3 -I census2.py <slice>/json <census.json> <out.json>
import sys, os, json, re, collections
J, cj, out = sys.argv[1], sys.argv[2], sys.argv[3]
cen = json.load(open(cj))
C = collections.Counter

def sname(s): return s.get('name') or s.get('$sym')

# roots from dlog
dl = json.load(open(os.path.join(J, 'dlog', 'env_forestTreehouse.dlog.json')))
roles = collections.defaultdict(set)
for n in dl['root']['$extra']['nodes']:
    for h in re.findall(r'"file": "([^"]+\.chore)"', json.dumps(n)):
        roles[h.lower()].add('dlog:' + n['$type'][7:])
# roots from props
for f in os.listdir(os.path.join(J, 'prop')):
    d = json.load(open(os.path.join(J, 'prop', f)))
    for p in d['root'].get('props', []):
        for h in re.findall(r'"file": "([^"]+\.chore)"', json.dumps(p['value'])):
            roles[h.lower()].add('prop:' + str(sname(p['key'])))
# scene
for f in os.listdir(os.path.join(J, 'scene')):
    for h in re.findall(r'"file": "([^"]+\.chore)"', open(os.path.join(J, 'scene', f)).read()):
        roles[h.lower()].add('scene')
# nested references
nested_in = collections.defaultdict(set)
for ch in cen['chores']:
    for ne in ch['nested']:
        nested_in[(ne['file'] or '').lower()].add(ch['name'])

rep = dict(roles=C(), flags12=[], sawtooth=0, sawtooth_examples=[], past_end=C(), past_end_max=0.0,
           cam_chores=0, vis_chores=0, loc_chores=0, default_agent=[], kinds_by_role=collections.defaultdict(C),
           lengths=collections.defaultdict(list), unreferenced=[])
cdir = os.path.join(J, 'chore')
for f in sorted(os.listdir(cdir)):
    d = json.load(open(os.path.join(cdir, f)))['root']
    nm = d['mName'].lower()
    r = roles.get(nm, set())
    role = ('exchange' if any('Exchange' in x for x in r) else 'idle-node' if any('Idle' in x for x in r)
            else 'logic' if any('Logic' in x for x in r) else 'prop' if any(x.startswith('prop') for x in r)
            else 'scene' if 'scene' in r else 'nested' if nm in nested_in else 'unreferenced')
    rep['roles'][role] += 1
    rep['lengths'][role].append(round(d['mLength'], 2))
    if role == 'unreferenced': rep['unreferenced'].append(d['mName'])
    if d['mFlags'] & 8: rep['flags12'].append((d['mName'], d['mFlags'], role))
    ags = [a['mAgentName'] for a in d['$extra']['agents']]
    if 'default' in [a.lower() for a in ags]: rep['default_agent'].append((d['mName'], role))
    keys = set()
    for res in d['$extra']['resources']:
        ex = res['mControlAnimation']['$extra']
        for v, n in zip(ex.get('values', []), ex.get('valueNames', [])):
            name = n.get('name') or n['$sym']; keys.add(name)
            if name == 'Time':
                s = v['mSamples']
                if any(s[i + 1]['mValue'] < s[i]['mValue'] - 0.5 for i in range(len(s) - 1)):
                    rep['sawtooth'] += 1
                    if len(rep['sawtooth_examples']) < 6: rep['sawtooth_examples'].append((d['mName'], sname(res['mResName']), len(s)))
        for b in res['mBlocks']:
            over = b['mEndTime'] - d['mLength']
            if over > 1e-3:
                rep['past_end']['<0.5s' if over < 0.5 else '<2s' if over < 2 else '>=2s'] += 1
                rep['past_end_max'] = max(rep['past_end_max'], over)
    rep['cam_chores'] += 'Active Camera' in keys
    rep['vis_chores'] += 'Runtime: Visible' in keys
    rep['loc_chores'] += 'Scene: Location Info' in keys
    for res in d['$extra']['resources']:
        h = res.get('mhObject') or {}
        rep['kinds_by_role'][role][h.get('typeCrc', 'agent' if res['mbIsAgentResource'] else 'none')] += 1
rep['lengths'] = {k: dict(n=len(v), min=min(v), median=sorted(v)[len(v) // 2], max=max(v)) for k, v in rep['lengths'].items()}
json.dump(rep, open(out, 'w'), indent=1, default=lambda o: dict(o) if isinstance(o, C) else list(o))
print(json.dumps(rep, indent=1, default=lambda o: dict(o) if isinstance(o, C) else list(o))[:6000])
