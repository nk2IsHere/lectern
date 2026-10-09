"""Carve embedded Lua source text blobs out of an executable (read-only).
usage: python3 -I exe_embedded_lua.py <exe> <outdir>"""
import re, sys, os
d = open(sys.argv[1], 'rb').read()
n = 0
for m in re.finditer(rb'[\x09\x0a\x0d\x20-\x7e]{200,}', d):
    t = m.group(0)
    if re.search(rb'\bfunction\b', t) and re.search(rb'\bend\b', t):
        p = os.path.join(sys.argv[2], f'exe_{m.start():08x}.lua')
        open(p, 'wb').write(t)
        print(p, len(t)); n += 1
print(n, 'blobs')
