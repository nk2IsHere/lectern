"""Map every engine Lua function name in S1 GameApp.exe to its C entry point.

The exe registers each binding in a tiny static initializer:
    mov eax,[0xdaa980]; push <name VA>; push <fn VA>; push eax; mov ecx,<static>; call 0x511850
This scans the full .text listing for that pattern and prints "name fnVA static".

usage: python3 -I lua_bindings.py [names...]   (no names: all, as TSV)
Research aid (SP4 flow trace); reads the exe listing off-repo.
"""
import re, sys
sys.path.insert(0, '/Users/nk2/Desktop/mcsm/research/2026-10-10/visual')
from pe import PE

LST = '/Volumes/external/mcsm-data/research/2026-10-10/anim-translation/full_text.asm'
REG = '0x511850'
p = PE('/Users/nk2/Desktop/mcsm/s1/GameApp.exe')


def cstr(va):
    off = p.va2off(va)
    if off is None:
        return None
    end = p.b.find(b'\0', off)
    s = p.b[off:end]
    if not s or any(c < 32 or c > 126 for c in s):
        return None
    return s.decode('latin1')


def scan():
    out = {}
    win = []
    with open(LST, 'rb') as f:
        for raw in f:
            ln = raw.decode('latin1')
            win.append(ln)
            if len(win) > 8:
                win.pop(0)
            if 'call\t' + REG not in ln:
                continue
            pushes = [re.search(r'push\t(0x[0-9a-f]+)\b', w) for w in win[:-1]]
            pushes = [int(m.group(1), 16) for m in pushes if m]
            st = re.search(r'mov\tecx, (0x[0-9a-f]+)', ''.join(win[-3:]))
            if len(pushes) < 2:
                continue
            name, fn = cstr(pushes[-2]), pushes[-1]
            if name:
                out[name] = (fn, int(st.group(1), 16) if st else 0)
    return out


if __name__ == '__main__':
    m = scan()
    want = sys.argv[1:]
    for k in (want or sorted(m)):
        if k in m:
            print('%s\t%#x\t%#x' % (k, m[k][0], m[k][1]))
        else:
            print('%s\t-' % k)
