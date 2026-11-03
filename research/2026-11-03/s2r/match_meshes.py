# match_meshes.py <st dir> <slice dir>: names the mesh (and vertex buffer) each oracle draw reads, by
# the first vertices of its bound vertex buffers against the slice's `.s2vtx` streams.
import glob
import hashlib
import json
import os
import struct
import sys

st, sl = sys.argv[1], sys.argv[2]
heads = {}
for f in glob.glob(sl + '/meshes/*.s2vtx'):
    b = open(f, 'rb').read()
    n = struct.unpack_from('<I', b, 8)[0]
    h = json.loads(b[12:12 + n])
    pay = (12 + n + 15) & ~15
    for k, vb in enumerate(h['vertexBuffers']):
        d = b[pay + vb['offset']: pay + vb['offset'] + vb['size']]
        m = min(len(d), vb['stride'] * 64)
        heads.setdefault(hashlib.sha1(d[:m]).hexdigest(), []).append('%s#vb%d' % (os.path.basename(f)[:-6], k))
out = {}
for line in open(st + '/frame.jsonl'):
    r = json.loads(line)
    if 'vbs' not in r:
        continue
    names = []
    for vb in r['vbs']:
        if vb is None:
            names.append(None)
            continue
        names.append(heads.get(vb['head'], ['?'])[0])
    out[r['eid']] = names
    print(r['eid'], r['pass'], names, r['draw']['indexOffset'], r['draw']['numIndices'])
json.dump(out, open(st + '/../meshes.json', 'w'), indent=0)
