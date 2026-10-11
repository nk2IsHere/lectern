#!/usr/bin/env python3
"""Dump the mover-relevant data of one chore agent (SP3f blocking-movers research):

  per resource: name, priority, mFlags, Time / contribution keys, the control animation's
  kind-7 `absoluteNode` (the targeted-blocking frame T, flags + keys), the
  `Chore Resource- Targeted Blocking Agent Names` property keys (a0cdef2c704c1f56),
  and, for animation resources, the clip's kind-4 `absoluteNode` values from the slice
  sidecar (animations/<stem>/<clip>.json): flags, additive bit, first/last keys.
  Nested chore resources are followed one level (their `default` agent or same-name agent).

Usage: blockmovers.py <slice dir> <chore name> <agent> [--stem skM1_jesse]
Reads only the mcsm json mirror of the slice; no game data is embedded here.
"""
import json
import math
import os
import sys

ABS = 'e469742866da9111'      # absoluteNode
NAMES = 'a0cdef2c704c1f56'    # Chore Resource- Targeted Blocking Agent Names


def sym(s):
    if isinstance(s, dict):
        return s.get('name') or s.get('file') or s.get('$sym') or s.get('$handle')
    return s


def yaw(q):
    return math.degrees(2 * math.atan2(q[1], q[3]))


def ft(v):
    if isinstance(v, dict) and v.get('$type') == 'Transform':
        q, t = v['mRot'], v['mTrans']
        return 'q(%s) yaw=%.1f t(%s)' % (','.join('%.4f' % x for x in q), yaw(q),
                                         ','.join('%.4f' % x for x in t))
    if isinstance(v, dict) and '$u64' in v:
        return v['$u64']
    if isinstance(v, float):
        return '%.4f' % v
    return json.dumps(v)[:80]


def values(anim):
    if not anim or not isinstance(anim, dict):
        return []
    out = []
    for v in (anim.get('$extra') or {}).get('values', []):
        base = v.get('Baseclass_AnimatedValueInterface<T>', {}).get(
            'Baseclass_AnimationValueInterfaceBase', {})
        nm = base.get('mName') or {}
        out.append((nm.get('name') or nm.get('$sym'), nm.get('$sym'), base.get('mFlags', 0),
                    v.get('$type'), v.get('mSamples', [])))
    return out


def keys(samples, limit=12):
    s = ['%.4f[%s]=%s' % (x['mTime'], x['mTangentMode'], ft(x['mValue'])) for x in samples[:limit]]
    if len(samples) > limit:
        s.append('... (%d keys)' % len(samples))
    return '; '.join(s)


def clip_movers(slice_dir, stem, clip):
    p = os.path.join(slice_dir, 'animations', stem, clip.replace('.anm', '') + '.json')
    if not os.path.exists(p):
        return None
    d = json.load(open(p))
    out = []
    for v in d['values']:
        if v.get('kind') != 'mover':
            continue
        s = v['value'].get('mSamples', [])
        out.append((v['name'], v['flags'], s, d.get('length')))
    return out


def dump(slice_dir, chore, agent, stem, depth=0):
    p = os.path.join(slice_dir, 'json', 'chore', chore + '.json')
    if not os.path.exists(p):
        print('  ' * depth + '(no json for %s)' % chore)
        return
    d = json.load(open(p))
    ex = d['root']['$extra']
    ind = '  ' * depth
    agents = [a for a in ex['agents'] if a['mAgentName'].lower() == agent.lower()]
    if not agents and depth:
        agents = [a for a in ex['agents'] if a['mAgentName'].lower() == 'default']
    print('%s## %s len %.3f agent %s' % (ind, chore, d['root']['mLength'],
                                         [a['mAgentName'] for a in agents]))
    for a in agents:
        att = a.get('mAttachment', {})
        if att.get('mbDoAttach'):
            print(ind + '   ATTACH', json.dumps(att)[:200])
        for i in a['mResources']:
            r = ex['resources'][i]
            nm = sym(r['mResName'])
            print('%s - res %d %s prio=%s flags=0x%x len=%.3f enabled=%s agentRes=%s' % (
                ind, i, nm, r['mPriority'], r['mFlags'], r['mResLength'], r['mbEnabled'],
                r['mbIsAgentResource']))
            for (n, s, fl, ty, smp) in values(r.get('mControlAnimation')):
                kind = fl >> 24
                if n in ('Time', 'contribution', 'additive') or s == ABS or n == 'absoluteNode':
                    print('%s     ctl %s kind=%d flags=0x%x %s' % (ind, n, kind, fl, keys(smp)))
            for pr in (r.get('mResourceProperties') or {}).get('props', []):
                if (pr.get('key') or {}).get('$sym') == NAMES:
                    print('%s     prop TargetedBlockingAgentNames %s' % (
                        ind, keys(pr['value'].get('mSamples', []))))
            if not r['mbEnabled']:
                continue
            if nm and nm.endswith('.anm') and stem:
                mv = clip_movers(slice_dir, stem, nm)
                if mv is None:
                    print('%s     (no sidecar)' % ind)
                for (n, fl, smp, ln) in mv or []:
                    print('%s     CLIP MOVER %s kind=%d flags=0x%x additive=%s len=%.3f n=%d' % (
                        ind, n, fl >> 24, fl, bool(fl & 0x10000), ln, len(smp)))
                    for x in smp:
                        print('%s        %.4f[%s] %s' % (ind, x['mTime'], x['mTangentMode'], ft(x['mValue'])))
            elif nm and nm.endswith('.chore') and depth < 2:
                dump(slice_dir, nm, agent, stem, depth + 1)


def main():
    args = [a for a in sys.argv[1:] if not a.startswith('--')]
    stem = None
    if '--stem' in sys.argv:
        stem = sys.argv[sys.argv.index('--stem') + 1]
        args.remove(stem)
    dump(args[0], args[1], args[2], stem)


main()
