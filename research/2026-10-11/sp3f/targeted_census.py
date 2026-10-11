#!/usr/bin/env python3
"""Census of targeted blocking (BlockingValue, GameApp.exe 0x9e5110) data over S1 chores.

For every chore resource whose control animation carries a kind-7 `absoluteNode`
(KeyframedValue<Transform>, the frame T a BlockingValue composes onto the clip's
kind-4 `absoluteNode`), count:
  - resource kind (Animation .anm / nested .chore / other), resource mFlags & 1 (movers dropped),
  - the value's flags (0x10000 additive: only then does T land in the additive slot that
    0x9e5110 reads; a non-additive T would leave the additive slot at identity),
  - its key count (more than one key makes the evaluation time matter),
  - the `Chore Resource- Targeted Blocking Agent Names` property (a0cdef2c704c1f56):
    absent / all-zero / non-zero symbol values,
  - whether T equals a key of the same agent's blocking track (flags 0x10 resource) in
    the same chore (the editor bakes T from the blocking).
Usage: targeted_census.py <dir of *.chore.json> [--examples N]
Reads the mcsm json mirror only (off-repo); prints counts and a few examples.
"""
import collections
import json
import os
import sys

ABS = 'e469742866da9111'
NAMES = 'a0cdef2c704c1f56'


def values(anim):
    if not anim or not isinstance(anim, dict):
        return []
    out = []
    for v in (anim.get('$extra') or {}).get('values', []):
        base = v.get('Baseclass_AnimatedValueInterface<T>', {}).get(
            'Baseclass_AnimationValueInterfaceBase', {})
        nm = (base.get('mName') or {}).get('$sym')
        out.append((nm, base.get('mFlags', 0), v.get('$type'), v.get('mSamples', [])))
    return out


def tkey(v):
    return tuple(round(x, 3) for x in v['mRot'] + v['mTrans'])


def main():
    root = sys.argv[1]
    nex = int(sys.argv[sys.argv.index('--examples') + 1]) if '--examples' in sys.argv else 5
    c = collections.Counter()
    ex = collections.defaultdict(list)
    for f in sorted(os.listdir(root)):
        if not f.endswith('.chore.json'):
            continue
        try:
            d = json.load(open(os.path.join(root, f)))
        except Exception:
            c['unreadable'] += 1
            continue
        c['chores'] += 1
        rx = d['root']['$extra']
        res = rx['resources']
        # blocking keys per agent
        block = collections.defaultdict(set)
        owner = {}
        for a in rx['agents']:
            for i in a['mResources']:
                owner.setdefault(i, []).append(a['mAgentName'])
        for i, r in enumerate(res):
            if r['mFlags'] & 0x10:
                for (nm, fl, ty, smp) in values(r.get('mControlAnimation')):
                    if nm == ABS and fl >> 24 == 4:
                        for s in smp:
                            for ag in owner.get(i, []):
                                block[ag.lower()].add(tkey(s['mValue']))
        for i, r in enumerate(res):
            k7 = [v for v in values(r.get('mControlAnimation')) if v[0] == ABS and v[1] >> 24 == 7]
            if not k7:
                continue
            nm = (r['mResName'] or {}).get('name') or ''
            kind = 'anm' if nm.endswith('.anm') else 'chore' if nm.endswith('.chore') else 'other:' + nm[-8:]
            for (_, fl, ty, smp) in k7:
                c['k7 values'] += 1
                c['k7 kind=' + kind] += 1
                c['k7 enabled=%s' % r['mbEnabled']] += 1
                c['k7 resource mFlags&1=%d' % (r['mFlags'] & 1)] += 1
                c['k7 flags=0x%x' % fl] += 1
                c['k7 keys=%s' % (len(smp) if len(smp) < 3 else '3+')] += 1
                if len(smp) > 1:
                    distinct = len({tkey(s['mValue']) for s in smp})
                    c['k7 multi-key distinct values=%s' % (distinct if distinct < 3 else '3+')] += 1
                    if distinct > 1 and len(ex['multikey']) < nex:
                        ex['multikey'].append('%s res %d %s keys %s' % (
                            f, i, nm, [round(s['mTime'], 3) for s in smp]))
                names = None
                for pr in (r.get('mResourceProperties') or {}).get('props', []):
                    if (pr.get('key') or {}).get('$sym') == NAMES:
                        names = [s['mValue'].get('$u64') for s in pr['value'].get('mSamples', [])]
                if names is None:
                    c['names absent'] += 1
                elif all(int(n, 16) == 0 for n in names):
                    c['names all zero'] += 1
                else:
                    c['names non-zero'] += 1
                    if len(ex['names']) < nex:
                        ex['names'].append('%s res %d %s names %s' % (f, i, nm, names))
                if smp:
                    ags = [a.lower() for a in owner.get(i, [])]
                    hit = any(tkey(s['mValue']) in block[a] for s in smp for a in ags)
                    c['T equals a blocking key of its agent=%s' % hit] += 1
                    if not hit and len(ex['noblock']) < nex:
                        ex['noblock'].append('%s res %d %s agents %s' % (f, i, nm, owner.get(i)))
    for k in sorted(c):
        print('%-55s %d' % (k, c[k]))
    for k, v in ex.items():
        print('-- examples', k)
        for line in v:
            print('  ', line)


main()
