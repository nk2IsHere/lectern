"""List S1 chores that animate "Render Toon Outline" / "Toon Outline Color" / "Override Toon Outline Color",
with the chore agent each key belongs to and the keyed values (typed-JSON chore mirror).
Usage: chore_outline_keys.py <json/chore dir>"""
import json, os, re, sys
D = sys.argv[1]
KEYS = {'Render Toon Outline', 'Toon Outline Color', 'Override Toon Outline Color'}
def walk(o, path):
    if isinstance(o, dict):
        nm = o.get('mName') if isinstance(o.get('mName'), dict) else None
        yield o, path
        for k, v in o.items(): yield from walk(v, path + [k])
    elif isinstance(o, list):
        for i, v in enumerate(o): yield from walk(v, path + [i])
for fn in sorted(os.listdir(D)):
    s = open(os.path.join(D, fn)).read()
    if not any(k in s for k in KEYS): continue
    j = json.loads(s)
    # agent names in the chore
    agents = [a.get('mAgentName') for a in (j['root'].get('$extra', {}).get('agents') or []) if isinstance(a, dict)]
    hits = []
    for o, p in walk(j, []):
        if o.get('$type', '').startswith('KeyframedValue') and isinstance(o.get('mSamples'), list):
            base = o.get('Baseclass_AnimatedValueInterface<T>', {}).get('Baseclass_AnimationValueInterfaceBase', {})
            n = (base.get('mName') or {}).get('name')
            if n in KEYS:
                hits.append((n, [x.get('mValue') for x in o['mSamples']]))
    print(fn[:-11], '| agents:', ','.join(a for a in agents if a)[:160], '|', hits[:4])
