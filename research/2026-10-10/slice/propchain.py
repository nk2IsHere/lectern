import json, sys, os
P='/private/tmp/claude-502/-Users-nk2-Desktop-mcsm/bc65cfaa-bea6-4d67-8469-aa97361ba80c/scratchpad/spike2d/out/json/prop'
idx={f[:-5].lower():f for f in os.listdir(P)}
def load(name):
    f=idx.get(name.lower())
    if not f: return None
    d=json.load(open(os.path.join(P,f))); return d.get('root', d)
def short(v):
    s=json.dumps(v)
    return s if len(s)<160 else s[:160]+'...'
def show(name, depth=0, seen=None, maxdepth=30, filt=None):
    seen=seen if seen is not None else set()
    d=load(name)
    pad='  '*depth
    if d is None:
        print(pad+name+'  <MISSING>'); return
    if name.lower() in seen:
        print(pad+name+' (seen)'); return
    seen.add(name.lower())
    pars=[p.get('file') or p['$handle'] for p in d['parents']]
    print(pad+f"{name} flags={d['flags']} parents={pars}")
    for pr in d['props']:
        k=pr['key'].get('name') or pr['key']['$sym']
        if filt and not any(f.lower() in (k+pr['type']).lower() for f in filt): continue
        print(pad+f"   [{pr['type']}] {k} = {short(pr['value'])}")
    for p in pars:
        show(p, depth+1, seen, maxdepth, filt)
filt=sys.argv[2:] or None
show(sys.argv[1], filt=filt)
