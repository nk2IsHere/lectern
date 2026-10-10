"""Feature census of the FMOD events a slice triggers (SP3 audio research, 2026-10-10).

usage: python3 -I event_features.py <sound_census.json> <out.json> <events.json>... [--model <Master model.json>]
                                     [--ambience <event path>]...   (events decoded from .ambience files)

Groups the census's event references by trigger kind, finds each event in the given resolved
bank event files (the slice's audio/banks/*/events.json plus any extra banks resolved with
resolve_bank.dart), walks nested events, and counts the event-player features they need.
Game-derived output; keep <out.json> off-repo.
"""
import json, sys, collections, re

args = sys.argv[1:]
model_path = None
if '--model' in args:
    i = args.index('--model'); model_path = args[i + 1]; del args[i:i + 2]
ambience = []
while '--ambience' in args:
    i = args.index('--ambience'); ambience.append(args[i + 1]); del args[i:i + 2]
CENSUS, OUT, *EVFILES = args

events_by_path, events_by_guid, bank_of = {}, {}, {}
for f in EVFILES:
    bank = f.split('/')[-2] if f.endswith('/events.json') else f.split('/')[-1].replace('.events.json', '')
    for e in json.load(open(f))['events']:
        events_by_guid.setdefault(e['guid'], e)
        if e.get('path'):
            events_by_path.setdefault(e['path'], e)
            bank_of.setdefault(e['path'], bank)

cen = json.load(open(CENSUS))
PERF = re.compile(r'chore/env_forestTreehouse_')


def kind_of(r):
    s = r['source']
    if s == 'SoundEventData':
        return 'chore one-shot (scene chores)' if PERF.match(r['file']) else 'chore one-shot (closure-only chores)'
    if s == 'SoundEventSnapshotData':
        return 'chore snapshot'
    k = r.get('key') or ''
    if k.startswith('Footsteps2'):
        return 'footsteps'
    if k.startswith('Sound Music'):
        return 'music'
    if k.startswith('Sound Event Emitter'):
        return 'emitter'
    if k.startswith('Sound Reverb'):
        return 'reverb snapshot'
    if k.startswith('Sound Snapshot') or k.startswith('Audio Reverb'):
        return 'mix snapshot'
    if k.startswith('Voice Speaker'):
        return 'voice'
    return 'other:' + k


groups = collections.defaultdict(set)
for r in cen['rows']:
    if r.get('event') and not str(r['event']).startswith('UNRESOLVED'):
        groups[kind_of(r)].add(r['event'])
# events named by .ambience definitions (decoded separately; not walked by the census)
for a in ambience:
    groups['ambience'].add(a)

feat_by_event = {}


def inst_walk(inst, f, placement, depth=0):
    k = inst['kind']
    f['instruments'][k] += 1
    f['placements'][placement + ':' + k] += 1
    if inst.get('loopCount', 0) != 0:
        f['flags']['instrument loopCount=%d' % inst['loopCount']] += 1
    if inst.get('flags', 0):
        f['flags']['instrument flags=%d' % inst['flags']] += 1
    if inst.get('triggerChancePercent', 100.0) != 100.0:
        f['flags']['trigger chance <100%'] += 1
    if inst.get('triggerDelayMin', 0) or inst.get('triggerDelayMax', 0):
        f['flags']['trigger delay'] += 1
    q = inst.get('quantization') or {}
    if q.get('unit'):
        f['flags']['instrument quantization unit=%s' % q['unit']] += 1
    if inst.get('volume', 0.0) != 0.0:
        f['flags']['instrument volume != 0 dB'] += 1
    if inst.get('pitch', 0.0) != 0.0:
        f['flags']['instrument pitch != 0'] += 1
    if inst.get('offset3dDistance', 0.0):
        f['flags']['3D offset distance'] += 1
    if inst.get('initialSeekPosition', 0.0):
        f['flags']['initial seek'] += 1
    if inst.get('maxPolyphony', 2147483647) != 2147483647:
        f['flags']['instrument max polyphony'] += 1
    if inst.get('controlParameter') not in (None, '00000000-0000-0000-0000-000000000000'):
        f['flags']['instrument control parameter'] += 1
    if inst.get('fades'):
        f['flags']['instrument fade curves'] += 1
    for p in inst.get('properties', []):
        props(p, f, 'instrument')
    if k == 'single':
        w = inst.get('waveform') or {}
        if inst.get('legacyLoadingMode') == 2:
            f['flags']['streamed waveform'] += 1
        f['waveforms'].add((w.get('guid'), w.get('frames'), w.get('channels')))
    if k in ('multi', 'scatterer'):
        pl = inst['playlist']
        f['flags']['%s playMode=%s selectionMode=%s' % (k, pl['playMode'], pl['selectionMode'])] += 1
        ws = set(e['weight'] for e in pl['entries'])
        if ws != {1.0}:
            f['flags']['playlist non-unit weights'] += 1
        for e in pl['entries']:
            inst_walk(e['instrument'], f, 'playlist', depth + 1)
    if k == 'scatterer':
        f['flags']['scatterer'] += 1
    if k == 'event':
        if inst.get('parameterStubs'):
            f['flags']['nested event parameter stubs'] += 1
        ne = inst.get('event')
        if isinstance(ne, dict):
            f['nested'].add(ne.get('path') or ne.get('guid'))
            event_walk(ne, f, nested=True)
    if k == 'programmer':
        f['flags']['programmer instrument'] += 1


def props(p, f, owner):
    name = p.get('name') or ('stub' if p.get('mapping') is None and p.get('type') == 0 else 'idx%s' % p.get('index'))
    for a in p.get('automation', []):
        f['automation']['%s %s by %s' % (owner, name, a['input']['kind'])] += 1
        shapes = set(round(c['shape'], 3) for c in a['curve'])
        if shapes - {0.0}:
            f['flags']['curved automation segments'] += 1
    for m in p.get('modulators', []):
        f['modulators']['%s %s %s' % (owner, name, m['type'])] += 1


def bus(b, f, what):
    if not b:
        return
    if b.get('volume', 0.0) != 0.0:
        f['flags']['%s volume != 0' % what] += 1
    if b.get('pitch', 0.0) != 0.0:
        f['flags']['%s pitch != 0' % what] += 1
    for x in b.get('effects', []):
        if x['kind'] == 'builtin':
            f['effects']['%s dsp %s' % (what, x['dspType'])] += 1
        elif x['kind'] == 'send':
            f['effects']['%s send -> %s' % (what, x.get('returnPath'))] += 1
        else:
            f['effects']['%s %s %s' % (what, x['kind'], x.get('plugin') or x.get('name'))] += 1
    for p in b.get('properties', []):
        props(p, f, what)


def event_walk(e, f, nested=False):
    f['kinds'][e['kind']] += 1
    if e.get('inputBus'):
        f['buses'].add(e['inputBus'].get('outputPath'))
        bus(e['inputBus'], f, 'input bus')
    bus(e.get('masterTrack'), f, 'master track')
    for t in e.get('tracks', []):
        bus(t, f, 'track')
    if e.get('maxPolyphony', 2147483647) != 2147483647:
        f['flags']['event max polyphony'] += 1
    f['flags']['scheduling mode %s' % e.get('schedulingMode')] += 1
    if e.get('dopplerScale'):
        f['flags']['doppler'] += 1
    for u in e.get('userProperties', []):
        f['flags']['user property %s' % (u.get('name') if isinstance(u, dict) else u[0])] += 1
    for p in e.get('properties', []):
        props(p, f, 'event')
    for p in e.get('parameters', []):
        f['parameters']['%s (type %s, %s..%s)' % (p['name'], p['type'], p['minimum'], p['maximum'])] += 1
        for b in p.get('instruments', []):
            inst_walk(b['instrument'], f, 'parameter sheet')
    tl = e.get('timeline') or {}
    for b in tl.get('instruments', []):
        inst_walk(b['instrument'], f, 'timelocked' if b.get('timelocked') else 'async')
    for t in tl.get('transitions', []):
        f['transitions'][t['kind']] += 1
        if t.get('condition') and t['condition'].get('parameter') not in (None, '00000000-0000-0000-0000-000000000000'):
            f['flags']['transition condition'] += 1
        if (t.get('quantization') or {}).get('unit'):
            f['flags']['transition quantization unit=%s' % t['quantization']['unit']] += 1
        if t.get('chancePercent', 100.0) != 100.0:
            f['flags']['transition chance'] += 1
    if tl.get('markers'):
        f['flags']['named markers'] += 1
    if tl.get('tempoMarkers'):
        f['flags']['tempo markers'] += 1
    if tl.get('legacyU32s'):
        f['flags']['legacy u32 (sustain?)'] += 1


def new_f():
    return {k: collections.Counter() for k in ('kinds', 'instruments', 'placements', 'flags', 'automation',
                                               'modulators', 'effects', 'parameters', 'transitions')} | {
        'waveforms': set(), 'nested': set(), 'buses': set()}


report = {}
total = new_f()
missing = []
for g, paths in sorted(groups.items()):
    gf = new_f()
    rows = []
    for p in sorted(paths):
        e = events_by_path.get(p)
        if e is None:
            missing.append((g, p)); continue
        f = new_f()
        event_walk(e, f)
        for F in (gf, total):
            for k, v in f.items():
                if isinstance(v, set):
                    F[k] |= v
                else:
                    F[k].update(v)
        rows.append({'path': p, 'bank': bank_of.get(p), 'status': e.get('status'),
                     'instruments': dict(f['instruments']), 'transitions': dict(f['transitions']),
                     'params': list(f['parameters']), 'flags': dict(f['flags'])})
    report[g] = {'events': len(paths), 'found': len(rows), 'rows': rows,
                 'features': {k: (sorted(map(str, v)) if isinstance(v, set) and k != 'waveforms' else
                                  (len(v) if k == 'waveforms' else dict(v))) for k, v in gf.items()}}

# snapshots: what they target (Master Bank model)
snap = collections.Counter()
if model_path:
    m = json.load(open(model_path))
    guid_kind = {}
    def idx(o, parent=None):
        if isinstance(o, dict):
            if 'chunk' in o and isinstance(o.get('record'), dict) and 'guid' in o['record']:
                guid_kind[o['record']['guid']] = (o['chunk'], o['record'])
            for v in o.values(): idx(v)
        elif isinstance(o, list):
            for v in o: idx(v)
    idx(m['tree'])
    snaps = {e['path']: e for g in ('mix snapshot', 'reverb snapshot', 'chore snapshot') for e in
             [events_by_path.get(p) for p in groups.get(g, ())] if e}
    for path, e in snaps.items():
        # find SNAB via the EVTB snapshot GUID is not in events.json; match by priority-free search
        pass
    for g, (ck, rec) in guid_kind.items():
        if ck == 'SNAB':
            for en in rec['entries']:
                tk = guid_kind.get(en['target'], ('?', {}))
                kind = tk[0]
                extra = ''
                if kind == 'BEFB':
                    extra = ' dsp %s' % tk[1].get('dspType')
                snap['%s%s prop %s' % (kind, extra, 'effect param' if en['propertyIndex'] >= 1000 else en['propertyIndex'])] += 1
report['_snapshotEntryTargets_allMasterBank'] = dict(snap.most_common())
report['_total'] = {k: (sorted(map(str, v)) if isinstance(v, set) and k != 'waveforms' else
                        (len(v) if k == 'waveforms' else dict(v))) for k, v in total.items()}
report['_missing'] = missing
json.dump(report, open(OUT, 'w'), indent=1, default=str)

for g in sorted(groups):
    r = report[g]
    print('== %s: %d events (%d found)' % (g, r['events'], r['found']))
    for k in ('instruments', 'placements', 'transitions', 'modulators', 'automation', 'effects', 'flags', 'parameters'):
        if r['features'][k]:
            print('   %s: %s' % (k, r['features'][k]))
    print('   nested:', r['features']['nested'], ' waveforms:', r['features']['waveforms'])
    print('   buses:', r['features']['buses'])
print('missing:', missing)
print('snapshot targets:', report['_snapshotEntryTargets_allMasterBank'])
