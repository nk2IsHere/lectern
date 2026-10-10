"""Census of every sound trigger in a converted slice (SP3 audio research, 2026-10-10).

usage: python3 -I sound_census.py <slice dir> <names.txt> <out.json>

<names.txt> is a newline list of candidate strings (exe strings + Lua constants) used to
name crc64 symbols. Walks json/{scene,prop,chore,dlog,landb}, finds:
  - SoundEventName<N> values (static props, footstep banks, keyframed property tracks)
  - chore SoundEventData / SoundEventSnapshotData / LanguageRes resources (+ blocks, controls)
  - agent property tracks whose names look audio-related
and resolves event symbols through audio/event_symbols.json. Writes a JSON census; prints a summary.
Reads only the converted slice; writes only <out.json> (keep it off-repo: it is game-derived).
"""
import json, os, sys, glob, collections, re
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from crc64 import crc64

SLICE, NAMES, OUT = sys.argv[1], sys.argv[2], sys.argv[3]

TYPES = {
    '774cfa08ca715d06': 'Animation', '72b05ee52ab65857': 'Chore', '3be17704e64cebda': 'LanguageRes',
    '809da55341ab9e70': 'SoundEventData', 'bc6b9f28cc33a947': 'Procedural_LookAt',
    'f9f4a9c47b852d14': 'SoundEventSnapshotData',
}

names = {}
for line in open(NAMES, encoding='utf-8', errors='ignore'):
    s = line.rstrip('\n')
    if 0 < len(s) < 200:
        names['%016x' % crc64(s)] = s
man = json.load(open(os.path.join(SLICE, 'manifest.json')))
for a in man['agents']:
    names['%016x' % crc64(a['name'])] = a['name']
evsym = json.load(open(os.path.join(SLICE, 'audio/event_symbols.json')))


def nm(sym):
    if sym is None:
        return None
    if isinstance(sym, dict):
        if sym.get('name'):
            return sym['name']
        sym = sym.get('$sym') or sym.get('$handle')
    return names.get(sym, sym)


def ev(sym):
    if sym in (None, '0000000000000000'):
        return None
    return evsym.get(sym, 'UNRESOLVED:' + sym)


rows = []          # one row per trigger occurrence


def add(**kw):
    rows.append(kw)


def walk(o, ctx):
    """Generic walk for SoundEventName values with key context."""
    if isinstance(o, dict):
        t = o.get('$type', '')
        if t.startswith('SoundEventName<'):
            g = o['Baseclass_SoundEventNameBase']['mEventGuid']['$sym']
            add(source='static', file=ctx['file'], where=ctx.get('where'), key=ctx.get('key'), type=t,
                sym=g, event=ev(g))
            return
        if t.startswith('KeyframedValue<SoundEventName<'):
            b = o['Baseclass_AnimatedValueInterface<T>']['Baseclass_AnimationValueInterfaceBase']
            for s in o.get('mSamples', []):
                g = s['mValue']['Baseclass_SoundEventNameBase']['mEventGuid']['$sym']
                add(source='track', file=ctx['file'], where=ctx.get('where'), key=nm(b['mName']), type=t,
                    time=s['mTime'], sym=g, event=ev(g))
            return
        if 'type' in o and 'key' in o and 'value' in o:   # PropertySet entry
            c2 = dict(ctx, key=nm(o['key']))
            walk(o['value'], c2)
            return
        for k, v in o.items():
            walk(v, ctx)
    elif isinstance(o, list):
        for v in o:
            walk(v, ctx)


def control_values(anim):
    ex = (anim or {}).get('$extra') or {}
    out = []
    for v in ex.get('values', []):
        b = v.get('Baseclass_AnimatedValueInterface<T>', {}).get('Baseclass_AnimationValueInterfaceBase', {})
        samples = []
        for s in v.get('mSamples', []):
            val = s['mValue']
            samples.append((s['mTime'], val))
        out.append({'type': v.get('$type'), 'name': nm(b.get('mName')), 'samples': samples})
    return out


AUDIO_RX = re.compile(r'sound|music|ambience|reverb|snapshot|voice|speaker|audio|footstep|volume', re.I)
agent_tracks = collections.Counter()
langres = []


def chore_resources(chore, file, path):
    ex = chore.get('$extra', {})
    res = ex.get('resources', [])
    agents = ex.get('agents', [])
    owner = {}
    for a in agents:
        for i in a.get('mResources', []):
            owner.setdefault(i, []).append(a.get('mAgentName'))
    for i, r in enumerate(res):
        h = r.get('mhObject') or {}
        t = TYPES.get(h.get('typeCrc'))
        where = '%s#%s' % (path, i)
        blocks = [(b['mStartTime'], b['mEndTime'], b['mbLoopingBlock'], b['mScale']) for b in r.get('mBlocks', [])]
        if t in ('SoundEventData', 'SoundEventSnapshotData'):
            g = r['mResName']['$sym']
            add(source=t, file=file, where=where, agents=owner.get(i, []), blocks=blocks, sym=g, event=ev(g),
                enabled=r['mbEnabled'], controls=[c['name'] for c in control_values(r.get('mControlAnimation'))])
        elif t == 'LanguageRes':
            langres.append({'file': file, 'where': where, 'sym': r['mResName']['$sym'], 'flags': r['mFlags'],
                            'agents': owner.get(i, []), 'blocks': blocks, 'resLength': r['mResLength'],
                            'enabled': r['mbEnabled'],
                            'controls': [(c['name'], c['samples']) for c in control_values(r.get('mControlAnimation'))]})
        if r.get('mbIsAgentResource'):
            agent = nm(r['mResName'])
            for c in control_values(r.get('mControlAnimation')):
                if c['name'] and AUDIO_RX.search(str(c['name'])):
                    agent_tracks[(c['name'], c['type'])] += 1
                    add(source='agentTrack', file=file, where=where, agent=agent, key=c['name'], type=c['type'],
                        samples=c['samples'] if 'SoundEventName' not in c['type'] else None)
        # embedded chore: recurse
        emb = (r.get('$extra') or {}).get('embedded')
        if r.get('mbEmbedded') and isinstance(emb, dict) and emb.get('$type') == 'Chore':
            chore_resources(emb, file, where + '/' + str(emb.get('mName')))


for f in sorted(glob.glob(os.path.join(SLICE, 'json/*/*.json'))):
    d = json.load(open(f))
    rel = os.path.relpath(f, os.path.join(SLICE, 'json'))
    walk(d, {'file': rel})
    root = d.get('root', {})
    if root.get('$type') == 'Chore':
        chore_resources(root, rel, root.get('mName'))

json.dump({'rows': rows, 'langres': langres,
           'agentTracks': [[k[0], k[1], v] for k, v in agent_tracks.most_common()]},
          open(OUT, 'w'), indent=1, default=str)

# ---- summary ----
by = collections.Counter(r['source'] for r in rows)
print('rows by source:', dict(by))
print('agent audio tracks:', agent_tracks.most_common())
evs = collections.Counter(r['event'] for r in rows if r.get('event'))
print('distinct events:', len(evs))
unres = [r for r in rows if str(r.get('event', '')).startswith('UNRESOLVED')]
print('unresolved:', [(r['file'], r.get('key'), r['sym']) for r in unres])
print('langres resources:', len(langres))
