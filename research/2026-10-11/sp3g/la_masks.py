"""List, for chores reachable from the given roots (nested chore resources followed), every
enabled resource whose `additive` control curve is non-zero somewhere (it masks lower-priority
additive layers, REPORT-chores §5), with its agent, priority, group include and blocks, plus
every *_lookAtsOff / *_eyes_* nested chore.
usage: python3 -I la_masks.py <slice dir> <chore>...   (reads the slice json mirror only)"""
import json, os, sys
SL = sys.argv[1]
def load(n):
    p = os.path.join(SL, 'json', 'chore', n + '.json')
    return json.load(open(p)) if os.path.exists(p) else None
def curve(r, name):
    ex = (r.get('mControlAnimation') or {}).get('$extra') or {}
    for v in ex.get('values', []):
        b = v['Baseclass_AnimatedValueInterface<T>']['Baseclass_AnimationValueInterfaceBase']['mName']
        if b.get('name') == name:
            return [(round(s['mTime'], 3), s['mValue']) for s in v.get('mSamples', [])]
    return None
def gi(r):
    m = r['mResourceGroupInclude']['$map']
    out = {}
    for k, v in m:
        out[k.get('name', k.get('$sym')) if isinstance(k, dict) else k] = v
    return out
seen = set()
def walk(name, path, depth=0):
    d = load(name)
    if d is None:
        print('  (missing %s)' % name); return
    root = d['root']; res = root['$extra']['resources']
    agents = root['$extra']['agents']
    owner = {}
    for a in agents:
        for i in a['mResources']: owner[i] = a['mAgentName']
    for i, r in enumerate(res):
        if not r['mbEnabled']: continue
        f = (r.get('mhObject') or {}).get('file') or ''
        blocks = [(round(b['mStartTime'], 2), round(b['mEndTime'], 2)) for b in r['mBlocks']]
        add = curve(r, 'additive')
        if add and any(v != 0 for _, v in add):
            print('%sMASK %-28s %-12s pri=%-4d add=%s gi=%s blocks=%s  [%s]' % ('  ' * depth, f[:60], owner.get(i), r['mPriority'], add[:3], gi(r), blocks[:3], path))
        if 'lookatsoff' in f.lower() or 'eyes_' in f.lower() or 'lookat' in f.lower():
            print('%sLOOK %-28s %-12s pri=%-4d gi=%s blocks=%s time=%s contrib=%s [%s]' % ('  ' * depth, f, owner.get(i), r['mPriority'], gi(r), blocks[:4], (curve(r, 'Time') or [])[:2], (curve(r, 'contribution') or [])[:4], path))
        if f.endswith('.chore') and (name, i) not in seen:
            seen.add((name, i))
            walk(f, path + ' > ' + f + '@' + str(blocks[:2]), depth + 1)
for c in sys.argv[2:]:
    print('=== ' + c)
    walk(c, c)
