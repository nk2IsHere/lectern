#!/usr/bin/env python3
"""Parse S2's t3fxpack (Minecraft2.exe's effect cache packs) and index shaders and programs.

Layout from the exe's loader [EXE2 0x1408ecb80, 0x1408ec9b0, 0x1408ed840]:
  header  u32 magic 0x844ff3c8, u32 version 157, u32 programCount, u32 shaderCount, u32 headerSize
  shaders shaderCount x {u32 type, u32 usage[4], u32 offset, u32 size}            (28 bytes)
  program {u32 effect, u32 features[3], u64 materialCrc, u32 quality, u32 passCount,
           u32 samplerCount, samplerCount x u32[3],
           passCount x (u32 state[3], u32 stateMask[3], i32 shader[3])          (9 words)
                    or (u32 state[3], i32 shader)  for effects of kind 5        (4 words)}
  data    the shader blobs (DXBC) at their offsets.
Feature bits 0..51 are the effect's static features, bits 52..82 its dynamic ones (0x1408ecff0).

Usage:
  fxpack_s2.py inflate <pack.t3fxpack> <out.bin>         inflate the ZCTT container
  fxpack_s2.py index <stream.bin> <out.json>             write header, shader and program tables
  fxpack_s2.py dump <stream.bin> <shader index> <out>    write one shader's DXBC blob
"""
import json
import struct
import sys
import zlib

MAGIC = 0x844FF3C8
# Effects of kind 5 (compute) carry one shader per pass; their ids are 151-176 except 173, FX_BokehRaster
# (the effect table built by 0x140127f50, +0x24 = 5) [EXE2 0x140127f50, 0x1408ecf8f].
ONE_SHADER_KINDS = set(range(151, 177)) - {173}


def inflate_zctt(b):
    assert b[:4] == b'ZCTT', b[:4]
    n = struct.unpack_from('<I', b, 8)[0]
    offs = struct.unpack_from('<%dQ' % (n + 1), b, 12)
    return b''.join(zlib.decompress(b[offs[i]:offs[i + 1]], -15) for i in range(n))


def parse(s, one_shader_effects):
    magic, ver, nprog, nshd, hsize = struct.unpack_from('<5I', s, 0)
    assert magic == MAGIC, hex(magic)
    p = 20
    shaders = []
    for _ in range(nshd):
        t, u0, u1, u2, u3, off, size = struct.unpack_from('<7I', s, p)
        p += 28
        shaders.append({'type': t, 'usage': [u0, u1, u2, u3], 'offset': off, 'size': size})
    programs = []
    for _ in range(nprog):
        eff, f0, f1, f2, crc, q, npass, nsamp = struct.unpack_from('<4IQ3I', s, p)
        p += 36
        samplers = [list(struct.unpack_from('<3I', s, p + 12 * k)) for k in range(nsamp)]
        p += 12 * nsamp
        passes = []
        for _ in range(npass):
            if eff in one_shader_effects:
                w = struct.unpack_from('<3Ii', s, p)
                p += 16
                passes.append({'state': list(w[:3]), 'shaders': [w[3]]})
            else:
                w = struct.unpack_from('<6I3i', s, p)
                p += 36
                passes.append({'state': list(w[:3]), 'stateMask': list(w[3:6]), 'shaders': list(w[6:])})
        bits = f0 | (f1 << 32) | (f2 << 64)
        programs.append({'effect': eff, 'features': bits & ((1 << 52) - 1), 'dynamic': bits >> 52,
                         'materialCrc': crc, 'quality': q, 'samplers': samplers, 'passes': passes})
    return {'version': ver, 'headerSize': hsize, 'tablesEnd': p, 'shaders': shaders, 'programs': programs}


def main():
    cmd = sys.argv[1]
    if cmd == 'inflate':
        open(sys.argv[3], 'wb').write(inflate_zctt(open(sys.argv[2], 'rb').read()))
        return
    s = open(sys.argv[2], 'rb').read()
    if cmd == 'index':
        d = parse(s, ONE_SHADER_KINDS)
        assert d['tablesEnd'] == d['headerSize'], (d['tablesEnd'], d['headerSize'])
        print('version', d['version'], 'programs', len(d['programs']), 'shaders', len(d['shaders']))
        json.dump(d, open(sys.argv[3], 'w'))
    elif cmd == 'dump':
        k = int(sys.argv[3])
        t, u0, u1, u2, u3, off, size = struct.unpack_from('<7I', s, 20 + 28 * k)
        open(sys.argv[4], 'wb').write(s[off:off + size])


if __name__ == '__main__':
    main()
