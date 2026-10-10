"""Summarize a converted chore JSON (mcsm json mirror): resources, blocks, agent property tracks.

usage: python3 -I chore_summary.py <chore.json> [...]
Reads only the slice's JSON; prints a compact outline. No game data is stored here.
"""
import json, sys

TYPES = {
    '774cfa08ca715d06': 'Animation', '72b05ee52ab65857': 'Chore', '3be17704e64cebda': 'LanguageRes',
    '809da55341ab9e70': 'SoundEventData', 'bc6b9f28cc33a947': 'Procedural_LookAt',
    'f9f4a9c47b852d14': 'SoundEventSnapshotData',
}

def symname(s):
    if not s: return None
    return s.get('name') or s.get('file') or s.get('$sym') or s.get('$handle')

def values(anim):
    ex = (anim or {}).get('$extra') or {}
    out = []
    for v in ex.get('values', []):
        b = v.get('Baseclass_AnimatedValueInterface<T>', {}).get('Baseclass_AnimationValueInterfaceBase', {})
        out.append((v.get('$type'), symname(b.get('mName')), [(round(s['mTime'], 3), s['mValue']) for s in v.get('mSamples', [])]))
    return out

def summarize(path, show_samples=6):
    d = json.load(open(path))
    r = d['root']
    ex = r.get('$extra', {})
    print('== %s  len=%.3f  res=%d agents=%d' % (r['mName'], r['mLength'], r['mNumResources'], r['mNumAgents']))
    for i, res in enumerate(ex.get('resources', [])):
        h = res.get('mhObject') or {}
        t = TYPES.get(h.get('typeCrc'), h.get('typeCrc'))
        blocks = [(round(b['mStartTime'], 3), round(b['mEndTime'], 3), b['mbLoopingBlock'], b['mScale']) for b in res.get('mBlocks', [])]
        print(' [%d] %s type=%s flags=%s agentRes=%s emb=%s en=%s prio=%s len=%.3f blocks=%s grp=%s' % (
            i, symname(res['mResName']), t, res['mFlags'], res['mbIsAgentResource'], res['mbEmbedded'], res['mbEnabled'],
            res['mPriority'], res['mResLength'], blocks, res.get('mResourceGroupInclude', {}).get('$map')))
        for (vt, nm, samples) in values(res.get('mControlAnimation')):
            ss = samples if len(samples) <= show_samples else samples[:show_samples] + ['...%d' % len(samples)]
            print('      %s %s %s' % (vt, nm, ss))
    for a in ex.get('agents', []):
        print(' agent %s res=%s' % (a.get('mAgentName'), a.get('mResources')))

if __name__ == '__main__':
    for p in sys.argv[1:]:
        summarize(p)
