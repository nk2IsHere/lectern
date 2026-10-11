"""Name skeleton joints (slice skeletons/<stem>.json hold CRC64 names) by hashing candidate bone
names. usage: python3 -I bonenames.py <skeleton.json> [--unresolved]
Prints index, name (or hash), parent, resource groups."""
import json, os, sys, itertools
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', '2026-10-10', 'sp3', 'scenario'))
import dlgflat
BASES = '''root hips pelvis spine spine1 spine2 spine3 spine4 spine5 chest neck neck1 neck2 neck3 head head1 headTop jaw chin
eye eyes eyePivot eyelid eyeLid eyelidUpper eyelidLower eyeLidUpper eyeLidLower eyeBrow brow browInner browOuter browMid cheek
nose mouth mouthCorner lip lipUpper lipLower lipCorner tongue teeth ear hair hat ponytail bangs
shoulder clavicle arm upperArm elbow forearm foreArm wrist hand palm thumb thumb1 thumb2 thumb3 index index1 index2 index3
middle middle1 middle2 middle3 ring ring1 ring2 ring3 pinky pinky1 pinky2 pinky3 finger finger1 finger2 finger3 fingers
leg thigh upLeg knee ankle heel ball toe toes foot kneeCornerBack kneeCornerFront elbowCorner elbowCornerBack elbowCornerFront
shoulderCorner wristCorner hipCorner legCorner armCorner ankleCorner neckCorner
sword weapon prop tail tail1 tail2 tail3 tail4 wing snout jowl belly body torso skirt cape scarf hood strap'''.split()
SUF = ['', '_L', '_R', 'L', 'R', '_l', '_r', 'Left', 'Right', '_Left', '_Right', 'Lf', 'Rt', '1', '2', '3', '_1', '_2']
def table():
    t = {}
    for b in BASES:
        for s in SUF:
            for v in {b + s, b[0].upper() + b[1:] + s}:
                t[dlgflat.crc64(v)] = v
    hdb = os.environ.get('BONE_HASHDB', '')  # e.g. TelltaleToolKit data/hashdb/BoneNames.txt (reference data)
    if hdb and os.path.exists(hdb):
        for v in open(hdb, encoding='latin1').read().split():
            t.setdefault(dlgflat.crc64(v), v)
    extra = '/Volumes/external/mcsm-data/research/2026-10-11/sp3g/lookat/extra_bones.txt'
    if os.path.exists(extra):
        for v in open(extra).read().split():
            t[dlgflat.crc64(v)] = v
    return t
def names_for(path):
    T = table()
    j = json.load(open(path))['joints']
    return [T.get(x['name'], x['name']) for x in j], j
if __name__ == '__main__':
    nm, j = names_for(sys.argv[1])
    for i, (n, x) in enumerate(zip(nm, j)):
        if '--unresolved' in sys.argv and n != x['name']: continue
        print('%2d %-18s p=%2d pos=(%.3f,%.3f,%.3f) groups=%s' % (i, n, x['parent'], *x['localPos'], x.get('resourceGroups')))
