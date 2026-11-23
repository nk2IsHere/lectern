"""chain.py <flow.json> <start node id>: the nodes reachable from a node, one per line (kind, name, chore, rule items)."""
import json, sys
d = json.load(open(sys.argv[1]))
byid = {n['id']: n for n in d['nodes']}
for f in d.get('folders', []):
    byid[f['id']] = dict(f, kind='folder')
seen = set()
def items(r):
    out = []
    for part in ('conditions', 'actions'):
        for it in (r.get(part) or {}).get('items', []):
            for p in it.get('props', {}).get('props', []):
                out.append('%s:%s.%s=%s' % (part[0], it['agent'], p['key'].get('name') or p['key'].get('$sym'), json.dumps(p.get('value'))[:60]))
    return out
def show(i, depth):
    if not i or i in seen or depth > 40: return
    seen.add(i)
    n = byid.get(i)
    if not n: print('  ' * depth + '?' + i); return
    nm = (n.get('name') or {}).get('name') or (n.get('name') or {}).get('$sym', '')
    ch = (n.get('chore') or {}).get('file', '')
    r = items(n['rule']) if 'rule' in n else []
    vis = n.get('visibility', {}).get('script', '')
    print('  ' * depth + '%s %s %s %s %s %s' % (i, n['kind'], nm, ch, r, ('vis=' + vis) if vis else ''))
    for k, v in n.items():
        if k in ('prev', 'parent'): continue
        if isinstance(v, dict) and 'to' in v and k != 'next': show(v['to'], depth + 1)
        if isinstance(v, list):
            for c in v:
                if isinstance(c, dict):
                    if 'to' in c: show(c['to'], depth + 1)
                    elif 'id' in c and 'kind' in c:
                        byid.setdefault(c['id'], c); show(c['id'], depth + 1)
                    else:
                        for kk, vv in c.items():
                            if isinstance(vv, dict) and 'to' in vv and kk not in ('prev', 'parent'): show(vv['to'], depth + 1)
    if isinstance(n.get('next'), dict): show(n['next'].get('to'), depth)
show(sys.argv[2], 0)
