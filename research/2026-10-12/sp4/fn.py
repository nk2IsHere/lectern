"""Print one function of S1 GameApp.exe from the full .text listing, annotated:
immediates that point at C strings are shown as "string", call targets that are
Lua bindings / known vtables are named.

usage: python3 -I fn.py <hexaddr> [maxlines] [--to <hexaddr>]
Research aid (SP4 flow trace); reads the exe listing off-repo.
"""
import os, re, sys
sys.path.insert(0, '/Users/nk2/Desktop/mcsm/research/2026-10-10/visual')
from pe import PE

LST = '/Volumes/external/mcsm-data/research/2026-10-10/anim-translation/full_text.asm'
BIND = '/Volumes/external/mcsm-data/research/2026-10-12/sp4/lua_bindings.tsv'
NAMES = '/Volumes/external/mcsm-data/research/2026-10-12/sp4/fn_names.tsv'
p = PE('/Users/nk2/Desktop/mcsm/s1/GameApp.exe')
known = {}
for path in (BIND, NAMES):
    if os.path.exists(path):
        for ln in open(path):
            parts = ln.rstrip('\n').split('\t')
            if len(parts) >= 2 and parts[1].startswith('0x'):
                known[int(parts[1], 16)] = parts[0]


def cstr(va):
    off = p.va2off(va)
    if off is None or off >= len(p.b):
        return None
    end = p.b.find(b'\0', off, off + 200)
    s = p.b[off:end] if end > off else b''
    if len(s) < 3 or any(c < 32 or c > 126 for c in s):
        return None
    return s.decode('latin1')


def seek(f, addr):
    lo, hi = 0, os.path.getsize(LST)
    while hi - lo > 4096:
        mid = (lo + hi) // 2
        f.seek(mid)
        f.readline()
        while True:
            ln = f.readline()
            m = re.match(rb'\s*([0-9a-f]+):', ln)
            if m or not ln:
                break
        if not ln or int(m.group(1), 16) >= addr:
            hi = mid
        else:
            lo = mid
    f.seek(lo)
    f.readline()


def fstart(addr):
    """Start of the function containing addr: the last 'push ebp' that follows
    int3/ret padding at or before addr."""
    best = None
    with open(LST, 'rb') as f:
        seek(f, max(addr - 0x3000, 0x401000))
        prev = ''
        for raw in f:
            m = re.match(r'\s*([0-9a-f]+):\s*(.*)', raw.decode('latin1'))
            if not m:
                continue
            a = int(m.group(1), 16)
            if a > addr:
                break
            ins = m.group(2).replace('\t', ' ').strip()
            if ins.startswith('push ebp') and (prev.startswith('int3') or prev.startswith('ret')):
                best = a
            prev = ins
    return best


def main():
    if sys.argv[1] == '--start':
        for h in sys.argv[2:]:
            s = fstart(int(h, 16))
            print('%s in %s' % (h, ('%x' % s) if s else '?'))
        return
    addr = int(sys.argv[1], 16)
    maxl = int(sys.argv[2]) if len(sys.argv) > 2 and not sys.argv[2].startswith('--') else 400
    stop = int(sys.argv[sys.argv.index('--to') + 1], 16) if '--to' in sys.argv else None
    with open(LST, 'rb') as f:
        seek(f, addr)
        n = 0
        started = False
        prev_ret = False
        for raw in f:
            ln = raw.decode('latin1').rstrip()
            m = re.match(r'\s*([0-9a-f]+):\s*(.*)', ln)
            if not m:
                continue
            a = int(m.group(1), 16)
            if a < addr:
                continue
            started = True
            ins = re.sub(r'\s*<\.text\+0x[0-9a-f]+>', '', m.group(2)).replace('\t', ' ').strip()
            if stop and a >= stop:
                break
            if stop is None and prev_ret and ins.startswith('int3'):
                break
            notes = []
            for h in re.findall(r'0x[0-9a-f]{6,8}\b', ins):
                v = int(h, 16)
                if v in known:
                    notes.append(known[v])
                else:
                    s = cstr(v)
                    if s:
                        notes.append(repr(s[:70]))
            print('%x: %-55s %s' % (a, ins, ('; ' + ' | '.join(notes)) if notes else ''))
            prev_ret = ins.startswith('ret')
            n += 1
            if n >= maxl:
                break


if __name__ == '__main__':
    main()
