"""int_words.py <buffers.glsl>: the 32-bit words of each block that hold integers (std140), as
BLOCK:w,w,…;… for the harnesses, which fill them with small values: random floats' bits as an
index or an offset send reads and writes out of every texture."""
import re, sys

def words(src):
    out = {}
    for m in re.finditer(r'uniform (\w+) \{([^}]*)\}', src):
        off, ints = 0, []
        for t, name, n in re.findall(r'(\w+) (\w+)(?:\[(\d+)\])?;', m[2]):
            base = {'float': 1, 'int': 1, 'uint': 1, 'vec2': 2, 'ivec2': 2, 'uvec2': 2,
                    'vec3': 3, 'ivec3': 3, 'uvec3': 3, 'vec4': 4, 'ivec4': 4, 'uvec4': 4, 'mat4': 16}[t]
            align = 4 if base >= 3 or n else (2 if base == 2 else 1)
            off = (off + align - 1) // align * align
            count = int(n) if n else 1
            stride = (base + 3) // 4 * 4 if n else base
            if t[0] in 'iu':
                for k in range(count):
                    ints += range(off + k * stride, off + k * stride + base)
            off += stride * count
        if ints: out[m[1]] = ints
    return out



if __name__ == '__main__':
    w = words(open(sys.argv[1]).read())
    print(';'.join(f'{k}:' + ','.join(map(str, v)) for k, v in w.items()))
