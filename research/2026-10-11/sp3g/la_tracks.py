"""Print every absoluteNode/contribution key of agent-resource (blocking) tracks on obj_lookAt*
chore agents in the given chores (and nested chores reached through those agents' chore
resources), with tangent modes. usage: python3 -I la_tracks.py <slice dir> <chore>...
Reads the slice json mirror only."""
import json, math, os, sys
SL = sys.argv[1]
def load(n):
    p = os.path.join(SL, 'json', 'chore', n + '.json')
    return json.load(open(p)) if os.path.exists(p) else None
def vals(r):
    ex = (r.get('mControlAnimation') or {}).get('$extra') or {}
    out = {}
    for v in ex.get('values', []):
        b = v['Baseclass_AnimatedValueInterface<T>']['Baseclass_AnimationValueInterfaceBase']
        out[b['mName'].get('name') or b['mName'].get('$sym')] = (v.get('mSamples', []), b.get('mFlags'))
    return out
def fmt(v):
    if isinstance(v, dict) and 'mTrans' in v:
        q, t = v['mRot'], v['mTrans']
        yaw = math.degrees(2 * math.atan2(q[1], q[3]))
        return '(%.4f,%.4f,%.4f)%s' % (*t, '' if abs(yaw) < 0.01 and abs(q[0]) < 1e-4 and abs(q[2]) < 1e-4 else ' q=(%.3f,%.3f,%.3f,%.3f)' % tuple(q))
    return json.dumps(v)
def walk(name, agent_filter, path, depth=0):
    d = load(name)
    if d is None: print('  missing', name); return
    root = d['root']; res = root['$extra']['resources']
    for a in root['$extra']['agents']:
        an = a['mAgentName']
        if not an.lower().startswith(agent_filter): continue
        for i in a['mResources']:
            r = res[i]
            if not r['mbEnabled']: continue
            blocks = [(round(b['mStartTime'], 3), round(b['mEndTime'], 3)) for b in r['mBlocks']]
            f = (r.get('mhObject') or {}).get('file') or ''
            v = vals(r)
            if r['mbIsAgentResource']:
                for k in ('absoluteNode',):
                    if k in v:
                        s, fl = v[k]
                        print('%s%s %s res%d pri=%d flags=%#x len=%.3f [%s]' % ('  ' * depth, an, k, i, r['mPriority'], fl or 0, r['mResLength'], path))
                        for x in s:
                            print('%s    t=%8.3f mode=%d %s' % ('  ' * depth, x['mTime'], x['mTangentMode'], fmt(x['mValue'])))
                if 'contribution' in v:
                    print('%s    contribution %s' % ('  ' * depth, [(round(x['mTime'], 3), round(x['mValue'], 3), x['mTangentMode']) for x in v['contribution'][0]]))
            elif f.endswith('.chore'):
                print('%s%s nested %s res%d pri=%d blocks=%s Time=%s contrib=%s [%s]' % ('  ' * depth, an, f, i, r['mPriority'], blocks,
                      [(round(x['mTime'], 3), round(x['mValue'], 3)) for x in v.get('Time', ([], 0))[0]][:4],
                      [(round(x['mTime'], 3), round(x['mValue'], 3)) for x in v.get('contribution', ([], 0))[0]][:6], path))
                walk(f, an.lower(), path + ' > ' + f, depth + 1)
for c in sys.argv[2:]:
    print('=== ' + c)
    walk(c, 'obj_lookat', c)
