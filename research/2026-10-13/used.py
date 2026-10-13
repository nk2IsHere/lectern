import json, sys, collections
wav = json.load(open('wav.json'))
started = collections.Counter()
for run in sys.argv[1:]:
    for line in open(run):
        e = json.loads(line)
        if e.get('type') == 'sound' and e.get('state') == 'start':
            started[e['event']] += 1
print('distinct events started', len(started))
ev2w = collections.defaultdict(list)
for k, v in wav.items():
    for ev in v['events']: ev2w[ev].append((k, v))
tot = collections.Counter(); seen = set()
missing = []
rows = []
for ev in started:
    ws = ev2w.get(ev)
    if not ws: missing.append(ev); continue
    for k, v in ws:
        if k in seen: continue
        seen.add(k)
        m = 'mixed' if len(v['modes']) > 1 else v['modes'][0]
        tot[(m, 'n')] += 1; tot[(m, 'size')] += v['size']; tot[(m, 'f32')] += v['frames'] * v['ch'] * 4; tot[(m, 'dur')] += v['frames'] / v['rate']
        rows.append((v['size'], m, v['frames'] / v['rate'], v['ch'], k))
for m in (0, 2, 'mixed'):
    if tot[(m, 'n')]: print(m, 'n', tot[(m, 'n')], 'ogg MB %.2f' % (tot[(m, 'size')] / 1e6), 'dur s %.0f' % tot[(m, 'dur')], 'f32 MB %.1f' % (tot[(m, 'f32')] / 1e6))
print('events without direct waveforms:', len(missing)); [print('  ', m) for m in missing]
rows.sort(reverse=True)
for r in rows[:25]: print('%6.2f MB mode %s %6.1f s ch%d %s' % (r[0] / 1e6, r[1], r[2], r[3], r[4]))
