"""Try to regenerate FSB Vorbis setup packets with stock libvorbisenc (ctypes)
and match their CRC32 against setup ids seen in our files.
Usage: python3 -I vorbis_regen.py [crc ...]"""
import ctypes, zlib, sys
venc = ctypes.CDLL('/opt/homebrew/lib/libvorbisenc.dylib')
vorb = ctypes.CDLL('/opt/homebrew/lib/libvorbis.dylib')

class OggPacket(ctypes.Structure):
    _fields_ = [('packet', ctypes.POINTER(ctypes.c_ubyte)), ('bytes', ctypes.c_long),
                ('b_o_s', ctypes.c_long), ('e_o_s', ctypes.c_long),
                ('granulepos', ctypes.c_int64), ('packetno', ctypes.c_int64)]

venc.vorbis_encode_init_vbr.argtypes = [ctypes.c_void_p, ctypes.c_long, ctypes.c_long, ctypes.c_float]

def setup_packet(ch, rate, q):
    vi = ctypes.create_string_buffer(512); vc = ctypes.create_string_buffer(128)
    vd = ctypes.create_string_buffer(4096)
    vorb.vorbis_info_init(vi)
    if venc.vorbis_encode_init_vbr(vi, ch, rate, ctypes.c_float(q)) != 0:
        vorb.vorbis_info_clear(vi); return None
    vorb.vorbis_comment_init(vc)
    vorb.vorbis_analysis_init(vd, vi)
    a, b, c = OggPacket(), OggPacket(), OggPacket()
    vorb.vorbis_analysis_headerout(vd, vc, ctypes.byref(a), ctypes.byref(b), ctypes.byref(c))
    data = ctypes.string_at(c.packet, c.bytes)
    vorb.vorbis_dsp_clear(vd); vorb.vorbis_comment_clear(vc); vorb.vorbis_info_clear(vi)
    return data

targets = set(int(x, 16) for x in sys.argv[1:])
found = {}
seen = {}
for ch in (1, 2):
    for rate in (44100, 48000):
        for i in range(-100, 1001, 1):
            q = i / 1000.0
            d = setup_packet(ch, rate, q)
            if d is None: continue
            crc = zlib.crc32(d) & 0xffffffff
            seen.setdefault(crc, (ch, rate, q, len(d)))
            if crc in targets and crc not in found:
                found[crc] = (ch, rate, q, len(d))
print('distinct setup packets generated', len(seen))
for t in sorted(targets):
    print('%08x' % t, 'MATCH ch=%d rate=%d q=%.3f len=0x%x' % found[t] if t in found else 'no match')
