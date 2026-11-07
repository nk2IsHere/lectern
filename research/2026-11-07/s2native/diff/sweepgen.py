"""sweepgen.py <keys dir> <surfaces dir> <work> <diff> <impellerc> <shader_lib> <crc_use.json> [only…]: sweep.py over every
generated surface, most used first; one line each, and a summary of use covered."""
import glob, json, os, re, subprocess, sys
keys, surfaces, work, diff, impellerc, lib, use = sys.argv[1:8]
only = set(sys.argv[8:])
use = dict(json.load(open(use)))
here = os.path.dirname(os.path.abspath(__file__))
crcs = sorted((os.path.basename(f)[:-5] for f in glob.glob(surfaces + '/*.glsl')), key=lambda c: -use.get(c, 0))
good = bad = 0; gu = bu = 0
for c in crcs:
    if only and c not in only: continue
    w = f'{work}/{c}'; os.makedirs(w, exist_ok=True)
    r = subprocess.run(['python3', here + '/sweep.py', f'{keys}/{c}', here + '/../../../../packages/mcsm_convert/lib/effects/mesh.glsl', w, diff, impellerc, lib, f'{surfaces}/{c}.glsl', '1'], capture_output=True, text=True, timeout=600)
    lines = (r.stdout + r.stderr).strip().split('\n')
    last = lines[-1]
    ok = re.search(r', 0 bad of \d+$', last) is not None
    good += ok; bad += not ok; gu += use.get(c, 0) * ok; bu += use.get(c, 0) * (not ok)
    print(c, use.get(c, 0), last[:60], '' if ok else '| ' + lines[0][-130:], flush=True)
    subprocess.run(['rm', '-rf', w])
print(f'{good} materials pass ({gu} uses), {bad} fail ({bu} uses)')
