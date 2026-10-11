"""Dump an .anm's skeleton-pose rotations per bone at sample times (reads the game through the
research readers in research/2026-10-10/visual, which stream files with the compiled `mcsm cat`).
usage: python3 -I anmdump.py <skl> <anm> [--bones=head,eye_l] [--times=0,1,2]
Prints value kinds/flags, then per moving bone: angle/axis at each sample (stored space)."""
import math, os, sys
sys.path.insert(0, '/Users/nk2/Desktop/mcsm/research/2026-10-10/visual')
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from anim_scale_common import load_skel, pose_frames, cli, anm  # noqa
import la_dlgflat_bridge as names  # noqa
def aa(q):
    x, y, z, w = q
    if w < 0: x, y, z, w = -x, -y, -z, -w
    ang = 2 * math.degrees(math.acos(max(-1, min(1, w))))
    s = math.sqrt(max(0, 1 - w * w))
    return ang, ((x / s, y / s, z / s) if s > 1e-6 else (0, 0, 0))
def main():
    skl, an = sys.argv[1], sys.argv[2]
    sel = None; times = None
    for a in sys.argv[3:]:
        if a.startswith('--bones='): sel = set(b.lower() for b in a[8:].split(','))
        if a.startswith('--times='): times = [float(x) for x in a[8:].split(',')]
    ents, idx = load_skel(skl)
    bn = names.bone_names()
    a = anm.parse_anm(data=cli.cat('s1', an))
    print('==', an, 'len %.4f' % a['length'], [(v['kind'], hex(v.get('flags2', 0)), hex(v.get('flags', 0)) if 'flags' in v else '') for v in a['values']][:6])
    frames = list(pose_frames(a, ents, idx))
    print('   frames', len(frames), 'times', [round(t, 3) for t, _ in frames][:12], '...' if len(frames) > 12 else '')
    if not frames: return
    for bi in sorted(frames[0][1]):
        nm = bn.get(ents[bi]['joint'], '%016x' % ents[bi]['joint'])
        qs = [(t, fr[bi][0]) for t, fr in frames if bi in fr]
        ts_ = [(t, fr[bi][1]) for t, fr in frames if bi in fr]
        mx = max(aa(q)[0] for _, q in qs)
        mt = max(max(abs(c - d) for c, d in zip(v, ts_[0][1])) for _, v in ts_)
        if sel is None and mx < 0.05 and mt < 1e-4: continue
        if mt >= 1e-4:
            pickt = ts_ if times is None else [min(ts_, key=lambda tq: abs(tq[0] - T)) for T in times]
            print('   %-14s T  ' % bn.get(ents[bi]['joint'], '?') + '  '.join('t=%.3f:(%.4f,%.4f,%.4f)' % (t, *v) for t, v in pickt))
        if sel is not None and nm.lower() not in sel: continue
        pick = qs if times is None else [min(qs, key=lambda tq: abs(tq[0] - T)) for T in times]
        print('   %-14s max %.1fdeg  ' % (nm, mx) + '  '.join('t=%.3f:%.1f(%.2f,%.2f,%.2f)' % (t, *(lambda r: (r[0], *r[1]))(aa(q))) for t, q in pick))
main()
