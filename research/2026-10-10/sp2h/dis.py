# Print functions from a full llvm-objdump listing of GameApp.exe, with call targets named from a
# names file (addr<TAB>name lines) and push/mov immediates resolved to ASCII strings in the PE.
# usage: python3 -I dis.py <exe> <full.asm> <names.tsv|-> <hexaddr>[:maxlines] ...
# Stops at the first `ret` after the last forward branch target (simple function-end heuristic).
# Side effect: caches a line index in $DIS_IDX (default <full.asm>.idx); delete it when done.
import sys, re, struct, bisect, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)) + '/../visual')
from pe import PE

exe, asm, names_path = sys.argv[1:4]
p = PE(exe)
names = {}
if names_path != '-':
    for line in open(names_path):
        f = line.rstrip('\n').split('\t')
        if len(f) >= 2:
            try: names[int(f[0], 16)] = f[1]
            except ValueError: pass

idx_path = os.environ.get('DIS_IDX', asm + '.idx')
pat = re.compile(r'^\s*([0-9a-f]+):\s*\t(.*)$')
if not os.path.exists(idx_path):
    # every 512th instruction: (addr, byte offset)
    out = []
    with open(asm, 'rb') as f:
        n = 0; off = 0
        for line in f:
            m = pat.match(line.decode('latin1'))
            if m:
                if n % 512 == 0: out.append((int(m.group(1), 16), off))
                n += 1
            off += len(line)
    with open(idx_path, 'wb') as f:
        for a, o in out: f.write(struct.pack('<IQ', a, o))
raw = open(idx_path, 'rb').read()
idx = [struct.unpack_from('<IQ', raw, i) for i in range(0, len(raw), 12)]
keys = [a for a, _ in idx]

def cstr(va):
    off = p.va2off(va)
    if off is None: return None
    e = p.b.find(b'\0', off)
    if e < 0 or e - off > 200 or e - off < 2: return None
    s = p.b[off:e]
    if all(32 <= c < 127 for c in s): return s.decode()
    return None

def dump(start, maxl):
    i = max(bisect.bisect_right(keys, start) - 1, 0)
    lines = []
    far = start
    with open(asm, 'rb') as f:
        f.seek(idx[i][1])
        for line in f:
            m = pat.match(line.decode('latin1'))
            if not m: continue
            a = int(m.group(1), 16)
            if a < start: continue
            ins = re.sub(r'\s*<\.text\+0x[0-9a-f]+>', '', m.group(2)).replace('\t', ' ').strip()
            ins = re.sub(r'\s+', ' ', ins)
            note = []
            for h in re.findall(r'0x([0-9a-f]{6,8})', ins):
                v = int(h, 16)
                if v in names: note.append(names[v])
                else:
                    s = cstr(v)
                    if s: note.append(repr(s))
            mj = re.match(r'(j\w+|call) 0x([0-9a-f]+)$', ins)
            if mj and mj.group(1) != 'call':
                t = int(mj.group(2), 16)
                if t > far: far = t
            lines.append('%x: %s%s' % (a, ins, ('    ; ' + ', '.join(note)) if note else ''))
            if len(lines) >= maxl: break
            if (ins.startswith('ret') or ins.startswith('jmp')) and a >= far: break
    return lines

for spec in sys.argv[4:]:
    a, _, n = spec.partition(':')
    print('==== %s %s' % (a, names.get(int(a, 16), '')))
    print('\n'.join(dump(int(a, 16), int(n) if n else 1500)))
