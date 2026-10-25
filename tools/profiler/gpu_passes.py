#!/usr/bin/env python3
"""GPU time per render pass from a Metal System Trace and the player's pass log.

    tools/profiler/gpu_passes.py <dir>

<dir> holds what tools/profiler/gpu_trace.sh writes: gpu-intervals.xml (the
trace's metal-gpu-intervals table) and passes.txt (MCSM_GPU_PASS_LOG: an
`S <id> <µs> <pass>` line per renderer command buffer, an `F <µs>` line per
display frame). flutter_scene submits each render pass in a command buffer
of its own, and the trace numbers command buffers in creation order, so
between two of Flutter's raster command buffers (the ones with two encoders)
the frame's render command buffers are a log frame, in order, plus one or two
of Flutter's (named by the log's most common frame of that length);
compute-only ones (uploads) are counted apart. Prints the mean GPU time per
pass position (vertex + fragment channel time; passes overlap on the GPU, so
the sum is an upper bound of the frame's GPU time).
"""
import collections
import sys
import xml.etree.ElementTree as ET

d = sys.argv[1]
root = ET.parse(d + '/gpu-intervals.xml').getroot()
ids = {}


def reg(e):
    for c in e.iter():
        if c.get('id'):
            ids[c.get('id')] = c


def raw(e):
    if e.get('ref'):
        e = ids[e.get('ref')]
    return e.text if e.text and e.text.strip() else (e.get('fmt') or ''.join(e.itertext()))


def fmt(e):
    if e.get('ref'):
        e = ids[e.get('ref')]
    return e.get('fmt') or ''.join(e.itertext())


cols = [c.find('mnemonic').text for c in root.iter('col')]
cb = collections.OrderedDict()
for row in root.iter('row'):
    reg(row)
    r = dict(zip(cols, list(row)))
    if 'mcsm' not in fmt(r['process']):
        continue
    cid = int(raw(r['cmdbuffer-id']))
    st, du = int(raw(r['start'])), int(raw(r['duration']))
    e = cb.setdefault(cid, {'V': 0, 'F': 0, 'C': 0})
    e[fmt(r['channel-name'])[0]] += du
keys = sorted(cb)
raster = set(k for k, n in zip(keys, keys[1:]) if n - k == 3)
seq, cur, extra = [], [], collections.Counter()
for k in keys:
    e = cb[k]
    if k in raster:
        seq.append(cur)
        cur = []
        extra['Flutter raster'] += e['V'] + e['F']
    elif e['V'] + e['F'] == 0:
        extra['compute-only'] += e['C']
    else:
        cur.append(k)
seq = [s for s in seq[1:-1] if s]
frames, cur2 = [], []
for line in open(d + '/passes.txt'):
    p = line.split()
    if not p:
        continue
    if p[0] == 'F':
        if cur2:
            frames.append(cur2)
            cur2 = []
    elif p[0] == 'S':
        cur2.append(' '.join(p[3:]))
# A traced frame holds the log frame's command buffers in order plus one or
# two of Flutter's own after them (its composite; not in the log), and the
# trace's 3 s can't be placed in the log by time: each traced frame is named
# by the log's most common frame shape one or two buffers shorter.
shapes = collections.Counter(tuple(f) for f in frames)
by_len = {}
for shape, c in shapes.most_common():
    by_len.setdefault(len(shape), shape)
names = collections.defaultdict(lambda: [0, 0, 0])
n = 0
for s in seq:
    shape = by_len.get(len(s) - 1) or by_len.get(len(s) - 2)
    if shape is None:
        continue
    n += 1
    for j, k in enumerate(s):
        name = shape[j] if j < len(shape) else '(after the log: Flutter)'
        a = names[(j, name)]
        a[0] += 1
        a[1] += cb[k]['V']
        a[2] += cb[k]['F']
print(f'{n} of {len(seq)} traced frames named')
tot = 0
for (j, name), (_, v, f) in sorted(names.items()):
    tot += v + f
    print(f'{j:3d} {(v + f) / n / 1e6:7.3f} ms  V {v / n / 1e6:6.3f} F {f / n / 1e6:6.3f}  {name}')
print(f'passes total {tot / n / 1e6:.3f} ms/frame')
for k, v in extra.items():
    print(f'{k}: {v / max(1, len(seq)) / 1e6:.3f} ms/frame')
