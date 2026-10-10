"""Summarize the Master Bank mixer (named buses, routing, effects, VCAs, snapshot targets).
usage: python3 -I mixer_summary.py <Master Bank model.json> <slice audio/events.json (guid->path)>
SP3 audio research, 2026-10-10. Prints only."""
import json, sys, collections
m = json.load(open(sys.argv[1])); paths = json.load(open(sys.argv[2]))
items = []   # (list name, {chunk: record}, children lists)
def walk(o):
    if isinstance(o, dict):
        if 'list' in o:
            kids = o.get('children', [])
            recs = {k['chunk']: k.get('record') for k in kids if isinstance(k, dict) and 'chunk' in k}
            props = [k for k in kids if isinstance(k, dict) and k.get('list') == 'PRPS']
            items.append((o['list'], recs, props))
            for k in kids: walk(k)
    elif isinstance(o, list):
        for v in o: walk(v)
walk(m['tree'])
eff = {}
for name, recs, _ in items:
    if name == 'BEFF': eff[recs['BEFB']['guid']] = 'dsp%d' % recs['BEFB']['dspType']
    if name == 'SEFF': eff[recs['SEFB']['guid']] = 'send->%s' % paths.get(recs['SEFB'].get('returnBus') or recs['SEFB'].get('return'), '?')
    if name == 'PEFF': eff[recs['PEFB']['guid']] = 'plugin:%s' % recs['PEFB'].get('plugin')
for name, recs, _ in items:
    if name in ('GBUS', 'RBUS', 'MBUS'):
        hdr = recs.get('GBSB') or recs.get('RBSB') or recs.get('MBSB')
        g = hdr['guid']; p = paths.get(g)
        if not p: continue
        bus = recs.get('BUS ') or recs.get('BUS') or {}
        out = (hdr.get('routable') or hdr.get('output') or {})
        out = out.get('output') if isinstance(out, dict) else out
        fx = [eff.get(x, x[:8]) for x in (bus.get('preFaderEffects', []) + bus.get('postFaderEffects', []))] if bus else []
        ms = bus.get('mixerStrip') or {}
        print('%-4s %-45s -> %-30s vol %s fx %s' % (name, p, paths.get(out, out), ms.get('volume'), fx))
for name, recs, _ in items:
    if name == 'VCA ' or 'VCA ' in recs:
        print('VCA', recs)
