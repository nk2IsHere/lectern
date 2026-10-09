"""Minimal FSB5 header parser (research only, written from observed bytes +
public format notes). Usage: python3 -I fsb5.py <file.fsb|voice.wav> [...]
"""
import struct
import sys
from collections import Counter

CODECS = {0: 'NONE', 1: 'PCM8', 2: 'PCM16', 3: 'PCM24', 4: 'PCM32', 5: 'PCMFLOAT',
          6: 'GCADPCM', 7: 'IMAADPCM', 8: 'VAG', 9: 'HEVAG', 10: 'XMA', 11: 'MPEG',
          12: 'CELT', 13: 'AT9', 14: 'XWMA', 15: 'VORBIS', 16: 'FADPCM', 17: 'OPUS'}
RATES = [4000, 8000, 11000, 11025, 16000, 22050, 24000, 32000, 44100, 48000, 96000]
CHANS = [1, 2, 6, 8]


def parse(f, base, max_samples_detail=0):
    f.seek(base)
    h = f.read(0x40)
    assert h[:4] == b'FSB5', h[:4]
    ver, nsamp, shs, nts, dsz, codec, w1c = struct.unpack('<7I', h[4:0x20])
    hdr = 0x3c if ver == 1 else 0x40
    info = dict(base=base, version=ver, num_subsongs=nsamp, sample_header_size=shs,
                name_table_size=nts, data_size=dsz, codec=codec, codec_name=CODECS.get(codec),
                word_1c=w1c, word_20=struct.unpack('<I', h[0x20:0x24])[0],
                base_header_size=hdr, total_size=hdr + shs + nts + dsz)
    f.seek(base + hdr)
    sh = f.read(shs)
    names = None
    if nts:
        nt = f.read(nts)
        names = []
        for i in range(nsamp):
            o = struct.unpack('<I', nt[4*i:4*i+4])[0]
            e = nt.find(b'\0', o)
            names.append(nt[o:e].decode('latin1'))
    data_base = base + hdr + shs + nts
    samples = []
    p = 0
    for i in range(nsamp):
        mode = struct.unpack('<Q', sh[p:p+8])[0]
        p += 8
        s = dict(index=i, num_samples=(mode >> 34) & 0x3FFFFFFF,
                 data_offset=((mode >> 7) & 0x07FFFFFF) << 5,
                 channels=CHANS[(mode >> 5) & 3], rate=RATES[(mode >> 1) & 0xF]
                 if ((mode >> 1) & 0xF) < len(RATES) else None, chunks=[])
        if mode & 1:
            while True:
                ef = struct.unpack('<I', sh[p:p+4])[0]
                typ, size, cont = (ef >> 25) & 0x7F, (ef >> 1) & 0xFFFFFF, ef & 1
                payload = sh[p+4:p+4+size]
                ch = dict(type=typ, size=size)
                if typ == 1:
                    s['channels'] = payload[0]
                elif typ == 2:
                    s['rate'] = struct.unpack('<i', payload[:4])[0]
                elif typ == 3:
                    ch['loop'] = struct.unpack('<%di' % (size // 4), payload[:size // 4 * 4])
                elif typ == 11:
                    crc, tsz = struct.unpack('<II', payload[:8])
                    ch['setup_crc'] = crc
                    ch['seek_entries'] = tsz // 8
                    s['setup_crc'] = crc
                ch_payload_head = payload[:8].hex()
                ch['head'] = ch_payload_head
                s['chunks'].append(ch)
                p += 4 + size
                if not cont:
                    break
        if names:
            s['name'] = names[i]
        samples.append(s)
    for i, s in enumerate(samples):
        nxt = samples[i+1]['data_offset'] if i + 1 < nsamp else dsz
        s['stream_size'] = nxt - s['data_offset']
        s['abs_offset'] = data_base + s['data_offset']
    info['samples'] = samples
    info['data_base'] = data_base
    # peek first bytes of each stream (cheap seeks)
    for s in samples:
        f.seek(s['abs_offset'])
        s['first'] = f.read(8)
    return info


def print_summary(info, detail=3):
    keys = ['version', 'num_subsongs', 'sample_header_size', 'name_table_size', 'data_size',
            'codec', 'codec_name', 'word_1c', 'word_20', 'base_header_size', 'total_size']
    print('FSB5 @%s ' % hex(info['base']) + ' '.join('%s=%s' % (k, info[k]) for k in keys))
    S = info['samples']
    print('  rates', dict(Counter(s['rate'] for s in S)), 'channels', dict(Counter(s['channels'] for s in S)))
    print('  chunk types', dict(Counter(c['type'] for s in S for c in s['chunks'])))
    crcs = Counter(s.get('setup_crc') for s in S if 'setup_crc' in s)
    if crcs:
        print('  distinct setup CRCs', len(crcs), ' '.join('%08x:%d' % (k, v) for k, v in crcs.most_common()))
    tot = sum(s['num_samples'] for s in S)
    print('  total sample frames', tot)
    firsts = Counter(s['first'][:2].hex() for s in S)
    print('  first-2-byte patterns', dict(firsts.most_common(6)))
    aligned = Counter(s['data_offset'] % 32 == 0 for s in S)
    print('  data offsets 32-aligned', dict(aligned))
    for s in S[:detail]:
        d = {k: s[k] for k in ('index', 'name', 'num_samples', 'rate', 'channels', 'data_offset',
                                'stream_size') if k in s}
        d['chunks'] = s['chunks']
        d['first8'] = s['first'].hex()
        print('  sample', d)


def main():
    for fn in sys.argv[1:]:
        with open(fn, 'rb') as f:
            info = parse(f, 0)
            f.seek(0, 2)
            print('==', fn.rsplit('/', 1)[-1], 'filesize', f.tell())
            print_summary(info)


if __name__ == '__main__':
    main()
