# Inspect KeyframedValue<Transform> values (kind 4 mover / kind 9 root / kind 3 bone) in S1 animations.
# usage: anim_scale_kft.py N seed [substring]
import sys, random, math
sys.path.insert(0, __file__.rsplit('/', 1)[0])
from anim_scale_common import *
from anim_scale_skel import bone_names
from hdr import crc64
bn = bone_names(); bn[crc64('root')] = 'root'
N, seed = int(sys.argv[1]), int(sys.argv[2]); sub = sys.argv[3].lower() if len(sys.argv) > 3 else ''
names = [n for n in cli.names('s1', 'anm') if sub in n.lower()]; random.seed(seed); random.shuffle(names)
shown = 0
for n in names:
    try: a = anm.parse_anm(data=cli.cat('s1', n))
    except Exception: continue
    kv = [v for v in a['values'] if v['kind'] == 'Keyframed<Transform>']
    if not kv: continue
    pose = [v for v in a['values'] if v['kind'] in ('SkeletonPoseValue', 'CompressedSkeletonPoseKeys')]
    for v in kv:
        s = v['samples']; ts = [x[3][1] for x in s]; qs = [x[3][0] for x in s]
        nm = bn.get(v['name'], '%016x' % v['name'])
        print('%-60s kind %d flags %#x name %-10s n=%3d |T| first %.4f last %.4f max %.4f  T0 %s T1 %s  Qang max %.1f  (pose value: %s)' % (
            n[:60], v['flags2'] >> 24, v['flags2'], nm, len(s), vlen(ts[0]), vlen(ts[-1]), max(vlen(t) for t in ts),
            tuple(round(c, 3) for c in ts[0]), tuple(round(c, 3) for c in ts[-1]),
            max(2*math.degrees(math.acos(min(1, abs(q[3])))) for q in qs), pose[0]['kind'] if pose else '-'))
    shown += 1
    if shown >= N: break
