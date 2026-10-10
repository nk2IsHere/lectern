"""For each regenerated Vorbis setup: which sample rates make libvorbisenc emit the same packet
at the recorded (channels, quality)? Uses no game data.

Usage: python3 -I research/2026-10-10/audio/setup_rates.py \
         packages/fmod_bank/tool/gen_vorbis_setups.py packages/fmod_bank/lib/src/vorbis_setups.g.dart
"""
import importlib.util, sys, zlib, pathlib, re
src = pathlib.Path(sys.argv[1]).read_text()
src = src.split('\nhere = pathlib')[0]  # helpers only, no generation run
ns = {}; exec(compile(src, 'gen', 'exec'), ns)
g = pathlib.Path(sys.argv[2]).read_text()
entries = re.findall(r'0x([0-9a-f]{8}): \(\s*channels: (\d),\s*rate: (\d+),\s*quality: (-?[\d.]+)', g)
same = diff = 0
for crc, ch, rate, q in entries:
    out = {}
    for r in (22050, 24000, 32000, 44100, 48000):
        h = ns['setup_packet'](int(ch), r, float(q))
        out[r] = None if h is None else '%08x' % (zlib.crc32(h[2]) & 0xffffffff)
    match = [r for r, c in out.items() if c == crc]
    print(crc, ch, rate, q, 'rates giving this CRC:', match)
