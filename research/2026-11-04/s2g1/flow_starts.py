"""Lists each Ep201 flow's start nodes (chains) with their user props:
the scene a chain's end loads, the choices nodes and timers, and the
scripts the chain's nodes run (QTEs, free walk, combat)."""
import glob, json, re, sys

slice_dir = sys.argv[1]
for f in sorted(glob.glob(f'{slice_dir}/flows/env_*.flow.json')):
    j = json.load(open(f))
    nodes = j['nodes']
    starts = [n for n in nodes if n['kind'] == 'start']
    kinds = {}
    for n in nodes:
        kinds[n['kind']] = kinds.get(n['kind'], 0) + 1
    print(f"{j['dlog']}: {len(nodes)} nodes {kinds}")
    for n in starts:
        props = {}
        for p in ((n.get('props') or {}).get('user') or {}).get('props', []):
            props[p['key'].get('name', p['key']['$sym'])] = p['value']
        name = n['name'].get('name', n['name']['$sym'])
        print(f"   start {name}: {props}")
    s = json.dumps(j)
    words = set(re.findall(r'\b(MultiQTE\w*|StruggleQTE\w*|QuickTimeEvent\w*|Combat\w*|Chase\w*|Navigate\w*|SetMode\w*|Game_SetMode\w*|Mode_\w+)', s))
    if words:
        print('   uses', sorted(words)[:40])
