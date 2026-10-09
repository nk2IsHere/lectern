"""Census of FSB5 voice files: codec/rate/channels/setup-crc/extra chunk types.
Usage: python3 -I census.py <dir>"""
import sys, os
from collections import Counter
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import fsb5
c = Counter(); crc = Counter(); chunks = Counter(); w1c = Counter(); bad = []
dur = []
for fn in sorted(os.listdir(sys.argv[1])):
    p = os.path.join(sys.argv[1], fn)
    with open(p, 'rb') as f:
        if f.read(4) != b'FSB5':
            bad.append(fn); continue
        info = fsb5.parse(f, 0)
        f.seek(0, 2); sz = f.tell()
    s = info['samples'][0]
    c[(info['codec_name'], s['rate'], s['channels'], info['num_subsongs'], info['version'])] += 1
    w1c[(info['word_1c'], info['word_20'])] += 1
    if 'setup_crc' in s: crc['%08x' % s['setup_crc']] += 1
    chunks[tuple(ch['type'] for ch in s['chunks'])] += 1
    if info['total_size'] != sz: bad.append(fn + ' size-mismatch')
    dur.append(s['num_samples'] / s['rate'])
print('files', sum(c.values()), 'non-FSB5/bad', len(bad), bad[:5])
print('codec/rate/ch/subsongs/version', c.most_common())
print('words 0x1c/0x20', w1c.most_common())
print('setup crcs', crc.most_common())
print('extra chunk type tuples', chunks.most_common())
dur.sort(); print('duration s min/median/max', round(dur[0],2), round(dur[len(dur)//2],2), round(dur[-1],2))
