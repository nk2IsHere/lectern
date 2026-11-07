"""sweeppass.py <effects dump> <generated passes> <work> <diff> <impellerc> <shader_lib>: each generated pass shader against
its translated form; a line per effect, and every mismatch."""
from own import own
import concurrent.futures as cf, glob, os, re, subprocess, sys
dump, gen, work, diff, impellerc, lib = sys.argv[1:7]
root = os.path.dirname(os.path.abspath(__file__)) + '/../../../../packages/mcsm_convert/lib/effects'
common = open(root + '/common.glsl').read()

def compile_(n):
    r = subprocess.run([impellerc, '--metal-desktop', '--metal-version=2.3', f'--sl={n}.metal', f'--spirv={n}.spv', f'--input={n}.frag',
                        '--input-type=frag', f'--include={lib}'], capture_output=True, text=True)
    return (r.stdout + r.stderr).strip()

def run(g):
    effect, name = g.split('/')[-2:]
    t = open(f'{dump}/{effect}/{name[:-5]}.txt').read()
    t = t[t.index('#version'):]
    d = []
    for m in re.finditer(r'uniform (\w+) \{[^}]*\} (cb\d+);', t): d.append(f'#define {m[1]}_B {m[2]}')
    for m in re.finditer(r'sampler(?:2D\w*|Cube)\((Sampler_\w+), (s\d+)\)', t):
        l = f'#define {m[1]}_S {m[2]}'
        if l not in d: d.append(l)
    for m in re.finditer(r'in vec4 (psi\d+); // (\w+)\(', t): d.append(f'#define IN_{m[2]} {m[1]}')
    w = f'{work}/{effect}'; os.makedirs(w, exist_ok=True)
    a, b = f'{w}/a{name[:-5]}', f'{w}/b{name[:-5]}'
    i, j = t.index('void shaderMain() {'), t.index('void main() {')
    open(a + '.frag', 'w').write(t)
    open(b + '.frag', 'w').write(own(t[:i]) + '\n'.join(d) + '\n' + common + open(g).read() + '\n' + t[j:])
    compile_(a); e = compile_(b)
    if not os.path.exists(b + '.metal'): return effect, name, 'native: ' + e[-200:]
    r = subprocess.run([diff, a + '.metal', b + '.metal', '1'], capture_output=True, text=True, timeout=120)
    return effect, name, (r.stdout + r.stderr).strip().split('\n')[-1]

good, bad = {}, {}
with cf.ThreadPoolExecutor(6) as ex:
    for effect, name, out in ex.map(run, sorted(glob.glob(gen + '/*/*.glsl'))):
        m = re.search(r'worst ([\d.e+-]+), over 1e-4: (\d+), NaN mismatches (\d+)', out)
        ok = m and float(m[1]) < 1e-3 and m[3] == '0'
        (good if ok else bad).setdefault(effect, []).append(name)
        if not ok: print(effect, name, out[-120:], flush=True)
for e in sorted(set(good) | set(bad)): print(e.ljust(34), len(good.get(e, [])), 'good', len(bad.get(e, [])), 'bad')
