# Print a skeleton's per-bone rest data relevant to the translation rule (names via TTK BoneNames hashdb when known).
import sys
sys.path.insert(0, __file__.rsplit('/', 1)[0])
from anim_scale_common import load_skel, vlen
from hdr import crc64
HDB = '/private/tmp/claude-502/-Users-nk2-Desktop-mcsm/bc65cfaa-bea6-4d67-8469-aa97361ba80c/scratchpad/repos/iMrShadow_TelltaleToolKit/data/hashdb/BoneNames.txt'
def bone_names():
    m = {}
    for l in open(HDB, encoding='latin1'):
        s = l.strip()
        if s: m[crc64(s.lower())] = s
    return m
if __name__ == '__main__':
    name = sys.argv[1] if len(sys.argv) > 1 else 'skM1_jesse.skl'
    ents, idx = load_skel(name); bn = bone_names()
    for i, e in enumerate(ents):
        L = vlen(e['localPos'])
        print('%2d %-22s p=%2d |pos|=%.5f pos=(%.4f,%.4f,%.4f) q=(%.3f,%.3f,%.3f,%.3f) gts=%s lts=%s ats=%s' % (
            i, bn.get(e['joint'], '%016x' % e['joint']), e['parentIdx'], L, *e['localPos'], *e['localQuat'],
            e['globalTransScale'], e['localTransScale'], e['animTransScale']))
