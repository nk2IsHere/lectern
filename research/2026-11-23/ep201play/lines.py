"""lines.py <slice> <dialog substring>: the branch table's choices of matching dialogs with each option's text."""
import json, sys, glob, os
sl = sys.argv[1]; sub = sys.argv[2]
text = {}
def walk(o):
    if isinstance(o, dict):
        if 'mResName' in o or 'mLocalData' in o or 'mText' in o or 'mLocalizeInfo' in o:
            pass
        for v in o.values(): walk(v)
    elif isinstance(o, list):
        if len(o) == 2 and isinstance(o[0], int) and isinstance(o[1], dict) and o[1].get('$type') == 'LanguageRes':
            r = o[1]
            t = json.dumps(r)
            # find text strings
            loc = r.get('mResolvedLocalData') or {}
            text[o[0]] = loc.get('mText', '')
        for v in o: walk(v)
for f in glob.glob(os.path.join(sl, 'json/landb/*.landb.json')):
    walk(json.load(open(f)))
t = json.load(open(os.path.join(sl, '../../branches', os.path.basename(sl.rstrip('/')) + '.json')))
for c in t['choices']:
    if sub not in c['dialog']: continue
    print(c['dialog'], c['node'])
    for o in c['options']:
        print('  ', o['index'], o['lineId'], text.get(o['lineId']), 'sets', [(s['key'], s['value']) for s in o['sets']], 'req', [(s['key'], s['value'], s.get('negate')) for s in o.get('requires', [])], o.get('then'))
