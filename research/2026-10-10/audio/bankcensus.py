"""One line per bank: FMT versions, top-level chunks, SND/FSB5 summary.
Usage: python3 -I bankcensus.py <dir-of-bank-heads>"""
import sys, os, struct
from collections import Counter
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import fevriff, fsb5
allcrc = Counter()
for fn in sorted(os.listdir(sys.argv[1])):
    p = os.path.join(sys.argv[1], fn)
    with open(p, 'rb') as f:
        f.seek(0, 2); flen = f.tell(); f.seek(0)
        h = f.read(12); rs = struct.unpack('<I', h[4:8])[0]
        out = []
        fevriff.walk(f, 12, min(8 + rs, flen), ['RIFF(FEV )'], out, 1, True)
        top = [(q.split('/')[-1], s) for q, o, s, d in out if d == 1]
        fmt = None; line = []
        for q, o, s, d in out:
            if q.endswith('/FMT '):
                f.seek(o + 8); fmt = struct.unpack('<2I', f.read(8))
        snd = [(o, s) for q, o, s, d in out if q.endswith('/SND ')]
        names = [q.split('/')[-1] for q, o, s, d in out]
        cnt = Counter(names)
        line.append('%s len=%d riff=%d FMT=%s top=%s evnt=%d wav=%d snd=%d' % (
            fn, rs + 8, rs + 8, fmt, [t for t, _ in top], cnt.get('LIST(EVNT)', 0), cnt.get('WAV ', 0), len(snd)))
        for o, s in snd:
            f.seek(o + 8); pre = f.read(64); k = pre.find(b'FSB5')
            info = fsb5.parse(f, o + 8 + k)
            S = info['samples']
            crc = Counter('%08x' % x['setup_crc'] for x in S if 'setup_crc' in x)
            allcrc.update(crc)
            line.append('   FSB5@+%d(abs %% 32 = %d) n=%d codec=%s rates=%s ch=%s crcs=%s chunks=%s named_with_guid=%d' % (
                k, (o + 8 + k) % 32, info['num_subsongs'], info['codec_name'], dict(Counter(x['rate'] for x in S)),
                dict(Counter(x['channels'] for x in S)), dict(crc), dict(Counter(c['type'] for x in S for c in x['chunks'])),
                sum(1 for x in S if '{' in x.get('name', ''))))
    print('\n'.join(line))
print('ALL setup CRCs', dict(allcrc))
