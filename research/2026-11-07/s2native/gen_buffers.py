"""gen_buffers.py <programs.json> <out glsl>: the frame's constant buffers as plain
uniform blocks, from the member table a slice carries, for lib/effects/buffers.glsl.
Pads what no member covers and checks every field lands on its exe offset under
std140. Run once to seed the file; after that the file is ours."""
import collections, json, sys

src, out = sys.argv[1:3]
tables = json.load(open(src))['tables']
buffers = {p['id']: p for p in tables['parameters'] if p['size'] and p['name'].startswith('Buffer')}
members = collections.defaultdict(list)
for m in tables['members']:
    members[m['buffer']].append(m)

# value type -> (GLSL type, scalars, std140 alignment)
TYPES = {3: ('float', 1, 1), 4: ('vec2', 2, 2), 5: ('vec3', 3, 4), 6: ('vec4', 4, 4),
         8: ('int', 1, 1), 11: ('ivec4', 4, 4), 12: ('uint', 1, 1), 13: ('uvec2', 2, 2), 15: ('uvec4', 4, 4)}

def instance(name):
    return name[len('Buffer'):].replace('_', '')

lines = ['// The frame\'s constant buffers. The slicer swaps a translated shader\'s raw',
         '// block for its block here, by name; the renderer fills them by member name.',
         "// A matrix's [i] is its i-th stored row of four floats.", '']
for id, p in sorted(buffers.items()):
    name = p['name']
    if not members[id]:
        continue
    at, pad, fields = 0, 0, []
    for m in sorted(members[id], key=lambda m: m['offset']):
        ty, off, count = m['type'], m['offset'], m['count']
        if ty == 7:
            glsl, width, align = 'mat4', 16, 4
        else:
            glsl, width, align = TYPES[ty]
        if count:
            align, span = 4, count * 4
        else:
            span = width
        assert off >= at, (name, m, at)
        while True:
            natural = (at + align - 1) // align * align
            if natural == off:
                break
            assert natural < off, (name, m, at)
            fields.append(f'  float pad{pad};')
            pad += 1
            at += 1
        fields.append(f"  {glsl} {m['name']}{f'[{count}]' if count else ''};")
        at = off + span
    lines += [f'uniform {name} {{', *fields, f'}} {instance(name)};', '']
open(out, 'w').write('\n'.join(lines))
print(len(buffers), 'buffers,', sum(len(v) for v in members.values()), 'members')
