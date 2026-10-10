"""Print a prop JSON's keys compactly: type, name (or hash), value. Usage: propkeys.py file.prop.json ..."""
import json, sys

def short(v):
    if isinstance(v, dict):
        if '$sym' in v: return v.get('name', v['$sym'])
        if '$handle' in v: return 'H:' + str(v.get('file', v['$handle']))
        t = v.get('$type')
        rest = {k: short(x) for k, x in v.items() if k not in ('$type', 'Baseclass_EnumBase')}
        return f"{t}{rest}"
    if isinstance(v, list): return [short(x) for x in v]
    if isinstance(v, float): return round(v, 4)
    return v

def walk(ps, ind=''):
    if ps.get('parents'):
        print(ind + 'parents:', [short(p) for p in ps['parents']])
    for p in ps.get('props', []):
        k = p['key']; name = k.get('name', k['$sym'])
        val = p['value']
        if isinstance(val, dict) and val.get('$type') == 'PropertySet':
            print(f"{ind}{p['type']:>18} {name}:")
            walk(val, ind + '    ')
        else:
            print(f"{ind}{p['type']:>18} {name} = {short(val)}")

for f in sys.argv[1:]:
    d = json.load(open(f))
    print('==', f)
    walk(d['root'])
