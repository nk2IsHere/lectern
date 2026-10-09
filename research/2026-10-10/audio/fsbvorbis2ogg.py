"""Lossless remux of an FSB5 Vorbis sample into an Ogg Vorbis file (research).

Setup packet: regenerated with stock libvorbisenc 1.3.7 (no FMOD-derived
data); id/comment headers synthesized; audio packets copied from the FSB
([u16le size][packet] ... terminated by size 0 / end of stream).
Granule positions computed with libvorbis's vorbis_packet_blocksize.

Usage: python3 -I fsbvorbis2ogg.py <in.fsb/.wav/.bank> <out.ogg> [subsong_index] [fsb_base_offset]
"""
import ctypes
import os
import struct
import sys
import zlib

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import fsb5  # noqa: E402
import vorbis_regen_lib as vr  # noqa: E402

# ---- Ogg page writer (CRC: poly 0x04C11DB7, init 0, no reflection) ----
_T = []
for i in range(256):
    r = i << 24
    for _ in range(8):
        r = ((r << 1) ^ 0x04C11DB7) if r & 0x80000000 else (r << 1)
    _T.append(r & 0xFFFFFFFF)


def ogg_crc(b):
    c = 0
    for x in b:
        c = ((c << 8) & 0xFFFFFFFF) ^ _T[((c >> 24) & 0xFF) ^ x]
    return c


def page(serial, seq, granule, packets, htype):
    lace = bytearray()
    for p in packets:
        n = len(p)
        while n >= 255:
            lace.append(255)
            n -= 255
        lace.append(n)
    hdr = struct.pack('<4sBBqIIIB', b'OggS', 0, htype, granule, serial, seq, 0, len(lace)) + bytes(lace)
    body = b''.join(packets)
    crc = ogg_crc(hdr + body)
    return hdr[:22] + struct.pack('<I', crc) + hdr[26:] + body


def id_header(ch, rate):
    # blocksizes byte: low nibble = log2(short=256)=8, high nibble = log2(long=2048)=11
    return (b'\x01vorbis' + struct.pack('<IBI', 0, ch, rate) + struct.pack('<iii', 0, 0, 0)
            + bytes([(11 << 4) | 8, 1]))


def comment_header():
    vendor = b'fsb5-remux-research'
    return b'\x03vorbis' + struct.pack('<I', len(vendor)) + vendor + struct.pack('<I', 0) + b'\x01'


def main():
    src, dst = sys.argv[1], sys.argv[2]
    idx = int(sys.argv[3]) if len(sys.argv) > 3 else 0
    base = int(sys.argv[4], 0) if len(sys.argv) > 4 else 0
    with open(src, 'rb') as f:
        info = fsb5.parse(f, base)
        s = info['samples'][idx]
        f.seek(s['abs_offset'])
        data = f.read(s['stream_size'])
    assert info['codec_name'] == 'VORBIS'
    ch, rate, crc = s['channels'], s['rate'], s['setup_crc']
    setup = vr.find_setup(crc, ch)
    assert setup is not None, 'setup %08x not regenerated' % crc
    assert zlib.crc32(setup) & 0xFFFFFFFF == crc
    idh, cmh = id_header(ch, rate), comment_header()
    vi = vr.Synth([idh, cmh, setup])
    # split FSB packets
    pkts = []
    p = 0
    while p + 2 <= len(data):
        n = struct.unpack('<H', data[p:p+2])[0]
        if n == 0 or n == 0xFFFF:
            break
        pkts.append(data[p+2:p+2+n])
        p += 2 + n
    serial = zlib.crc32(dst.encode()) & 0x7FFFFFFF
    out = bytearray()
    out += page(serial, 0, 0, [idh], 0x02)
    out += page(serial, 1, 0, [cmh, setup], 0x00)
    seq = 2
    gran = 0
    prev = None
    cur_page = []
    cur_bytes = 0
    total = s['num_samples']
    for i, pk in enumerate(pkts):
        bs = vi.blocksize(pk)
        if prev is not None:
            gran += prev // 4 + bs // 4
        prev = bs
        cur_page.append(pk)
        cur_bytes += len(pk)
        last = i == len(pkts) - 1
        if cur_bytes > 4000 or last:
            g = min(gran, total) if not last else total
            out += page(serial, seq, g, cur_page, 0x04 if last else 0x00)
            seq += 1
            cur_page = []
            cur_bytes = 0
    with open(dst, 'wb') as o:
        o.write(out)
    print('%s: subsong %d ch=%d rate=%d setup=%08x packets=%d stream_bytes_used=%d/%d '
          'computed_granule=%d header_samples=%d -> %s (%d bytes)' % (
              os.path.basename(src), idx, ch, rate, crc, len(pkts), p, len(data), gran, total,
              os.path.basename(dst), len(out)))


if __name__ == '__main__':
    main()
