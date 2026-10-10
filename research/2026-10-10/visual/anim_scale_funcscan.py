# Split a full llvm-objdump listing into functions (by int3/nop padding after ret/jmp) and report
# functions whose text matches ALL of the given regexes.  usage: anim_scale_funcscan.py <full.asm> <regex>...
import sys, re
path = sys.argv[1]; rxs = [re.compile(r) for r in sys.argv[2:]]
pat = re.compile(r'^\s*([0-9a-f]+):\s*\t(.*)$')
cur = []; start = None; pad = False
def flush():
    if cur and start is not None:
        txt = '\n'.join(cur)
        if all(r.search(txt) for r in rxs): print('%x  (%d insns)' % (start, len(cur)))
with open(path) as f:
    for line in f:
        m = pat.match(line)
        if not m: continue
        ins = m.group(2)
        if ins.startswith('int3'):
            pad = True; continue
        if pad:
            flush(); cur = []; start = int(m.group(1), 16); pad = False
        if start is None: start = int(m.group(1), 16)
        cur.append(ins)
flush()
