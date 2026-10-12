"""Print the function that contains an address in an llvm-objdump listing
(function start = first instruction after an int3/ret padding run before it).
usage: python3 -I funcat.py <full.asm> <names.tsv|-> <hexaddr>[:maxlines] ...
Output is derived from the exe: redirect it off-repo."""
import sys, re
asm, names_path = sys.argv[1:3]
names = {}
if names_path != '-':
    for line in open(names_path):
        f = line.rstrip('\n').split('\t')
        if len(f) >= 2:
            try: names[int(f[0], 16)] = f[1]
            except ValueError: pass
pat = re.compile(r'^\s*([0-9a-f]+):\s*\t(.*)$')
lines = []
want = [(int(s.split(':')[0], 16), int(s.split(':')[1]) if ':' in s else 400) for s in sys.argv[3:]]
import bisect
# Load the listing once into (addr, text) arrays (large; streaming would be slower for many lookups).
addrs, texts = [], []
with open(asm, 'rb') as f:
    for raw in f:
        m = pat.match(raw.decode('latin1'))
        if m:
            addrs.append(int(m.group(1), 16)); texts.append(re.sub(r'\s*<\.text\+0x[0-9a-f]+>', '', m.group(2)).replace('\t', ' '))
for a, maxl in want:
    i = bisect.bisect_right(addrs, a) - 1
    j = i
    while j > 0 and not texts[j - 1].startswith(('int3', 'ret', 'nop')):
        j -= 1
    start = addrs[j]
    print('==== %x (function %x %s)' % (a, start, names.get(start, '')))
    k = j
    out = 0
    while k < len(texts) and out < maxl:
        t = texts[k]
        if t.startswith('int3'):
            break
        note = ''
        for h in re.findall(r'0x([0-9a-f]{5,8})', t):
            v = int(h, 16)
            if v in names: note += '  ; ' + names[v]
        print('%x: %s%s' % (addrs[k], t, note))
        out += 1; k += 1
