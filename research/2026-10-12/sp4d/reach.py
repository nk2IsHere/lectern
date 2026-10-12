"""Does function A reach any of targets within depth N? prints call paths. usage: reach.py depth A target1 target2 ..."""
import sys, re
sys.path.insert(0, '/Users/nk2/Desktop/mcsm/research/2026-10-12/sp4')
import fn as F
cache = {}
def calls(addr, mx=4000):
    if addr in cache: return cache[addr]
    out = []
    with open(F.LST, 'rb') as f:
        F.seek(f, addr)
        prev_ret = False; n = 0
        for raw in f:
            m = re.match(r'\s*([0-9a-f]+):\s*(.*)', raw.decode('latin1'))
            if not m: continue
            a = int(m.group(1), 16)
            if a < addr: continue
            ins = re.sub(r'\s*<\.text\+0x[0-9a-f]+>', '', m.group(2)).replace('\t', ' ').strip()
            if prev_ret and ins.startswith('int3'): break
            prev_ret = ins.startswith('ret'); n += 1
            mm = re.match(r'(call|jmp) 0x([0-9a-f]+)$', ins)
            if mm:
                v = int(mm.group(2), 16)
                if 0x401000 <= v < 0xb40000 and (mm.group(1) == 'call' or v < addr or v > addr + 0x3000):
                    out.append((a, v))
            if n > mx: break
    cache[addr] = out
    return out
depth = int(sys.argv[1]); A = int(sys.argv[2], 16); T = set(int(x, 16) for x in sys.argv[3:])
found = []
def dfs(addr, d, path, seen):
    if addr in T:
        found.append(path); return
    if d == 0 or addr in seen: return
    seen.add(addr)
    for site, v in calls(addr):
        dfs(v, d - 1, path + ['%x@%x' % (v, site)], seen)
dfs(A, depth, ['%x' % A], set())
for p in found[:30]: print(' -> '.join(p))
print(len(found), 'paths')
