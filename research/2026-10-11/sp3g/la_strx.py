"""Find VAs of ASCII strings in GameApp.exe and their code xrefs (imm32 operands) in the
full .text listing. usage: python3 -I strx.py <substring>... [--exact]"""
import re, subprocess, sys
sys.path.insert(0, '/Users/nk2/Desktop/mcsm/research/2026-10-10/visual')
from pe import PE
LST = '/Volumes/external/mcsm-data/research/2026-10-10/anim-translation/full_text.asm'
p = PE('/Users/nk2/Desktop/mcsm/s1/GameApp.exe')
exact = '--exact' in sys.argv
for s in [a for a in sys.argv[1:] if not a.startswith('--')]:
    pat = s.encode('latin1')
    i = p.b.find(pat)
    while i >= 0:
        # string start
        st = i
        while st > 0 and 32 <= p.b[st - 1] < 127: st -= 1
        en = p.b.find(b'\0', i)
        full = p.b[st:en].decode('latin1')
        if (not exact) or full == s:
            va = p.off2va(st)
            if va is not None:
                r = subprocess.run(['grep', '-n', '-E', '0x%x\\b' % va, LST], capture_output=True, text=True).stdout
                refs = [l.split(':', 2)[1].strip() for l in r.splitlines()]
                print('%-50s va=%x xrefs=%s' % (full[:50], va, ' '.join(refs[:12])))
        i = p.b.find(pat, en)
