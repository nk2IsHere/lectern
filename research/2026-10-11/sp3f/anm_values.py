#!/usr/bin/env python3
"""Print every value in an Animation JSON (mcsm json mirror): type, name, flags, and samples.
KeyframedValue<LocationInfo> samples are printed with the attach agent/node (Symbol name or hash)
and the local transform.

Usage: anm_values.py <x.anm.json> [...]
"""
import json
import sys


def sym(s):
    if isinstance(s, dict):
        return s.get('name') or s.get('$sym')
    return s


def fmt(v):
    if isinstance(v, dict) and v.get('$type') == 'LocationInfo':
        t = v['mInitialLocalTransform']
        return 'LocationInfo(agent=%r node=%s rot=%s trans=%s)' % (
            v['mAttachmentAgent'], sym(v['mAttachmentNode']),
            [round(x, 5) for x in t['mRot']], [round(x, 5) for x in t['mTrans']])
    if isinstance(v, dict) and v.get('$type') == 'Transform':
        return 'T(rot=%s trans=%s)' % ([round(x, 5) for x in v['mRot']], [round(x, 5) for x in v['mTrans']])
    return json.dumps(v)[:200]


for path in sys.argv[1:]:
    d = json.load(open(path))
    r = d['root']
    ex = r.get('$extra') or {}
    print('##', r.get('mName', {}).get('name') if isinstance(r.get('mName'), dict) else r.get('mName'),
          'len', r.get('mLength'), 'flags', r.get('mFlags'), 'types', ex.get('types'))
    for v in ex.get('values', []):
        base = v.get('Baseclass_AnimatedValueInterface<T>', {}).get('Baseclass_AnimationValueInterfaceBase', {})
        nm = sym(base.get('mName'))
        fl = base.get('mFlags')
        samples = v.get('mSamples')
        print('  %s  name=%s flags=0x%x' % (v.get('$type'), nm, fl or 0))
        if samples is None:
            keys = [k for k in v.keys() if not k.startswith('Baseclass')]
            print('     (no mSamples; keys=%s)' % keys)
            continue
        for s in samples[:8]:
            print('     t=%.4f interp=%s tan=%s %s' % (s['mTime'], s.get('mbInterpolateToNextKey'),
                                                  s.get('mTangentMode'), fmt(s['mValue'])))
        if len(samples) > 8:
            print('     ... %d samples, last t=%.4f %s' % (len(samples), samples[-1]['mTime'],
                                                         fmt(samples[-1]['mValue'])))
