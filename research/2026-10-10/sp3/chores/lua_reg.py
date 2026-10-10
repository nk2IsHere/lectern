# List Lua C-function registrations in GameApp.exe (S1): static-init stubs of the form
#   mov eax,[g]; push <name VA>; push <fn VA>; push eax; mov ecx,<slot>; call 0x511850
# usage: python3 -I lua_reg.py <exe> <full.asm> [regex]
import sys, re
sys.path.insert(0, __file__.rsplit('/', 1)[0] + '/../../visual')
from pe import PE
p = PE(sys.argv[1]); asm = sys.argv[2]; rx = re.compile(sys.argv[3]) if len(sys.argv) > 3 else None
pat = re.compile(r'^\s*([0-9a-f]+):\s*\t(.*)$')
def cstr(va):
    off = p.va2off(va)
    if off is None: return None
    e = p.b.find(b'\0', off)
    try: return p.b[off:e].decode('ascii')
    except Exception: return None
win = []
with open(asm) as f:
    for line in f:
        m = pat.match(line)
        if not m: continue
        a = int(m.group(1), 16); ins = m.group(2).replace('\t', ' ')
        win.append((a, ins)); win = win[-6:]
        if 'call' in ins and '0x511850' in ins and len(win) >= 5:
            w = [x[1] for x in win]
            mn = re.match(r'push\s+0x([0-9a-f]+)', w[-5].strip()); mf = re.match(r'push\s+0x([0-9a-f]+)', w[-4].strip())
            if mn and mf:
                name = cstr(int(mn.group(1), 16))
                if name and (not rx or rx.search(name)):
                    print('%s\t0x%s\t(stub 0x%x)' % (name, mf.group(1), win[-5][0]))
