"""Dedup'ed feature totals over the distinct events a slice uses (excluding closure-only chores).
usage: python3 -I feature_totals.py <event_features.json> <events.json>...   SP3 audio research, 2026-10-10."""
import json, sys, collections, importlib.util, os
spec = importlib.util.spec_from_file_location('ef', os.path.join(os.path.dirname(os.path.abspath(__file__)), 'event_features.py'))
feat = json.load(open(sys.argv[1]))
paths = set(r['path'] for g, v in feat.items() if not g.startswith('_') and 'closure-only' not in g for r in v['rows'])
evs = {}
for f in sys.argv[2:]:
    for e in json.load(open(f))['events']:
        if e.get('path') in paths: evs.setdefault(e['path'], e)
C = collections.Counter(); W = set(); WF = 0; streamed = set(); loopy = 0; transitions = collections.Counter()
inst_place = collections.Counter(); props = collections.Counter(); mods = collections.Counter()
def inst(i, place):
    global WF
    C['inst:' + i['kind']] += 1; inst_place[place + ':' + i['kind']] += 1
    for p in i.get('properties', []):
        for a in p.get('automation', []): props['instrument %s by %s' % (p.get('name'), a['input']['kind'])] += 1
        for m in p.get('modulators', []): mods['%s %s' % (p.get('name'), m['type'])] += 1
    if i['kind'] == 'single':
        w = i.get('waveform') or {}
        if w.get('guid') not in W: W.add(w.get('guid')); WF += w.get('frames') or 0
        if i.get('legacyLoadingMode') == 2: streamed.add(w.get('guid'))
    for e in (i.get('playlist') or {}).get('entries', []): inst(e['instrument'], 'playlist')
for p, e in evs.items():
    C['kind:' + e['kind']] += 1
    tl = e.get('timeline') or {}
    for b in tl.get('instruments', []): inst(b['instrument'], 'timelocked' if b.get('timelocked') else 'async')
    for prm in e.get('parameters', []):
        for b in prm.get('instruments', []): inst(b['instrument'], 'paramsheet')
    for t in tl.get('transitions', []): transitions[t['kind']] += 1
    if any(t['kind'] == 'loop' for t in tl.get('transitions', [])): loopy += 1
    for b in [e.get('masterTrack')] + e.get('tracks', []):
        for pp in (b or {}).get('properties', []):
            for a in pp.get('automation', []): props['bus %s by %s' % (pp.get('name'), a['input']['kind'])] += 1
print('distinct events', len(evs), dict(C))
print('instrument placements', dict(inst_place))
print('distinct waveforms', len(W), 'total frames', WF, '= %.1f s at 48k' % (WF / 48000), 'streamed waveforms', len(streamed))
print('events with loop regions', loopy, 'transitions', dict(transitions))
print('automation', dict(props)); print('modulators', dict(mods))
