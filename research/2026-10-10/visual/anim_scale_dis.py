# Print a function (or N lines) from a full llvm-objdump listing, with resolved call targets.
# usage: python3 -I anim_scale_dis.py <full.asm> <hexaddr> [maxlines] [--until-ret]
import sys, re, bisect
path, start = sys.argv[1], int(sys.argv[2], 16)
maxl = int(sys.argv[3]) if len(sys.argv) > 3 and not sys.argv[3].startswith('--') else 400
until_ret = '--until-ret' in sys.argv
pat = re.compile(r'^\s*([0-9a-f]+):\s*\t(.*)$')
out = []; on = False
with open(path) as f:
    for line in f:
        m = pat.match(line)
        if not m: continue
        a = int(m.group(1), 16)
        if not on:
            if a < start: continue
            on = True
        ins = re.sub(r'\s*<\.text\+0x[0-9a-f]+>', '', m.group(2)).replace('\t', ' ')
        out.append('%x: %s' % (a, ins))
        if len(out) >= maxl: break
        if until_ret and ins.startswith('ret'): break
print('\n'.join(out))
