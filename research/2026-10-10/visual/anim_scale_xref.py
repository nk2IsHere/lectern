# Find a C string's VA(s) in GameApp.exe and list code lines in the full listing that reference that VA as an immediate/disp.
# usage: python3 -I anim_scale_xref.py <exe> <full.asm> <string-or-0xVA> [...]
import sys, re
sys.path.insert(0, __file__.rsplit('/',1)[0])
from pe import PE
p = PE(sys.argv[1]); asm = sys.argv[2]
targets = {}
for s in sys.argv[3:]:
    if s.startswith('0x'):
        targets[int(s, 16)] = s; continue
    for off in p.find_all(b'\x00' + s.encode() + b'\x00'):
        targets[p.off2va(off+1)] = s
for va, s in targets.items(): print('# %r at %#x' % (s, va))
rx = re.compile('|'.join('0x%x\\b' % va for va in targets))
pat = re.compile(r'^\s*([0-9a-f]+):\s*\t(.*)$')
with open(asm) as f:
    for line in f:
        if rx.search(line):
            m = pat.match(line)
            if m: print('%s: %s' % (m.group(1), re.sub(r'\s*<\.text\+0x[0-9a-f]+>', '', m.group(2)).replace('\t', ' ')))
