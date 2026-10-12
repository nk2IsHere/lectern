"""Print MetaMemberDescription offsets: for each member-name string VA, find the static
initialiser `mov dword ptr [desc], <nameVA>` in the S1 GameApp.exe listing and print the
next store to [desc+4] (the member offset) or [desc+8].
usage: python3 -I members.py <nameStrVA-hex> ...
Research aid (SP4c executor trace); reads the exe listing off-repo."""
import re, subprocess, sys
LST = '/Volumes/external/mcsm-data/research/2026-10-10/anim-translation/full_text.asm'
for h in sys.argv[1:]:
    h = h.lower().replace('0x', '')
    pat = 'dword ptr \\[0x[0-9a-f]*\\], 0x%s$' % h
    out = subprocess.run(['grep', '-A6', pat, LST], capture_output=True, text=True).stdout
    for blk in out.split('--'):
        lines = blk.strip().splitlines()
        if not lines:
            continue
        m = re.search(r'dword ptr \[0x([0-9a-f]+)\], 0x' + h, lines[0])
        if not m:
            continue
        desc = int(m.group(1), 16)
        for ln in lines[1:]:
            m2 = re.search(r'dword ptr \[0x([0-9a-f]+)\], (0x[0-9a-f]+|\d+)$', ln)
            if m2 and int(m2.group(1), 16) in (desc + 4, desc + 8):
                print('%s desc=%#x +%d = %s' % (h, desc, int(m2.group(1), 16) - desc, m2.group(2)))
