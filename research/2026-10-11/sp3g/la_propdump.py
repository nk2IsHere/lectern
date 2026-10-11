"""Dump a prop JSON (slice json/prop) with symbol names resolved via symname's table.
usage: python3 -I propdump.py <prop.json>... [--grep <regex>]"""
import json, re, sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import la_symname as symname
T = symname.table()
def nm(k):
    return k.get('name') or T.get(k['$sym'], k['$sym'])
def short(v, n=400):
    s = json.dumps(v)
    s = re.sub(r'\{"\$sym": "([0-9a-f]{16})"\}', lambda m: '#' + T.get(m.group(1), m.group(1)), s)
    return s[:n]
def dump(r, ind='  '):
    print(ind + 'parents', [p.get('file') for p in r.get('parents', [])])
    for p in r['props']:
        if p['type'] == 'PropertySet':
            print(ind + f"{p['type']} | {nm(p['key'])} =")
            dump(p['value'], ind + '    ')
        else:
            print(ind + f"{p['type']} | {nm(p['key'])} = {short(p['value'])}")
args = sys.argv[1:]
for f in args:
    print('===', os.path.basename(f))
    dump(json.load(open(f))['root'])
