"""SP3f acceptance against the footage: for each capture time t, grab the footage
frame at <offset> + t (a per-frame seek, never an fps= contact sheet: those
mislabel frames by up to ~1 s, REPORT-opening §4), write a side-by-side pair
(footage left, ours right) and register the pair with fov_register.py
(pure zoom s and translation t; s = 1 and t = 0 mean the same camera and FOV).

usage (anaconda python: numpy, scipy, skimage, PIL; ffmpeg on PATH):
  python -I accept.py <footage.mp4> <capture dir> <out dir> <offset> <ours vfov> t1 t2 ...
      [--smin 0.8 --smax 1.25] [--osub 1]
Writes <out>/pairs/pair_<t>.png and <out>/register.tsv (t, s, NCC, tx, ty).
The offset is footage seconds at runtime t = 0: 253.62 (master t0, OPN §4)
minus the runtime's lag behind master time. `auto` for <offset> takes the lag
from the capture's events.jsonl: the master cut's controller time is
t - (its chore_start t + 1/60), the play frame only clearing the controller's
fresh flag (0x5fdc61), so offset = 253.62 - chore_start - 1/60 (d1reg,
2026-10-31: 253.5533 for a GameSession capture, whose cs_treeHouse_1 starts
at 0.05; the SP3f/3g D1 driver started it at 0, hence the old 253.59).
--osub 1 also masks the subtitle band (bottom 15 %) on our side: since the
port draws its subtitles (fix-ui, 2026-10) ours has a full line where the
footage's types out.
Research aid; frames are game- and footage-derived, keep outputs off-repo.
"""
import os, re, subprocess, sys

HERE = os.path.dirname(os.path.abspath(__file__))


def main(argv):
    opts = {'smin': '0.8', 'smax': '1.25', 'osub': '0', 't0': '253.62'}
    args = []
    i = 0
    while i < len(argv):
        if argv[i].startswith('--'):
            opts[argv[i][2:]] = argv[i + 1]
            i += 2
        else:
            args.append(argv[i])
            i += 1
    footage, capture, out, offset, vfov = args[:5]
    times = [float(t) for t in args[5:]]
    if offset == 'auto':
        import json
        start = None
        for line in open(os.path.join(capture, 'events.jsonl')):
            e = json.loads(line)
            if e.get('type') == 'chore_start' and 'cs_treeHouse_1.chore' in e.get('file', ''):
                start = e['t']
                break
        offset = '%.4f' % (float(opts['t0']) - start - 1 / 60)
        print('offset %s (cs_treeHouse_1 starts at %.4f)' % (offset, start))
    os.makedirs(os.path.join(out, 'pairs'), exist_ok=True)
    rows = []
    for t in times:
        ours = os.path.join(capture, 'frame_%.2f.png' % t)
        if not os.path.exists(ours):
            print('missing capture', ours)
            continue
        foot = os.path.join(out, 'pairs', 'footage_%.2f.png' % t)
        subprocess.run(['ffmpeg', '-v', 'error', '-y', '-ss', '%.3f' % (float(offset) + t),
                        '-i', footage, '-frames:v', '1', '-vf', 'scale=1280:720', foot], check=True)
        pair = os.path.join(out, 'pairs', 'pair_%.2f.png' % t)
        subprocess.run(['ffmpeg', '-v', 'error', '-y', '-i', foot, '-i', ours, '-filter_complex',
                        '[0]scale=960:540[a];[1]scale=960:540[b];[a][b]hstack', pair], check=True)
        # The subtitle band (bottom 15 %) is masked on the footage side.
        omask = []
        if opts['osub'] == '1':
            from PIL import Image
            w, h = Image.open(ours).size
            omask = ['--omask', '0,%d,%d,%d' % (int(h * 0.85), w, h)]
        r = subprocess.run([sys.executable, '-I', os.path.join(HERE, 'fov_register.py'), foot, ours, vfov,
                            '--fmask', '0,612,1280,720', '--smin', opts['smin'], '--smax', opts['smax']] + omask,
                           capture_output=True, text=True)
        m = re.search(r'RESULT s=([\d.]+) NCC=([-\d.]+) t=\(([-+\d.]+),([-+\d.]+)\)', r.stdout)
        if m is None:
            print('t=%.2f: registration failed: %s' % (t, (r.stderr or r.stdout)[-300:]))
            continue
        row = (t, float(m[1]), float(m[2]), float(m[3]), float(m[4]))
        rows.append(row)
        print('t=%6.2f  s=%.4f  NCC=%.3f  t=(%+.4f, %+.4f)' % row)
    with open(os.path.join(out, 'register.tsv'), 'w') as f:
        f.write('t\ts\tncc\ttx\tty\n')
        for row in rows:
            f.write('%.2f\t%.4f\t%.4f\t%.4f\t%.4f\n' % row)


if __name__ == '__main__':
    main(sys.argv[1:])
