"""ctypes helpers around Homebrew libvorbis 1.3.7 (research only)."""
import ctypes
import zlib

venc = ctypes.CDLL('/opt/homebrew/lib/libvorbisenc.dylib')
vorb = ctypes.CDLL('/opt/homebrew/lib/libvorbis.dylib')


class OggPacket(ctypes.Structure):
    _fields_ = [('packet', ctypes.POINTER(ctypes.c_ubyte)), ('bytes', ctypes.c_long),
                ('b_o_s', ctypes.c_long), ('e_o_s', ctypes.c_long),
                ('granulepos', ctypes.c_int64), ('packetno', ctypes.c_int64)]


venc.vorbis_encode_init_vbr.argtypes = [ctypes.c_void_p, ctypes.c_long, ctypes.c_long, ctypes.c_float]
vorb.vorbis_packet_blocksize.restype = ctypes.c_long


def setup_packet(ch, rate, q):
    vi = ctypes.create_string_buffer(512)
    vc = ctypes.create_string_buffer(128)
    vd = ctypes.create_string_buffer(4096)
    vorb.vorbis_info_init(vi)
    if venc.vorbis_encode_init_vbr(vi, ch, rate, ctypes.c_float(q)) != 0:
        vorb.vorbis_info_clear(vi)
        return None
    vorb.vorbis_comment_init(vc)
    vorb.vorbis_analysis_init(vd, vi)
    a, b, c = OggPacket(), OggPacket(), OggPacket()
    vorb.vorbis_analysis_headerout(vd, vc, ctypes.byref(a), ctypes.byref(b), ctypes.byref(c))
    data = ctypes.string_at(c.packet, c.bytes)
    vorb.vorbis_dsp_clear(vd)
    vorb.vorbis_comment_clear(vc)
    vorb.vorbis_info_clear(vi)
    return data


_cache = {}


def find_setup(crc, ch):
    if crc in _cache:
        return _cache[crc]
    for rate in (44100, 48000):
        for i in range(-100, 1001):
            d = setup_packet(ch, rate, i / 1000.0)
            if d is None:
                continue
            c = zlib.crc32(d) & 0xFFFFFFFF
            _cache.setdefault(c, d)
            if c == crc:
                return d
    return None


def _pkt(data, n, bos=0):
    buf = ctypes.create_string_buffer(data, len(data))
    op = OggPacket()
    op.packet = ctypes.cast(buf, ctypes.POINTER(ctypes.c_ubyte))
    op.bytes = len(data)
    op.b_o_s = bos
    op.packetno = n
    return op, buf


class Synth:
    def __init__(self, headers):
        self.vi = ctypes.create_string_buffer(512)
        self.vc = ctypes.create_string_buffer(128)
        vorb.vorbis_info_init(self.vi)
        vorb.vorbis_comment_init(self.vc)
        for n, h in enumerate(headers):
            op, keep = _pkt(h, n, 1 if n == 0 else 0)
            r = vorb.vorbis_synthesis_headerin(self.vi, self.vc, ctypes.byref(op))
            if r != 0:
                raise RuntimeError('headerin %d failed: %d' % (n, r))

    def blocksize(self, pk):
        op, keep = _pkt(pk, 3)
        return vorb.vorbis_packet_blocksize(self.vi, ctypes.byref(op))
