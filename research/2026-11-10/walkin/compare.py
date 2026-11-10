"""compare.py <exe events.jsonl> <port log.txt> [--all]: the recorder's lines
(rec.lua) of both sides aligned on the recording's first frame: per frame the
place and yaw difference, each side's speed (m/s) and yaw, and the walker's
keys; prints the frames over tolerance (1 mm, 0.1 deg) or every frame."""
import json, math, sys

def rows(lines):
    out = []
    for l in lines:
        i = l.find('WREC ')
        if i < 0:
            continue
        p = l[i:].split()
        f = [float(x) if x not in ('nil',) else None for x in p[2:8]]
        out.append(dict(fr=int(p[1]), p=f[0:3], f=f[3:6], rest=' '.join(p[8:12]), ctl=l[l.find('|') + 1:].strip()))
    return out

exe = rows(json.loads(l).get('s', '') for l in open(sys.argv[1]) if '"w"' in l)
port = rows(open(sys.argv[2]))
allr = '--all' in sys.argv
yaw = lambda f: math.degrees(math.atan2(f[0], f[2]))
bad = 0
for i, (e, q) in enumerate(zip(exe, port)):
    d = math.dist(e['p'], q['p'])
    dy = (yaw(e['f']) - yaw(q['f']) + 180) % 360 - 180
    se = 0 if i == 0 else math.dist(e['p'], exe[i - 1]['p']) * 30
    sq = 0 if i == 0 else math.dist(q['p'], port[i - 1]['p']) * 30
    off = d > 1e-3 or abs(dy) > 0.1
    bad += off
    if allr or off:
        print('%4d d=%.4f dyaw=%7.2f  v %.4f|%.4f  yaw %7.2f|%7.2f  %s | %s' % (i, d, dy, se, sq, yaw(e['f']), yaw(q['f']), e['rest'], q['rest']))
print('frames', min(len(exe), len(port)), 'over tolerance', bad)
