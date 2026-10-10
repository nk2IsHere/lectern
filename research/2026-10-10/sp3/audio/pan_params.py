"""Print every Pan (dsp 27) / lowpass (3) / 3-EQ (28) effect's PMEF values for events matching a substring.
usage: python3 -I pan_params.py <model.json or resolve_bank output> <events.json or same> <substr>...
SP3 audio research, 2026-10-10. Prints only."""
import json, sys, struct
m = json.load(open(sys.argv[1])); m = m.get('model', m)
evs = json.load(open(sys.argv[2]))['events']
pm = {}
def walk(o):
    if isinstance(o, dict):
        if 'list' in o:
            kids = o.get('children', [])
            head = next((k for k in kids if isinstance(k, dict) and isinstance(k.get('record'), dict) and 'guid' in k['record']), None)
            for k in kids:
                if isinstance(k, dict) and k.get('chunk') == 'PMEF' and head:
                    pm[head['record']['guid']] = [(p['value'] if p['type'] != 1 else struct.unpack('<i', struct.pack('<f', p['value']))[0])
                                                  if 'value' in p else ('data:%d' % len(p.get('data', ''))) for p in k['record']['parameters']]
            for k in kids: walk(k)
    elif isinstance(o, list):
        for v in o: walk(v)
walk(m['tree'])
for e in evs:
    p = e.get('path') or ''
    if any(s in p for s in sys.argv[3:]):
        for name, b in [('master', e.get('masterTrack'))] + [('track', t) for t in e.get('tracks', [])]:
            for x in (b or {}).get('effects', []):
                if x.get('dspType') in (27, 3, 28):
                    v = pm.get(x['guid'])
                    print(p.split('/')[-1][:40], name, 'dsp', x['dspType'], [round(a, 3) if isinstance(a, float) else a for a in (v or [])])
