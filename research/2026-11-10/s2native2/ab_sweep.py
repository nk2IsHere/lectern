#!/usr/bin/env python3
"""ab_sweep.py <ab dir> <diff> <cdiff> <impellerc> [effect...]: every native shader ab_dump.dart wrote
against its translation, drawn (or dispatched) on the same random inputs. Pixel shaders fold every
target into the first, vertex stages become pixel stages whose varyings fold with the position, so a
mistake in any output shows. One line per shader that fails, a summary per effect."""
import concurrent.futures as cf, glob, os, re, subprocess, sys
ab, diff, cdiff, impellerc = sys.argv[1:5]
only = set(sys.argv[5:])
here = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, here)
from int_words import words
ints = words(open(here + '/../../../packages/mcsm_convert/lib/effects/buffers.glsl').read())
os.environ.setdefault('LIGHT_REACH', '10')
os.environ['INT_WORDS'] = ';'.join(f'{k}:' + ','.join(map(str, v)) for k, v in ints.items() if 'LightEnvData' not in k)

def fold_pixel(t):
    outs = sorted(set(int(n) for n in re.findall(r'out \w+ pso(\d+);', t)))
    extra = ''.join(f'  pso0 += pso{n} * {1.0 + 0.37 * n:.2f};\n' for n in outs if n)
    i = t.rindex('}')
    return t[:i] + extra + t[i:]

def as_fragment(t):
    outs = re.findall(r'out (u?)vec(\d) (vso\d+);', t)
    t = t.replace('invariant gl_Position;', '')
    t = re.sub(r'layout\(location = (\d+)\) in float (vsi\w+);',
               lambda m: f'layout(location = {m[1]}) in vec4 vin{m[1]}; float {m[2]};', t)
    t = re.sub(r'layout\(location = (\d+)\) in (u?)vec(\d) (vsi\w+);',
               lambda m: f'layout(location = {m[1]}) in vec4 vin{m[1]}; {m[2]}vec{m[3]} {m[4]};', t)
    t = re.sub(r'layout\(location = \d+\) out (u?vec\d) (vso\d+);', r'\1 \2;', t)
    t = t.replace('gl_Position', 'gposition').replace('gl_ClipDistance', 'gclip')
    t = t.replace('gl_InstanceIndex', '1').replace('gl_BaseInstance', '0').replace('gl_VertexIndex', '2')
    feed = '\n'.join(f'  {n} = {u}vec{k}(vin{i}{"." + "xyzw"[:int(k)] if k != "4" else ""});'
                     for i, u, k, n in re.findall(r'in vec4 vin(\d+); (u?)vec(\d) (vsi\w+);', t))
    feed += '\n' + '\n'.join(f'  {n} = vin{i}.x;' for i, n in re.findall(r'in vec4 vin(\d+); float (vsi\w+);', t))
    terms = []
    for j, (u, k, n) in enumerate(outs):
        v = f'vec{k}({n})' if not u else f'vec{k}({n} & 0xffffu)'
        v = v if k == '4' else f'vec4({v}{", 0.0" * (4 - int(k))})'
        terms.append(f'{v} * {1.0 + 0.37 * j:.2f}')
    terms.append('gposition * 0.73')
    if 'gclip[' in t: terms.append('vec4(gclip[0], gclip[1], gclip[2], gclip[3]) * 0.41')
    i = t.index('void main() {')
    head = t[:i].replace('void shaderMain', 'vec4 gposition;\nfloat gclip[4];\nlayout(location = 0) out vec4 folded;\nvoid shaderMain', 1)
    body = t[i:].replace('void main() {', 'void main() {\n' + feed, 1).rstrip()
    return head + body[:-1] + f'  folded = {" + ".join(terms)};\n}}\n'

def compile_(path, kind):
    n = path.rsplit('.', 1)[0]
    r = subprocess.run([impellerc, '--metal-desktop', '--metal-version=2.3', f'--sl={n}.metal', f'--spirv={n}.spv',
                        f'--input={path}', f'--input-type={kind}'], capture_output=True, text=True)
    return None if os.path.exists(n + '.metal') else (r.stdout + r.stderr).strip()[-300:]

def run(b):
    a = b.replace('.b.', '.a.')
    ext = b.rsplit('.', 1)[1]
    feats = open(b).readline().strip()
    work = os.path.dirname(b) + '/work'
    os.makedirs(work, exist_ok=True)
    stem = os.path.basename(b).split('.')[0]
    sources = []
    for tag, src in (('a', a), ('b', b)):
        t = open(src).read()
        t = t[t.index('#version'):]
        if ext == 'frag': t, kind = fold_pixel(t), 'frag'
        elif ext == 'vert': t, kind = as_fragment(t), 'frag'
        else: kind = 'comp'
        p = f'{work}/{stem}.{tag}.{kind}'
        for old in (p.rsplit('.', 1)[0] + '.metal',):
            if os.path.exists(old): os.remove(old)
        open(p, 'w').write(t)
        e = compile_(p, kind)
        if e: return stem, feats, f'{tag} does not compile: {e}'
        sources.append(p.rsplit('.', 1)[0] + '.metal')
    tool = cdiff if ext == 'comp' else diff
    r = subprocess.run([tool, *sources, os.environ.get('SEEDS', '2')], capture_output=True, text=True, timeout=600)
    return stem, feats, (r.stdout + r.stderr).strip()[-300:]

total_bad = 0
for d in sorted(glob.glob(f'{ab}/*/')):
    effect = os.path.basename(d.rstrip('/'))
    if only and effect not in only: continue
    pairs = sorted(glob.glob(f'{d}/*.b.*'))
    refused = len(glob.glob(f'{d}/*.refused'))
    good = bad = 0
    with cf.ThreadPoolExecutor(6) as ex:
        for stem, feats, out in ex.map(run, pairs):
            m = re.search(r'worst ([\d.e+-]+|nan), over 1e-4: (\d+), NaN mismatches (\d+)', out)
            ok = m and m[1] != 'nan' and float(m[1]) < 1e-3 and m[3] == '0'
            good += bool(ok); bad += not ok
            if not ok or os.environ.get('VERBOSE'): print(f'  {stem} {feats} => {out[-220:]}', flush=True)
    total_bad += bad
    print(f'{effect}: {good} good, {bad} bad, {refused} refused', flush=True)
sys.exit(1 if total_bad else 0)
