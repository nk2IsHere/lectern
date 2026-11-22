#!/usr/bin/env python3
"""Every feature key of a material: its translated shader against mesh.glsl."""
import concurrent.futures as cf, glob, os, re, subprocess, sys
from own import own
keys, body, work, diff, impellerc, include, surface = sys.argv[1:8]
seeds = sys.argv[8] if len(sys.argv) > 8 else '1'
limit = int(sys.argv[9]) if len(sys.argv) > 9 else 0
src = open(body).read().replace('// SURFACE', open(surface).read())

def compile_(name):
    r = subprocess.run([impellerc, '--metal-desktop', '--metal-version=2.3', f'--sl={name}.metal',
                        f'--spirv={name}.spv', f'--input={name}.frag', '--input-type=frag',
                        f'--include={include}'], capture_output=True, text=True)
    return (r.stdout + r.stderr).strip()

def run(path):
    t = open(path).read()
    feats = [x.strip() for x in t.split('\n', 1)[0][3:].strip('[]').split(',') if x.strip()]
    t = t[t.index('#version'):]
    tag = os.path.basename(path)[:-4].removeprefix('k_')
    a, b = f'{work}/a{tag}', f'{work}/b{tag}'
    d = [f'#define {f}' for f in feats]
    for m in re.finditer(r'uniform (\w+) \{[^}]*\} (cb\d+);', t): d.append(f'#define {m[1]}_B {m[2]}')
    for m in re.finditer(r'sampler(?:2D\w*|Cube)\((Sampler_\w+), (s\d+)\)', t):
        line = f'#define {m[1]}_S {m[2]}'
        if line not in d: d.append(line)
    for m in re.finditer(r'in vec4 (psi\d+); // (\w+)\(', t): d.append(f'#define IN_{m[2]} {m[1]}')
    # A three-wide varying packed behind another's x (the slicer's _packedPosition).
    for m in re.finditer(r'in vec4 (psi\d+); // \w+\(r\d+\) (TEXCOORD6|COLOR0)\(', t): d.append(f'#define IN_{m[2]} vec4({m[1]}.yzw, 0.0)')
    m = re.search(r'fma\(uintBitsToFloat\((cb\d+\.data\[\d+\]\.\w)\), uintBitsToFloat\(r\d+\.\w\), \(-uintBitsToFloat\(\1\)\)\)', t)
    if m: d.append(f'#define LOBE_POWER uintBitsToFloat({m[1]})')
    if 'vec3(4.0, 4.0, 4.0)' not in t: d.append('#define NO_CLAMP')
    if 'Sampler_HBAO' in t: d.append('#define HAS_HBAO')
    if 'gl_FrontFacing' in t: d.append('#define TWO_SIDED')
    if 'uvec4 o1 ' in t: d.append('#define HAS_O1')
    i, j = t.index('void shaderMain() {'), t.index('void main() {')
    # The harness reads one target; a second folds into it, or a mistake in the
    # glow target goes unseen.
    fold = lambda x: re.sub(r'(\n\s*pso1 = [^\n]*\n)', r'\1  pso0 += pso1 * 1.37;\n', x)
    open(a + '.frag', 'w').write(fold(t))
    open(b + '.frag', 'w').write(fold(own(t[:i]) + '\n'.join(d) + '\n' + src + '\n' + t[j:]))
    e = compile_(a)
    if e and not os.path.exists(a + '.metal'): return feats, 'translated: ' + e[:200]
    e = compile_(b)
    if not os.path.exists(b + '.metal'): return feats, 'native: ' + e[:300]
    n = re.search(r'location = (\d+)\) in vec4 psi\d+; // TEXCOORD5', t)
    env = dict(os.environ, UNIT_LOCATION=n[1] if n else '')
    r = subprocess.run([diff, a + '.metal', b + '.metal', seeds], capture_output=True, text=True, timeout=300, env=env)
    return feats, (r.stdout + r.stderr).strip()[-200:]

paths = sorted(glob.glob(f'{keys}/' + os.environ.get('SWEEP_GLOB', 'k_*.txt')))
if limit: paths = paths[:limit]
good = bad = 0
with cf.ThreadPoolExecutor(6) as ex:
    for feats, out in ex.map(run, paths):
        m = re.search(r'worst ([\d.e+-]+), over 1e-4: (\d+), NaN mismatches (\d+)', out)
        ok = m and float(m[1]) < 1e-3 and m[3] == '0'
        good += bool(ok); bad += not ok
        if not ok: print(' '.join(feats), '=>', out[-160:])
print(f'{good} good, {bad} bad of {len(paths)}')
