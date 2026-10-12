"""Print the listing lines around addresses (N before, M after), annotated like fn.py
(immediates that point at C strings or known Lua bindings are labelled).
usage: python3 -I ctx.py <before> <after> <hexaddr> ...
Research aid (SP4c executor trace); reads the exe listing off-repo."""
import re
import sys
sys.path.insert(0, '/Users/nk2/Desktop/mcsm/research/2026-10-12/sp4')
sys.path.insert(0, '/Users/nk2/Desktop/mcsm/research/2026-10-10/visual')
import fn as F  # noqa: E402  (reuses LST, seek, cstr, known)

LINE = re.compile(r'\s*([0-9a-f]+):\s*(.*)')


def clean(text):
    return re.sub(r'\s*<\.text\+0x[0-9a-f]+>', '', text).replace('\t', ' ').strip()


def note(ins):
    notes = []
    for h in re.findall(r'0x[0-9a-f]{6,8}\b', ins):
        v = int(h, 16)
        if v in F.known:
            notes.append(F.known[v])
        else:
            s = F.cstr(v)
            if s:
                notes.append(repr(s[:60]))
    return ('; ' + ' | '.join(notes)) if notes else ''


before, after = int(sys.argv[1]), int(sys.argv[2])
for h in sys.argv[3:]:
    a = int(h, 16)
    with open(F.LST, 'rb') as f:
        F.seek(f, max(a - before * 8 - 64, 0x401000))
        buf = []
        for raw in f:
            m = LINE.match(raw.decode('latin1'))
            if not m:
                continue
            x, ins = int(m.group(1), 16), clean(m.group(2))
            buf.append('%x: %-50s %s' % (x, ins, note(ins)))
            if x < a:
                continue
            out = buf[max(0, len(buf) - 1 - before):]
            while len(out) < before + 1 + after:
                raw = f.readline()
                if not raw:
                    break
                m = LINE.match(raw.decode('latin1'))
                if m:
                    ins = clean(m.group(2))
                    out.append('%s: %-50s %s' % (m.group(1), ins, note(ins)))
            print('==== %s' % h)
            print('\n'.join(out))
            break
