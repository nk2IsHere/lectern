#!/usr/bin/env python3
"""Walk the D1 chores the way mcsm_chore's ChoreInst instances them (0x7dd560 top level,
0x6ede50 nested: one nested agent per parent agent, chosen through `Chore- Agent Name Remap`
else `default`) and report, for every chore agent reached:

  - the scene agent it resolves to (or that it is skipped: not in the scene and mFlags & 4 == 0),
  - ChoreAgent::Attachment (mbDoAttach) with the attach target resolved through the nested remap,
  - the agent-resource tracks it carries (absoluteNode, Runtime: Visible, Scene: Location Info),
  - the animation files it plays.

It also lists top-level chore agents that are NOT scene agents (the ones our runtime skips silently).

Usage: d1_agents.py <slice dir> [chore ...]
Reads only the mcsm json mirror (json/chore, json/scene); no game data is embedded here.
"""
import json
import os
import sys

SLICE = sys.argv[1]
CHORES = sys.argv[2:] or [
    'bg_forestTreehouse_treeHouse_blocker.chore',
    'env_forestTreehouse_cs_treeHouse_1.chore',
    'env_forestTreehouse_cs_treeHouse_6.chore',
    'env_forestTreehouse_cs_treeHouse_5.chore',
    'env_forestTreehouse_cs_treeHouse_7.chore',
]
REMAP_SYM = 'd3f307f7bc0feea8'

_cache = {}


def load(name):
    if name in _cache:
        return _cache[name]
    p = os.path.join(SLICE, 'json', 'chore', name + '.json')
    d = json.load(open(p)) if os.path.exists(p) else None
    _cache[name] = d
    return d


scene = json.load(open(os.path.join(SLICE, 'json', 'scene', 'adv_forestTreehouse.scene.json')))
scene_agents = {a['mAgentName'].lower(): a['mAgentName'] for a in scene['root']['$extra']['agents']}


def sym(s):
    if isinstance(s, dict):
        return s.get('name') or s.get('file') or s.get('$sym') or s.get('$handle')
    return s


def remap_of(r):
    for p in r['mResourceProperties'].get('props', []):
        k = p['key']
        if k.get('$sym') == REMAP_SYM or k.get('name') == 'Chore- Agent Name Remap':
            return {a: b for a, b in p['value']['$map']}
    return {}


def tracks(r):
    out = []
    ex = (r.get('mControlAnimation') or {}).get('$extra') or {}
    for v in ex.get('values', []):
        base = v['Baseclass_AnimatedValueInterface<T>']['Baseclass_AnimationValueInterfaceBase']
        out.append((sym(base['mName']), v.get('mSamples', [])))
    return out


def is_chore(r):
    h = r.get('mhObject') or {}
    return (h.get('file') or '').endswith('.chore')


def file_of(r):
    return (r.get('mhObject') or {}).get('file')


rows = []
skipped = {}


def visit(chore, ca, scene_agent, remap, path, outer_block, depth):
    """ca: chore agent dict, scene_agent: resolved scene agent name, remap: {nested name: outer name}."""
    d = load(chore)
    res = d['root']['$extra']['resources']
    att = ca['mAttachment']
    if att.get('mbDoAttach'):
        to = att['mAttachTo']
        # resolve the attach target through this level's remap chain
        resolved = remap.get(to, to)
        rows.append(('ATTACH', path, ca['mAgentName'], scene_agent, to, resolved, att['mAttachToNode'],
                     att['mAttachPos'], att['mAttachQuat'], att['mbAttachPreserveWorldPos'],
                     att['mbLeaveAttachedWhenComplete'], outer_block))
    for i in ca['mResources']:
        r = res[i]
        if not r['mbEnabled']:
            continue
        blocks = [(round(b['mStartTime'], 3), round(b['mEndTime'], 3)) for b in r.get('mBlocks', [])]
        if r['mbIsAgentResource']:
            for n, s in tracks(r):
                if n in ('absoluteNode', 'Runtime: Visible', 'Scene: Location Info', 'relativeNode'):
                    if s:
                        rows.append(('TRACK', path, ca['mAgentName'], scene_agent, n,
                                     [(round(x['mTime'], 3), x['mValue']) for x in s][:6]))
        elif is_chore(r):
            nf = file_of(r)
            nd = load(nf)
            if nd is None:
                rows.append(('MISSINGCHORE', path, ca['mAgentName'], scene_agent, nf))
                continue
            rm = remap_of(r)
            want = rm.get(ca['mAgentName'], ca['mAgentName'])
            nca = None
            for a in nd['root']['$extra']['agents']:
                if a['mAgentName'].lower() == want.lower():
                    nca = a
            if nca is None:
                for a in nd['root']['$extra']['agents']:
                    if a['mAgentName'].lower() == 'default':
                        nca = a
            if nca is None:
                continue
            # nested remap: {nca: scene agent} then {nested name: this level's name}
            nrm = {nca['mAgentName']: scene_agent}
            for k, v in rm.items():
                nrm[v] = remap.get(k, k)
            visit(nf, nca, scene_agent, nrm, path + ' > ' + nf + '@' + str(blocks), blocks, depth + 1)
        else:
            f = file_of(r)
            if f and f.endswith('.anm'):
                rows.append(('ANM', path, ca['mAgentName'], scene_agent, f, blocks))


for c in CHORES:
    d = load(c)
    for ca in d['root']['$extra']['agents']:
        n = ca['mAgentName']
        sa = scene_agents.get(n.lower())
        if sa is None and ca['mFlags'] & 4 == 0:
            skipped.setdefault(n, []).append(c)
            # still walk it, to show what it would drive
            visit(c, ca, n + ' [NOT IN SCENE]', {n: n + ' [NOT IN SCENE]'}, c, None, 0)
            continue
        visit(c, ca, sa or n, {n: sa or n}, c, None, 0)

print('# top-level chore agents that are not scene agents (skipped by ChoreInst, 0x7de0fe)')
for n, cs in sorted(skipped.items()):
    print('  %-40s %s' % (n, ', '.join(cs)))
print()
for r in rows:
    if r[0] == 'ATTACH':
        print('ATTACH  chore-agent=%s scene-agent=%s  to=%s -> %s node=%s pos=%s quat=%s preserveWorld=%s leaveAttached=%s\n        via %s' % (
            r[2], r[3], r[4], r[5], r[6], r[7], r[8], r[9], r[10], r[1]))
for r in rows:
    if r[0] == 'TRACK':
        print('TRACK   %s  %-14s %s   (%s)' % (r[3], r[4], json.dumps(r[5])[:400], r[1]))
for r in rows:
    if r[0] == 'MISSINGCHORE':
        print('MISSING-NESTED %s for %s (%s)' % (r[4], r[3], r[1]))
manifest = json.load(open(os.path.join(SLICE, 'manifest.json')))
skel = {a['name'].lower(): a.get('skeleton') for a in manifest['agents']}
seen = set()
print()
print('# animation resources on agents without a skeleton (the converter skips these clips)')
for r in rows:
    if r[0] == 'ANM':
        k = (r[3], r[4])
        if k in seen:
            continue
        seen.add(k)
        sa = r[3]
        if 'NOT IN SCENE' in sa or skel.get(sa.lower()) is None:
            print('ANM     %-40s %-75s %s' % (sa, r[4], r[5]))
