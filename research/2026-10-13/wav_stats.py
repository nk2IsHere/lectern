import json, os, sys, collections
root = sys.argv[1]
banks = sorted(os.listdir(root))
wav = {}  # (bank,file) -> info
ev_waves = collections.defaultdict(set)  # event path -> set of (bank,file)
def walk(o, bank, evpath):
    if isinstance(o, dict):
        if 'legacyLoadingMode' in o and isinstance(o.get('waveform'), dict):
            w = o['waveform']; f = w.get('file')
            if f:
                k = (bank, f)
                d = wav.setdefault(k, dict(modes=set(), frames=w['frames'], rate=w['rate'], ch=w['channels'], events=set()))
                d['modes'].add(o['legacyLoadingMode']); d['events'].add(evpath)
                ev_waves[evpath].add(k)
        for v in o.values(): walk(v, bank, evpath)
    elif isinstance(o, list):
        for v in o: walk(v, bank, evpath)
for b in banks:
    p = os.path.join(root, b, 'events.json')
    if not os.path.exists(p): continue
    d = json.load(open(p))
    for e in d['events']:
        walk(e, b, e['path'] or e['guid'])
for k, d in wav.items():
    d['size'] = os.path.getsize(os.path.join(root, k[0], k[1]))
json.dump({'%s|%s' % k: dict(modes=sorted(v['modes']), frames=v['frames'], rate=v['rate'], ch=v['ch'], size=v['size'], events=sorted(v['events'])) for k, v in wav.items()}, open(sys.argv[2], 'w'))
# per bank summary
for b in banks:
    rows = [(k, v) for k, v in wav.items() if k[0] == b]
    for mode in (0, 2, 'mixed'):
        sel = [v for k, v in rows if (len(v['modes']) > 1 if mode == 'mixed' else v['modes'] == {mode})]
        if not sel: continue
        n = len(sel); sz = sum(v['size'] for v in sel); dur = sum(v['frames'] / v['rate'] for v in sel)
        f32 = sum(v['frames'] * v['ch'] * 4 for v in sel)
        print(f'{b:18s} mode {mode!s:5s} n={n:5d} ogg={sz/1e6:8.1f} MB dur={dur/60:7.1f} min f32={f32/1e6:8.1f} MB  max={max(v["size"] for v in sel)/1e6:.2f} MB')
# orphan oggs (files not referenced)
for b in banks:
    files = {f for f in os.listdir(os.path.join(root, b)) if f.endswith('.ogg')}
    ref = {k[1] for k in wav if k[0] == b}
    if files - ref: print(b, 'unreferenced oggs', len(files - ref))
