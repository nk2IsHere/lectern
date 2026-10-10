# List static-init Symbol globals in GameApp.exe (S1): "push <str VA>; mov ecx, <global>; call 0x43a660".
# usage: python3 -I global_syms.py <exe> <full.asm> [regex]
import sys, re
sys.path.insert(0, __file__.rsplit('/', 1)[0] + '/../../visual')
from pe import PE
p = PE(sys.argv[1]); rx = re.compile(sys.argv[3]) if len(sys.argv) > 3 else None
def s(va):
    o = p.va2off(va)
    if o is None: return None
    e = p.b.find(b'\0', o)
    try: return p.b[o:e].decode('ascii')
    except Exception: return None
pat = re.compile(r'^\s*([0-9a-f]+):\s*\t(.*)$')
w = []
with open(sys.argv[2]) as f:
    for line in f:
        m = pat.match(line)
        if not m: continue
        ins = re.sub(r'\s*<\.text\+0x[0-9a-f]+>', '', m.group(2)).replace('\t', ' ').strip()
        w.append(ins); w = w[-3:]
        if len(w) == 3 and w[2] == 'call 0x43a660':
            a = re.match(r'push 0x([0-9a-f]+)$', w[0]); b = re.match(r'mov ecx, 0x([0-9a-f]+)$', w[1])
            if a and b:
                st = s(int(a.group(1), 16))
                if st is not None and (not rx or rx.search(st)):
                    print('0x%s\t%s' % (b.group(1), st))
