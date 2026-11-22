"""wrist_local.py <samples.jsonl>…: each wrist's local rotation in Minecraft2.exe (the elbow's world
rotation inverted times the wrist's), from wrist_clips.sh's samples, as a quaternion and its angle."""
import json, math, sys

def qmul(a, b):
    ax, ay, az, aw = a; bx, by, bz, bw = b
    return (aw*bx + ax*bw + ay*bz - az*by, aw*by - ax*bz + ay*bw + az*bx,
            aw*bz + ax*by - ay*bx + az*bw, aw*bw - ax*bx - ay*by - az*bz)

for path in sys.argv[1:]:
    print(path.split('/')[-1])
    for line in open(path):
        r = json.loads(line); s = json.loads(r['sample'][0]); n = s['nodes']
        out = []
        for side in 'LR':
            e, w = n['elbow_' + side][3:], n['wrist_' + side][3:]
            q = qmul((-e[0], -e[1], -e[2], e[3]), w)
            ang = 2 * math.degrees(math.acos(min(1, abs(q[3]))))
            out.append('%s (%s) %.2f°' % (side, ','.join('%.4f' % x for x in q), ang))
        print('  mirrored %-5s t %.3f  %s' % (r['mirrored'], s['tb'], '  '.join(out)))
