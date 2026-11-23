#!/usr/bin/env python3
"""chore_sum.py <chore.json> [agent substring] [--cut]: a chore's (with --cut its embedded master cut's) agents and
resources in brief: each resource's
file, priority, flags, blocks and the names of its keyed values with their first and last sample times and
values (absoluteNode, Location Info, Runtime: Visible, Time, contribution)."""
import json, sys

def name_of(v):
    n = v.get('Baseclass_AnimatedValueInterface<T>', {}).get('Baseclass_AnimationValueInterfaceBase', {}).get('mName', {})
    return n.get('name') or n.get('$sym')

def short(x):
    if isinstance(x, dict):
        if '$handle' in x: return x.get('file', x['$handle'])
        for k in ('mhAnim', 'mhChore'):
            if k in x and x[k].get('file'): return x[k]['file']
        if 'mAttachAgent' in x or 'mAttachmentAgent' in x:
            return {k: v for k, v in x.items() if k != '$type'}
    return x

def main():
    args = [a for a in sys.argv[1:] if a != '--cut']
    d = json.load(open(args[0]))
    sub = args[1].lower() if len(args) > 1 else None
    root = d['root']
    if '--cut' in sys.argv:
        root = next(r['$extra']['embedded'] for r in root['$extra']['resources'] if r['mFlags'] & 0x4000)
    ex = root['$extra']
    print(root['mName'], 'len', round(root['mLength'], 4))
    res = ex['resources']
    for a in ex['agents']:
        if sub and sub not in a['mAgentName'].lower(): continue
        print('agent', a['mAgentName'], 'res', a['mResources'])
        for i in a['mResources']:
            r = res[i]
            ca = r['mControlAnimation']
            vals = ca.get('$extra', {}).get('values', [])
            fname = r['mhObject'].get('file') or r['mResName'].get('name') or r['mResName'].get('$sym')
            blocks = [(round(b['mStartTime'], 4), round(b['mEndTime'], 4)) for b in r.get('mBlocks', [])]
            print(f'  [{i}] {fname} pri {r["mPriority"]} flags {r["mFlags"]:#x} len {round(r["mResLength"],4)} '
                  f'en {r["mbEnabled"]} agentRes {r["mbIsAgentResource"]} blocks {blocks}')
            for v in vals:
                s = v.get('mSamples', [])
                if not s: continue
                f, l = s[0], s[-1]
                print(f'      {name_of(v)} n={len(s)} first {round(f["mTime"],4)}={short(f.get("mValue"))} '
                      f'last {round(l["mTime"],4)}={short(l.get("mValue"))}')

main()
