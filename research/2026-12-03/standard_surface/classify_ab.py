#!/usr/bin/env python3
"""classify_ab.py <out dir> <diff> <impellerc> [jobs]: draws each pair that classify_dump.dart wrote, the
material's program with its generated surface (a) against the same program with the standard surface (b), on
the same random inputs (diff.swift with eight seeds, as two leave the alpha test of some materials discarding
every pixel), and says standard or custom per material CRC with its worst difference.
A pair is within the bar when its worst relative difference (relative above 1) is under 1e-3 with no NaN
mismatch, the tolerance of the A/B sweeps (../../2026-11-10/s2native2/README.md). Writes <out>/results.json
and prints the counts of CRCs, materials and draws."""
import concurrent.futures as cf, glob, json, os, re, subprocess, sys

here = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, here + '/../../2026-11-10/s2native2')
from int_words import words

ints = words(open(here + '/../../../packages/mcsm_convert/lib/effects/buffers.glsl').read())
env = dict(os.environ)
env.setdefault('LIGHT_REACH', '10')
env['INT_WORDS'] = ';'.join(f'{k}:' + ','.join(map(str, v)) for k, v in ints.items() if 'LightEnvData' not in k)
LINE = re.compile(r'worst ([\d.e+-]+|nan), over 1e-4: (\d+), NaN mismatches (\d+)')


def fold(t):
    # The harness reads one target; the glow target folds into it.
    return re.sub(r'(\n\s*pso1 = [^\n]*\n)', r'\1  pso0 += pso1 * 1.37;\n', t)


def compile_(path):
    n = path.rsplit('.', 1)[0]
    if os.path.exists(n + '.metal'):
        os.remove(n + '.metal')
    r = subprocess.run([impellerc, '--metal-desktop', '--metal-version=2.3', f'--sl={n}.metal', f'--spirv={n}.spv',
                        f'--input={path}', '--input-type=frag'], capture_output=True, text=True)
    return None if os.path.exists(n + '.metal') else (r.stdout + r.stderr).strip()[-300:]


def run(a, b=None):
    b = b or a.replace('.a.frag', '.b.frag')
    work = os.path.dirname(a) + '/work'
    os.makedirs(work, exist_ok=True)
    stem = os.path.basename(b)[:-len('.b.frag')]
    metals = []
    for tag, src in (('a', a), ('b', b)):
        t = open(src).read()
        p = f'{work}/{stem}.{tag}.frag'
        open(p, 'w').write(fold(t))
        e = compile_(p)
        if e:
            return a, {'error': f'{tag} does not compile: {e}'}
        metals.append(p[:-5] + '.metal')
    unit = re.search(r'location = (\d+)\) in vec4 psi\d+; // TEXCOORD5', open(a).read())
    r = subprocess.run([diff, *metals, os.environ.get('SEEDS', '8')], capture_output=True, text=True,
                       timeout=600, env=dict(env, UNIT_LOCATION=unit[1] if unit else ''))
    text = (r.stdout + r.stderr).strip()
    m = LINE.search(text)
    if not m:
        return a, {'error': text[-300:]}
    worst = float('nan') if m[1] == 'nan' else float(m[1])
    return a, {'worst': worst, 'over': int(m[2]), 'nan': int(m[3]),
               'ok': m[1] != 'nan' and worst < 1e-3 and m[3] == '0'}


def main():
    global diff, impellerc
    out, diff, impellerc = sys.argv[1:4]
    jobs = int(sys.argv[4]) if len(sys.argv) > 4 else 2
    crcs = json.load(open(f'{out}/crcs.json'))
    pairs = sorted(glob.glob(f'{out}/*/*.a.frag'))
    results = {}
    with cf.ThreadPoolExecutor(jobs) as ex:
        for a, r in ex.map(run, pairs):
            crc = os.path.basename(os.path.dirname(a))
            results.setdefault(crc, {})[os.path.basename(a)[:-len('.a.frag')]] = r
            if not r.get('ok'):
                print(crc, os.path.basename(a), r, flush=True)
    json.dump(results, open(f'{out}/results.json', 'w'), indent=1)

    total = {'crcs': 0, 'materials': 0, 'draws': 0}
    standard = dict(total)
    reasons = {}
    for crc, e in crcs.items():
        n, draws = e.get('materials', 0), e.get('draws', 0)
        total['crcs'] += 1; total['materials'] += n; total['draws'] += draws
        r = results.get(crc, {})
        if e.get('refusal'):
            why = 'mapping: ' + e['refusal']
        elif not r or len(r) < len(e.get('keys', {})):
            why = 'not run'
        elif all(x.get('ok') for x in r.values()):
            why = None
        else:
            bad = [x for x in r.values() if not x.get('ok')]
            why = 'A/B: ' + ('does not compile' if any('error' in x for x in bad) else 'differs')
        if why is None:
            standard['crcs'] += 1; standard['materials'] += n; standard['draws'] += draws
        else:
            c = reasons.setdefault(why, [0, 0, 0])
            c[0] += 1; c[1] += n; c[2] += draws
    worst = max((x['worst'] for r in results.values() for x in r.values() if x.get('ok')), default=0)
    print(f'standard: {standard["crcs"]} of {total["crcs"]} CRCs, {standard["materials"]} of {total["materials"]} '
          f'materials, {standard["draws"]} of {total["draws"]} draws; worst difference of a standard pair {worst:.3g}')
    for why, (c, n, d) in sorted(reasons.items(), key=lambda x: -x[1][1]):
        print(f'  custom, {why}: {c} CRCs, {n} materials, {d} draws')


if __name__ == '__main__':
    main()
