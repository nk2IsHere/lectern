"""List what each event parameter drives (CTRL routes) from a bank's lossless model.json.

usage: python3 -I param_routes.py <model.json> <events.json> <event path substring>...

For every matching event: each parameter -> controllers (CTRL with that PRMB as input) ->
owner record kind (BEFB dsp N / SEFB / GBSB / MBSB / instrument / EVIT stub) + property index
+ curve points (CURV shares the CTRL guid), plus the effect's PMEF default parameter values.
SP3 audio research, 2026-10-10. Prints only; game-derived output stays in the terminal/off-repo.
"""
import json, sys, struct

model = json.load(open(sys.argv[1]))
events = json.load(open(sys.argv[2]))['events']
pats = sys.argv[3:]

rec = {}        # guid -> (chunk id, record, parent item list name)
ctrls, curves = [], {}
pmef = {}       # effect guid -> PMEF params


def walk(o, parent=None):
    if isinstance(o, dict):
        if 'list' in o:
            kids = o.get('children', [])
            # an item list like BEFF holds BEFB + PMEF + PRPS: pair PMEF with the header guid
            head = next((k for k in kids if isinstance(k, dict) and k.get('chunk') and isinstance(k.get('record'), dict)
                         and 'guid' in k['record']), None)
            for k in kids:
                if isinstance(k, dict) and k.get('chunk') == 'PMEF' and head:
                    pmef[head['record']['guid']] = k['record']
            for k in kids:
                walk(k, o['list'])
            return
        if 'chunk' in o:
            r = o.get('record')
            if isinstance(r, dict):
                if o['chunk'] == 'CTRL':
                    ctrls.append(r)
                elif o['chunk'] == 'CURV':
                    curves[r.get('guid')] = r
                elif 'guid' in r:
                    rec.setdefault(r['guid'], (o['chunk'], r, parent))
            return
    elif isinstance(o, list):
        for v in o:
            walk(v, parent)


walk(model['tree'])


def owner_desc(g):
    ck, r, parent = rec.get(g, ('?', {}, None))
    if ck == 'BEFB':
        return 'BEFB dsp %s' % r.get('dspType')
    return ck


for e in events:
    p = e.get('path') or ''
    if not any(s in p for s in pats):
        continue
    print('==', p)
    for prm in e['parameters']:
        hits = [c for c in ctrls if c.get('input') == prm['guid']]
        for c in hits:
            cv = curves.get(c['guid'], {})
            pts = [(round(struct.unpack('<f', struct.pack('<I', q['xBits']))[0], 4), round(q['y'], 4), q['shape'])
                   for q in cv.get('points', [])]
            print('  %-16s -> %-14s prop %-5s curve %s' % (prm['name'], owner_desc(c.get('propertyOwner') or c.get('property_owner')),
                                                       c.get('propertyIndex', c.get('property_index')), json.dumps(pts)[:220]))
    for b in [e.get('masterTrack')] + e.get('tracks', []):
        for x in (b or {}).get('effects', []):
            if x['guid'] in pmef:
                print('  effect %s dsp %s defaults %s' % (x['guid'][:8], x.get('dspType'), json.dumps(pmef[x['guid']])[:300]))
