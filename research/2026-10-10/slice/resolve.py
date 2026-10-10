# Resolve effective key values through the prop DAG (local first, then parents in order, depth-first)
import json, os, sys
P='/private/tmp/claude-502/-Users-nk2-Desktop-mcsm/bc65cfaa-bea6-4d67-8469-aa97361ba80c/scratchpad/spike2d/out/json/prop'
J='/Volumes/external/mcsm-data/converted/s1/json'
idx={f[:-5].lower():f for f in os.listdir(P)}
_cache={}
def loadprop(name):
    n=name.lower()
    if n in _cache: return _cache[n]
    f=idx.get(n)
    d=None
    if f:
        d=json.load(open(os.path.join(P,f))); d=d.get('root',d)
    _cache[n]=d
    return d
def keyname(pr): return pr['key'].get('name') or pr['key']['$sym']
def lookup(ps, key, seen=None, path=()):
    """ps: PropertySet dict. returns (value, type, path-of-prop-files) or None"""
    for pr in ps['props']:
        if keyname(pr)==key: return pr['value'], pr['type'], path
    for p in ps['parents']:
        f=p.get('file')
        if not f: continue
        d=loadprop(f)
        if d is None: continue
        r=lookup(d,key,seen,path+(f,))
        if r: return r
    return None
def allparents(ps, acc=None):
    acc=acc if acc is not None else []
    for p in ps['parents']:
        f=p.get('file') or p['$handle']
        if f in acc: continue
        acc.append(f)
        d=loadprop(f) if p.get('file') else None
        if d: allparents(d, acc)
    return acc
def scene_agents():
    d=json.load(open(J+'/scene/adv_forestTreehouse.scene.json'))
    return d['$extra']['agents']
