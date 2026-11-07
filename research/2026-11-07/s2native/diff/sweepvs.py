"""sweepvs.py <effects dump> <work> <diff> <impellerc> <shader_lib> <effect> <body.glsl> [limit]: an effect's vertex shaders against a
hand-written one. Both become fragment shaders: attributes arrive as varyings, and every output folds into one weighted sum, so a
mistake in any of them shows."""
from own import own
import concurrent.futures as cf, glob, json, os, re, subprocess, sys
dump, work, diff, impellerc, lib, effect, body = sys.argv[1:8]
limit = int(sys.argv[8]) if len(sys.argv) > 8 else 0
root = os.path.dirname(os.path.abspath(__file__)) + '/../../../../packages/mcsm_convert/lib/effects'
common = open(root + '/common.glsl').read()
src = open(body).read()
used = json.load(open(dump + '/../used.json')).get(effect) or []
names = [n for n in used if n.startswith('vertex_')]
need = os.environ.get('VS_FEATURE')
if need: names = [n for n in names if need in open(f'{dump}/{effect}/{n}').readline()]
if limit: names = names[:limit]

def as_fragment(t):
    outs = re.findall(r'out vec(\d) (vso\d+);', t)
    t = t.replace('invariant gl_Position;', '')
    t = re.sub(r'layout\(location = (\d+)\) in (u?)vec(\d) vsi(\d+);',
               lambda m: f'layout(location = {m[1]}) in vec4 vin{m[4]}; {"u" if m[2] else ""}vec{m[3]} vsi{m[4]};', t)
    t = re.sub(r'layout\(location = \d+\) out vec(\d) (vso\d+);', r'vec\1 \2;', t)
    t = t.replace('gl_Position', 'gposition').replace('gl_ClipDistance', 'gclip')
    t = t.replace('gl_InstanceIndex', '1').replace('gl_BaseInstance', '0')
    feed = '\n'.join(f'  vsi{i} = {"u" if u else ""}vec{k}(vin{i}{"." + "xyzw"[:int(k)] if k != "4" else ""});'
                     for _, u, k, i in re.findall(r'(layout\(location = \d+\) in vec4 vin\d+;) (u?)vec(\d) vsi(\d+);', t)
                     for _ in [0] for u, k, i in [(u, k, i)])
    only = os.environ.get('FOLD')
    if only: outs = [o for o in outs if o[1] == 'vso' + only]
    fold = ' + '.join([f'vec4(vso{n[3:]}{"" if k == "4" else ", " + ", ".join(["0.0"] * (4 - int(k)))}) * {1.0 + 0.37 * j:.2f}'
                       for j, (k, n) in enumerate((k, n) for k, n in outs)] + ([] if only else ['gposition * 0.73'] + (['vec4(gclip[0], gclip[1], gclip[2], gclip[3]) * 0.41'] if 'gclip[' in t else [])))
    i = t.index('void main() {')
    head = t[:i].replace('void shaderMain', 'vec4 gposition;\nfloat gclip[4];\nlayout(location = 0) out vec4 folded;\nvoid shaderMain', 1)
    return head + t[i:].replace('void main() {', 'void main() {\n' + feed, 1).rstrip().rstrip('}') + f'  folded = {fold};\n}}\n'

def defines(t):
    d = []
    for m in re.finditer(r'uniform (\w+) \{[^}]*\} (cb\d+);', t): d.append(f'#define {m[1]}_B {m[2]}')
    for m in re.finditer(r'in \w+ (vsi\d+); // (\w+)\(', t): d.append(f'#define IN_{m[2]} {m[1]}')
    for m in re.finditer(r'out vec\d vso(\d+); // (\w+)\(', t): d.append(f'#define V_{m[2]} o{m[1]}')
    m = re.search(r'gl_Position = (?:floatBitsToUint|uintBitsToFloat)?\(*(?:uintBitsToFloat\()?(o\d+)', t)
    if m: d.append(f'#define V_POSITION {m[1]}')
    m = re.search(r'gl_ClipDistance\[0\] = [^\n]*?\b(o\d+)\.', t)
    if m: d.append(f'#define V_CLIP {m[1]}')
    m = re.search(r'(v\d+) = uvec4\(uint\(gl_InstanceIndex', t)
    if m: d.append(f'#define IN_INSTANCE {m[1]}')
    return d

def compile_(n):
    r = subprocess.run([impellerc, '--metal-desktop', '--metal-version=2.3', f'--sl={n}.metal', f'--spirv={n}.spv', f'--input={n}.frag',
                        '--input-type=frag', f'--include={lib}'], capture_output=True, text=True)
    return (r.stdout + r.stderr).strip()

def run(name):
    t = open(f'{dump}/{effect}/{name}').read()
    feats = [x.strip() for x in t.split('\n', 1)[0][3:].strip('[]').split(',') if x.strip()]
    t = t[t.index('#version'):]
    a, b = f'{work}/a{name[:-4]}', f'{work}/b{name[:-4]}'
    i, j = t.index('void shaderMain() {'), t.index('void main() {')
    d = [f'#define {f}' for f in feats] + defines(t)
    uv = f'{os.environ.get("VS_UV", "")}/{name[:-4]}.glsl'
    part = src.replace('// SURFACE', open(uv).read() if os.path.exists(uv) else '')
    if os.environ.get('VS_WHOLE'):
        if not os.path.exists(uv): return name, 'refused'
        part = open(uv).read()
    native = own(t[:i]) + '\n'.join(d) + '\n' + common + part + '\n' + t[j:]
    open(a + '.frag', 'w').write(as_fragment(t))
    open(b + '.frag', 'w').write(as_fragment(native))
    e = compile_(a)
    if not os.path.exists(a + '.metal'): return name, 'translated: ' + e[-160:]
    e = compile_(b)
    if not os.path.exists(b + '.metal'): return name, 'native: ' + e[-220:]
    r = subprocess.run([diff, a + '.metal', b + '.metal', '1'], capture_output=True, text=True, timeout=120)
    return name, (r.stdout + r.stderr).strip().split('\n')[-1]

os.makedirs(work, exist_ok=True)
good = bad = refused = 0
with cf.ThreadPoolExecutor(6) as ex:
    for name, out in ex.map(run, names):
        m = re.search(r'worst ([\d.e+-]+), over 1e-4: (\d+), NaN mismatches (\d+)', out)
        ok = m and float(m[1]) < 1e-3 and m[3] == '0'
        if out == 'refused':
            refused += 1
            continue
        good += bool(ok); bad += not ok
        if not ok: print(name, out[-150:], flush=True)
print(f'{effect}: {good} good, {bad} bad, {refused} refused of {len(names)}')
