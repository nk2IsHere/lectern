"""Extract GameApp.exe's Lua C-function registration table from an llvm-objdump
listing: static initialisers of the form
    mov eax, [g]; push <name string VA>; push <C function VA>; push eax; mov ecx, <obj>; call <register>
Prints name<TAB>function VA<TAB>register-call VA, one per line (facts about the exe, no game text).

usage: python3 -I lua_reg_table.py <GameApp.exe> <full_text.asm> [register_fn_hex=511850]
"""
import sys, os, re
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "2026-10-10", "visual"))
from pe import PE

exe, asm = sys.argv[1:3]
reg_fn = int(sys.argv[3], 16) if len(sys.argv) > 3 else 0x511850
p = PE(exe)
pat = re.compile(r"^\s*([0-9a-f]+):\s*\t(\S+)\s*(.*)$")


def cstr(va):
    off = p.va2off(va)
    if off is None:
        return None
    e = p.b.find(b"\0", off)
    if e < 0 or e - off > 120 or e == off:
        return None
    s = p.b[off:e]
    if all(32 < c < 127 for c in s):
        return s.decode()
    return None


window = []
seen = {}
with open(asm, "rb") as f:
    for raw in f:
        m = pat.match(raw.decode("latin1"))
        if not m:
            continue
        a, mn, ops = int(m.group(1), 16), m.group(2), m.group(3)
        window.append((a, mn, ops))
        if len(window) > 6:
            window.pop(0)
        if mn == "call" and ops.startswith("0x%x" % reg_fn):
            pushes = [w for w in window if w[1] == "push" and w[2].startswith("0x")]
            if len(pushes) >= 2:
                name = cstr(int(pushes[-2][2].split()[0], 16))
                fn = int(pushes[-1][2].split()[0], 16)
                if name:
                    seen.setdefault(name, (fn, a))
for name in sorted(seen):
    fn, a = seen[name]
    print("%s\t%x\t%x" % (name, fn, a))
