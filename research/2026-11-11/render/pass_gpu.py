"""pass_gpu.py <dir>: per pass of a replayed plan, its GPU time. The trace's
S2 frames (command buffers of many encoders) are taken by their modal
encoder signature; each encoder is named from passes-at-trace.txt, where
consecutive dispatches share one compute encoder. Prints the passes by
GPU time (median over the modal frames), then per family."""
import sys, re, collections, statistics, xml.etree.ElementTree as ET
d = sys.argv[1]
ids = {}; cols = []
def val(e): return ids[e.get('ref')] if e.get('ref') else e
lab = re.compile(r'Command Buffer (\d+):(\w+) Command (\d+)')
enc = collections.defaultdict(dict)
for ev, e in ET.iterparse(d + '/gpu-intervals.xml', events=('end',)):
    if e.tag == 'col': cols.append(e.find('mnemonic').text)
    elif e.tag == 'row':
        for c in e.iter():
            if c.get('id'): ids[c.get('id')] = c
        r = dict(zip(cols, list(e)))
        p = val(r['process']); pf = p.get('fmt') or ''.join(p.itertext())
        if 'mcsm' not in pf: continue
        m = lab.search(val(r['event-label']).get('fmt') or '')
        if not m: continue
        st = int(val(r['start']).text); du = int(val(r['duration']).text)
        x = enc[val(r['cmdbuffer-id']).text].setdefault(int(m.group(3)), [st, 0, m.group(2)])
        x[0] = min(x[0], st); x[1] += du
        e.clear()
frames = [[es[n] for n in sorted(es)] for es in enc.values() if len(es) >= 20]
sig = collections.Counter(tuple(i[2] for i in f) for f in frames)
modal, n = sig.most_common(1)[0]
mf = [f for f in frames if tuple(i[2] for i in f) == modal]
log = [l.strip() for l in open(d + '/passes-at-trace.txt') if l.strip()]
groups = []
for l in log:
    k = l.split()[0]
    if k == 'compute':
        if groups and groups[-1][0] == 'Compute': groups[-1][1].append(l); continue
        groups.append(['Compute', [l]])
    elif k == 'render': groups.append(['Render', [l]])
print(f'{len(frames)} S2 frames, modal signature {n} frames of {len(modal)} encoders; pass log {len(groups)} encoder groups')
if len(groups) != len(modal):
    print('encoder count differs from the pass log: names unreliable')
times = [statistics.median(f[i][1] for f in mf) / 1e6 for i in range(len(modal))]
total = sum(times)
names = []
for i, (k, t) in enumerate(zip(modal, times)):
    g = groups[i] if i < len(groups) else ['?', ['?']]
    flag = '' if g[0] == k or k == '?' else ' KIND MISMATCH'
    nm = ' '.join(g[1][0].split()[1:3])
    names.append((t, nm, len(g[1]), flag))
print(f'GPU busy per frame (sum of encoders) {total:.2f} ms')
for t, nm, cnt, flag in sorted(names, reverse=True)[:25]:
    print(f'{t:7.3f} {nm}{" (+%d dispatches)" % (cnt-1) if cnt > 1 else ""}{flag}')
fam = collections.Counter()
for t, nm, cnt, flag in names:
    f = re.sub(r'[0-9].*$', '', nm.split()[0])
    fam[f] += t
print('-- by family')
for f, t in fam.most_common():
    print(f'{t:7.3f} {f}')
