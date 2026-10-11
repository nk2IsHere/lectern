"""SP3e3: the exe's caster AABB (render object +0x31c..+0x330) for the treehouse casters, from the
palspheres.dart dump.
Skinned agent (has a SkeletonInstance; 0x6a8910 -> 0x69dac0): union over EVERY mesh in the agent's
mesh list (visible or not), every bone palette, every entry with mNumVerts > 0, of
[S_b * sphere.centre - r, S_b * sphere.centre + r]; S_b = the bone's skinning matrix (identity in
the bind pose, which is what this prints). Rigid agent (no SkeletonInstance; 0x69c080): union of
the stored D3DMesh.mBoundingBox of every mesh in the list.
Usage: python3 -I castbounds.py <caster_meshes.tsv> <caster_palspheres.tsv> <skinned agents csv>"""
import sys
agent_of = {}
for line in open(sys.argv[1]):
    a, m = line.rstrip('\n').split('\t')
    agent_of[m] = a
skinned = set(sys.argv[3].split(','))
inf = float('inf')
box = {}
def grow(a, lo, hi):
    b = box.setdefault(a, [[inf] * 3, [-inf] * 3])
    for k in range(3):
        b[0][k] = min(b[0][k], lo[k]); b[1][k] = max(b[1][k], hi[k])
for line in open(sys.argv[2]):
    f = line.rstrip('\n').split('\t')
    if f[0] == 'mesh': continue
    if f[0] == 'MESH':
        a = agent_of[f[1]]
        if a not in skinned:
            grow(a, [float(x) for x in f[3].split(',')], [float(x) for x in f[4].split(',')])
        continue
    a = agent_of[f[0]]
    if a not in skinned or int(f[4]) <= 0: continue
    c = [float(x) for x in f[8].split(',')]; r = float(f[9])
    grow(a, [x - r for x in c], [x + r for x in c])
for a, (lo, hi) in box.items():
    print('%-24s %s  min=(%s) max=(%s)' % (a, 'skinned(bind pose)' if a in skinned else 'rigid(stored boxes)',
          ', '.join('%.4f' % x for x in lo), ', '.join('%.4f' % x for x in hi)))
