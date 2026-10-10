"""Map engine Lua function names to their C handler VAs in GameApp.exe.
Registration stubs look like:  mov eax,[g]; push <name VA>; push <fn VA>; push eax; mov ecx,<tbl>; call 0x511850
usage: python3 -I lua_reg_map.py <GameApp.exe> <full_text.asm> [name ...]"""
import sys, re, os
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "visual"))
from pe import PE

p = PE(sys.argv[1])
want = set(sys.argv[3:])
pat = re.compile(r'^\s*([0-9a-f]+):\s*\t(.*)$')
prev = None
out = {}
with open(sys.argv[2]) as f:
    for line in f:
        m = pat.match(line)
        if not m:
            continue
        ins = m.group(2)
        mm = re.match(r'push\s+0x([0-9a-f]+)\s*$', ins.split('<')[0].replace('\t', ' ').strip())
        if mm:
            v = int(mm.group(1), 16)
            if prev is not None:
                name_va, _ = prev
                try:
                    off = p.va2off(name_va)
                    data = p.b[off:off + 80]
                    s = data.split(b'\0', 1)[0]
                    if 3 <= len(s) < 64 and all(32 < c < 127 for c in s) and re.match(rb'^[A-Za-z_][A-Za-z0-9_]*$', s):
                        out.setdefault(s.decode(), v)
                except Exception:
                    pass
            prev = (v, m.group(1))
        else:
            prev = None
for k in sorted(out):
    if not want or k in want:
        print(f"{out[k]:#x}  {k}")
