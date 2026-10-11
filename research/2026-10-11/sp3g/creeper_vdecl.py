"""Dump the vertex-buffer components (slot -> count/type/offset) and the outline-related triangle-set
fields of S1 D3DMeshes, to decide what the D3D9 vertex declaration of an outline draw contains.
Slot -> D3DDECLUSAGE per GameApp.exe tables 0xc62f08/0xc62f3c (slot 6 = COLOR1, slot 8 = NORMAL1).
Usage: creeper_vdecl.py mesh.d3dmesh|/path/to/extracted.d3dmesh ...   (names: winning copy via the mcsm CLI)"""
import sys
sys.path.insert(0, '/Users/nk2/Desktop/mcsm/research/2026-10-10/visual')
import os, cli, mesh_s1
TYPES = {1: 'F32', 3: 'U8N', 4: 'S16N', 8: 'U8', 11: 'F16'}
USAGE = ['POSITION0', 'TEXCOORD0', 'NORMAL0', 'BLENDWEIGHT0', 'BLENDINDICES0', 'COLOR0', 'COLOR1',
         'TANGENT0', 'NORMAL1', 'TEXCOORD2', 'TEXCOORD3', 'TEXCOORD4', 'TEXCOORD5']
for n in sys.argv[1:]:
    m, b = mesh_s1.parse_mesh(path=n) if os.path.exists(n) else mesh_s1.parse_mesh(data=cli.cat('s1', n))
    print('==', n, 'meshflags=0x%x' % m['flags'])
    for i, v in enumerate(m['vbufs']):
        comps = ['%d:%s %s×%d @%d' % (k, USAGE[k], TYPES.get(c['type'], c['type']), c['count'], c['offset'])
                 for k, c in enumerate(v['comps']) if c['type']]
        print('  vbuf%d verts=%d stride=%d flags=0x%x usage=%d' % (i, v['numVerts'], v['vertSize'], v['flags'], v['usage']))
        for c in comps: print('     ', c)
    for j, t in enumerate(m['trisets']):
        print('  set%d flags=0x%x outline=%s inv=%s size=%g maxZ=%g minZ=%g shades=%d diffuse=%s' % (
            j, t['flags'], tuple(round(x, 3) for x in t['toonOutline']), tuple(round(x, 3) for x in t['toonOutlineInv']),
            t['toonOutlineSize'], t['toonMaxZ'], t['toonMinZ'], t['toonShades'], tuple(round(x, 3) for x in t['diffuseColor'])))
