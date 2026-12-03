#!/usr/bin/env python3
"""mutate_ab.py <out dir> <diff> <impellerc>: the check of the classifier's check. Each mutation changes one
field's code of the standard surface in the b side of every pair that classify_dump.dart wrote and that binds
the field, and the A/B must then fail. Prints the pairs that still pass. A field that a key does not light, such
as the specular colour of a key without light, may pass there."""
import glob, os, sys

import classify_ab as ab

MUTATIONS = [
    ('base colour factor', (['STANDARD_BASE(', 'STANDARD_BASE_FACTOR '], []), '  vec3 colour = base.xyz * STANDARD_BASE_FACTOR;',
     '  vec3 colour = base.xyz * STANDARD_BASE_FACTOR.zyx;'),
    ('base texture', (['STANDARD_BASE('], []), '  vec4 base = STANDARD_BASE(STANDARD_BASE_UV);',
     '  vec4 base = STANDARD_BASE(STANDARD_BASE_UV * 1.01);'),
    ('environment', (['STANDARD_ENVIRONMENT('], []), '  return intensity * STANDARD_ENVIRONMENT(s.sphere).xyz;',
     '  return intensity * STANDARD_ENVIRONMENT(s.sphere).zyx;'),
    ('emissive factor', (['STANDARD_EMISSIVE_FACTOR '], ['STANDARD_EMISSIVE(']), '  emissive = STANDARD_EMISSIVE_FACTOR;', '  emissive = STANDARD_EMISSIVE_FACTOR * 1.01;'),
    ('specular', (['STANDARD_SPECULAR(', 'STANDARD_SPECULAR_FACTOR '], []), '  o.specular = specularMap * STANDARD_SPECULAR_FACTOR;',
     '  o.specular = specularMap * STANDARD_SPECULAR_FACTOR * 1.01;'),
    ('gloss', (['STANDARD_GLOSS '], []), '  o.gloss = clamp(STANDARD_GLOSS, 0.0, 1.0);', '  o.gloss = clamp(STANDARD_GLOSS * 0.9, 0.0, 1.0);'),
    ('alpha', (['STANDARD_ALPHA_BLEND'], []), '  o.alpha = clamp(alpha, 0.0, 1.0) * Object.sObjectAlpha;',
     '  o.alpha = clamp(alpha * 0.99, 0.0, 1.0) * Object.sObjectAlpha;'),
    ('alpha test', (['STANDARD_ALPHA_TEST'], []), '  if (0.0 >= alpha + -(STANDARD_ALPHA_REF)) discard;',
     '  if (0.0 >= alpha + -(STANDARD_ALPHA_REF * 0.9)) discard;'),
    ('normal', (['STANDARD_NORMAL('], []), '  return inversesqrt(y * y + (z * z + w * w)) * vec3(w, z, y);',
     '  return inversesqrt(y * y + (z * z + w * w)) * vec3(z, w, y);'),
    ('glow', (['STANDARD_GLOW '], ['STANDARD_GLOW_EMISSIVE']), '  o.glow = STANDARD_GLOW;', '  o.glow = STANDARD_GLOW * 1.01;'),
]


def main():
    out, ab.diff, ab.impellerc = sys.argv[1:4]
    for name, (need, avoid), old, new in MUTATIONS:
        caught = missed = 0
        for b in sorted(glob.glob(f'{out}/*/*.b.frag')):
            t = open(b).read()
            bound = [line[len('#define '):] for line in t.split('\n') if line.startswith('#define STANDARD_')]
            # Only where the field is bound: the code of an unbound one is not compiled.
            if not all(any(b.startswith(x) for b in bound) for x in need):
                continue
            if any(any(b.startswith(x) for b in bound) for x in avoid):
                continue
            m = b.replace('.b.frag', '.m.frag')
            open(m, 'w').write(t.replace(old, new))
            _, r = ab.run(b.replace('.b.frag', '.a.frag'), m)
            if r.get('ok'):
                missed += 1
                print(f'  {name} not caught: {b}', flush=True)
            elif 'error' not in r:
                caught += 1
            os.remove(m)
        print(f'{name}: caught on {caught} pairs, missed on {missed}', flush=True)


if __name__ == '__main__':
    main()
