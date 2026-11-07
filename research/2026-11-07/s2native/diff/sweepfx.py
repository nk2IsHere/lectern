"""sweepfx.py <effects dump> <work> <diff> <impellerc> <shader_lib> [effect…]: every pixel shader of an effect
(dump_effects.dart) against its hand-written file; one line per effect."""
import glob, json, os, shutil, subprocess, sys
dump, work, diff, impellerc, lib = sys.argv[1:6]
only = set(sys.argv[6:])
used = json.load(open(dump + '/../used.json'))
here = os.path.dirname(os.path.abspath(__file__))
root = here + '/../../../../packages/mcsm_convert/lib/effects'
sys.path.insert(0, root)
table = {}
for line in open(root + '/effects.txt'):
    line = line.split('#')[0].split()
    if len(line) >= 2 and line[1].startswith('post/') or len(line) >= 2 and line[1].startswith('scene/'): table[line[0]] = line[1]
empty = work + '/empty.glsl'
os.makedirs(work, exist_ok=True)
open(empty, 'w').close()
for effect, file in table.items():
    if only and effect not in only: continue
    body = f'{work}/{effect}.glsl'
    open(body, 'w').write(open(root + '/common.glsl').read() + open(f'{root}/{file}').read())
    w = f'{work}/{effect}'; os.makedirs(w, exist_ok=True)
    # Only the forms a real slice uses (used.json), when it names any.
    names = [n for n in used.get(effect, []) if n.startswith('pixel_')]
    d = f'{w}/in'; os.makedirs(d, exist_ok=True)
    for n in names or [os.path.basename(x) for x in glob.glob(f'{dump}/{effect}/pixel_*.txt')]:
        shutil.copy(f'{dump}/{effect}/{n}', d)
    r = subprocess.run(['python3', here + '/sweep.py', d, body, w, diff, impellerc, lib, empty, '1'],
                       capture_output=True, text=True, env=dict(os.environ, SWEEP_GLOB='pixel_*.txt'))
    out = (r.stdout + r.stderr).strip().split('\n')
    print(effect.ljust(30), out[-1][:40], '' if ', 0 bad' in out[-1] else '| ' + out[0][-110:], flush=True)
