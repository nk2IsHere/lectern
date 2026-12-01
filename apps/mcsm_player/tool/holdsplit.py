#!/usr/bin/env python3
# Splits each S2 scene switch of a release replay, and each cut over a minimum, by stage and isolate. The stages are
# the sim's ticks and their phases, the sim's lazy loads, the worker jobs, the build isolate's messages, the UI's
# sections, the runner's loads by kind, the GPU and the isolate group's collections, all on the frame log's clock.
# The run needs --profile=<run>/prof, MCSM_FRAME_LOG=<run>/frame.log, MCSM_JOB_LOG=1 and MCSM_DART_FLAGS=--verbose_gc,
# its standard output in <run>/stdout.log and its standard error in <run>/stderr.log.
# Usage is holdsplit.py <run dir> [--cuts=<min ms>] [--table] [--json=<out>].
import json, sys, os, re, gzip, collections, statistics
run = sys.argv[1]
mincut = next((float(a.split('=')[1]) for a in sys.argv if a.startswith('--cuts=')), 1e9)
jout = next((a.split('=')[1] for a in sys.argv if a.startswith('--json=')), None)
op = lambda p: gzip.open(p + '.gz', 'rt') if not os.path.exists(p) and os.path.exists(p + '.gz') else open(p, errors='replace')
log = op(f'{run}/stdout.log').read().splitlines()
tp = next((l.split('run trace: ')[1].strip() + '/trace.jsonl' for l in log if 'run trace: ' in l), '')
if not os.path.exists(tp): tp = f'{run}/trace.jsonl'
sw = []
for l in op(tp):
    if '"switch"' in l:
        sw += [e for e in json.loads(l).get('events', []) if isinstance(e, dict) and 'switch' in e]
ticks, stalls = [], []
for l in op(f'{run}/frame.log'):
    p = l.split()
    if p and p[0] == 'tick': ticks.append((int(p[1]), float(p[3])))
bmsg = []
for l in op(f'{run}/frame.log.build'):
    p = l.split()
    if p and p[0] == 'msg': bmsg.append((p[1], int(p[2]), int(p[3])))
frames = [json.loads(l) for l in op(f'{run}/prof/frames.jsonl')]
# The offset from a frame's wall clock to the frame log's clock, the median over frames and ticks of one game time.
tickat = {}
for w, g in ticks: tickat.setdefault(round(g, 4), w)
offs = [d['wall'] - tickat[round(d['t'], 4)] for d in frames if round(d['t'], 4) in tickat]
woff = statistics.median(offs) if offs else 0
# The GC log's clock, matched by the idle collections that frames.jsonl also times.
gcs = []
for l in op(f'{run}/stderr.log'):
    if l.startswith('[ main'):
        p = [x.strip() for x in l.strip('[] \n').split(',')]
        try: gcs.append((p[1], float(p[3]) * 1e6, float(p[4])))
        except ValueError: pass
idle = [(d['wall'] - woff, d['gc.idle']) for d in frames if d.get('gc.idle', 0) > 5]
ig = [(t, ms) for k, t, ms in gcs if 'idle' in k and ms > 5]
h = collections.Counter()
for w, ms in idle[:600]:
    for t, gms in ig:
        if abs(gms - ms) < 1.0: h[round((w - t) / 20000)] += 1
goff = h.most_common(1)[0][0] * 20000 if h else None
jobs = []
for l in log:
    m = re.search(r'job (\w+) (.+?): ([\d.]+) ms at ([\d.]+) s', l)
    if m: jobs.append((m[1], m[2], float(m[3]), float(m[4])))
def ov(a0, a1, b0, b1): return max(0, min(a1, b1) - max(a0, b0))
def kind(label):
    for k in ('agent entries', 'chore', 'clip', 'mesh', 'material', 'heads', 'script', 'scene', 'sidecar', 'audio', 'bounds'):
        if k in label: return k
    return label.split()[0]
out = []
for e in sw:
    if e['switch'] != 'scene' and e['ms'] < mincut: continue
    t0 = next((w for w, g in ticks if g >= e['t'] - 1e-4), None)
    if t0 is None: continue
    t1 = t0 + e['ms'] * 1000
    sec = collections.Counter()
    for d in frames:
        m = d['wall'] - woff
        if t0 <= m <= t1 + 20000:
            for k, v in d.items():
                if isinstance(v, (int, float)) and k not in ('t', 'dt', 'wall', 'rss', 'pace', 'trace') and not k.startswith(('mem.', 'count.')):
                    sec[k] += v
    busy = collections.Counter()
    for k, st, us in bmsg:
        o = ov(st, st + us, t0, t1)
        if o: busy[k] += o / 1000
    gc = collections.Counter()
    if goff is not None:
        for k, t, ms in gcs:
            m = t + goff
            if t0 <= m <= t1: gc[k.split('(')[0]] += ms
    jb = collections.Counter(); jn = collections.Counter()
    for pr, lab, ms, gt in jobs:
        if e['t'] - 0.002 <= gt <= e['t'] + e['held'] + 0.002:
            jb[kind(lab)] += ms; jn[kind(lab)] += 1
    out.append({'switch': e['switch'], 'scene': e['scene'], 't': e['t'], 'ms': e['ms'], 'frozen': e['frozen'],
                'ticks': e['ticks'], 'held': e['held'], 'loads': e['loads'],
                'sections': {k: round(v, 1) for k, v in sec.most_common() if v >= 1},
                'build': {k: round(v) for k, v in busy.most_common()}, 'gc': {k: round(v) for k, v in gc.most_common()},
                'jobs': {k: [jn[k], round(v)] for k, v in jb.most_common()}})
def g(s, *ks): return sum(s.get(k, 0) for k in ks)
for o in ([] if "--table" in sys.argv else out):
    s = o['sections']
    phases = {k[2:]: v for k, v in s.items() if k.startswith('g.') and v >= 5}
    lz = {k[5:]: v for k, v in s.items() if k.startswith('load.') and v >= 5}
    print(f"== {o['switch']} {o['t']:.2f} {o['scene']}: {o['ms']:.0f} ms ({o['ticks']} ticks, game held {o['held']:.2f} s)")
    print(f"  sim tick {g(s,'sim.tick'):.0f} (UI waited {g(s,'sim.wait'):.0f}); phases {phases}; loads on the sim/UI {lz}")
    print(f"  workers: {o['jobs']}")
    print(f"  build isolate busy {o['build']}; plan build {g(s,'render.build'):.0f}, awaitPlan {g(s,'render.awaitPlan'):.0f}")
    print(f"  UI: record {g(s,'render.record'):.0f}, prepare {g(s,'render.prepare'):.0f}, pipelines {g(s,'render.pipelines'):.0f}, decode {g(s,'render.decode'):.0f}, view.apply {g(s,'view.apply'):.0f}, aheadPrepare {g(s,'s2.aheadPrepare'):.0f}, untimed {g(s,'loop.untimed'):.0f}; gpuOwn {g(s,'render.gpuOwn'):.0f}")
    print(f"  gc {o['gc']} compact {g(s,'gc.compact'):.0f} idle {g(s,'gc.idle'):.0f}")
    print(f"  runner loads {o['loads']}")
print(f'# offsets: wall-mono {woff/1e6:.3f} s, gc {"none" if goff is None else goff/1e6}, votes {h.most_common(2)}')
if jout: json.dump(out, open(jout, 'w'), indent=1)
if '--table' in sys.argv:
    print('kind\tt\tscene\tms\theld\tsimTick\tsimLoads\tadds\tworkerJobs\tlistB\tbuildB\tawaitPlan\tmakeReadyUI\trecord\tapply\tuntimed\tscav\tcompact\tgpu\tmeshes\ttextures\tshards\tpipelines\tstates')
    for o in out:
        s = o['sections']; L = o['loads']
        n = lambda pre: sum(v[0] for k, v in L.items() if k.startswith(pre))
        simloads = sum(v for k, v in s.items() if k.startswith('load.') and k not in ('load.warm', 'load.host', 'load.adds'))
        print('\t'.join(str(x) for x in [o['switch'], round(o['t'], 2), o['scene'].replace('.scene', ''), round(o['ms']), round(o['held'] * 1000),
              round(g(s, 'sim.tick')), round(simloads), round(g(s, 'load.adds')), sum(v[1] for v in o['jobs'].values()),
              o['build'].get('ahead', 0) + o['build'].get('warm', 0), o['build'].get('build', 0), round(g(s, 'render.awaitPlan')),
              round(g(s, 'load.warm', 's2.aheadPrepare', 'render.prepare')), round(g(s, 'render.record')), round(g(s, 'view.apply')),
              round(g(s, 'loop.untimed')), o['gc'].get('Scavenge', 0), o['gc'].get('MarkCompact', 0) + o['gc'].get('MarkSweep', 0) + o['gc'].get('Evacuate', 0),
              round(g(s, 'render.gpuOwn')), n('mesh'), n('texture'), n('shard'), n('pipeline'), n('state')]))
