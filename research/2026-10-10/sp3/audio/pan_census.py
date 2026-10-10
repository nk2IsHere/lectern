"""Count distinct PMEF parameter vectors per DSP type over the slice's used events, and any
controllers (automation) whose owner is a DSP of those events. SP3 audio research, 2026-10-10.
usage: python3 -I pan_census.py <event_features.json> <bankdir-or-file>...   (pairs model/events found per bank)"""
import json, sys, struct, collections, glob, os
feat = json.load(open(sys.argv[1]))
used = set(r['path'] for g, v in feat.items() if not g.startswith('_') for r in v['rows'])
pm, ctrl_owner, dsp_of = {}, collections.Counter(), {}
evs = {}
def walk(o):
    if isinstance(o, dict):
        if 'list' in o:
            kids = o.get('children', [])
            head = next((k for k in kids if isinstance(k, dict) and isinstance(k.get('record'), dict) and 'guid' in k['record']), None)
            for k in kids:
                if isinstance(k, dict) and k.get('chunk') == 'PMEF' and head:
                    pm[head['record']['guid']] = tuple((round(p['value'], 3) if p['type'] != 1 else struct.unpack('<i', struct.pack('<f', p['value']))[0]) if 'value' in p else 'data' for p in k['record']['parameters'])
            for k in kids: walk(k)
            return
        if o.get('chunk') == 'CTRL':
            r = o['record']; ctrl_owner[(r['propertyOwner'], r['propertyIndex'])] += 1
        if o.get('chunk') == 'BEFB':
            dsp_of[o['record']['guid']] = o['record']['dspType']
    elif isinstance(o, list):
        for v in o: walk(v)
for src in sys.argv[2:]:
    if os.path.isdir(src):
        m = json.load(open(os.path.join(src, 'model.json'))); e = json.load(open(os.path.join(src, 'events.json')))
    else:
        d = json.load(open(src)); m = d['model']; e = d
    walk(m['tree'])
    for ev in e['events']:
        if ev.get('path') in used: evs.setdefault(ev['path'], ev)
vec = collections.Counter(); autos = collections.Counter()
for p, ev in evs.items():
    for b in [ev.get('masterTrack')] + ev.get('tracks', []) + [ev.get('inputBus')]:
        for x in (b or {}).get('effects', []):
            if x['kind'] == 'builtin':
                vec[(x['dspType'], pm.get(x['guid']))] += 1
                for (o, i), n in ctrl_owner.items():
                    if o == x['guid']: autos[(x['dspType'], i)] += n
print('events', len(evs))
for k, v in vec.most_common(): print(v, k)
print('automated DSP props (dsp, propIndex):', dict(autos))
