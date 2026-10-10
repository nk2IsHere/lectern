"""Parse an MCSM S1 t3fxpack stream (after ZCTT inflate): header, shaders, programs.
Layout per TTL T3EffectCache.cpp LoadPackage* (MCSM branch: 3 feature words, no material crc,
2 shader slots per pass). Feature names: see FEATURES comment.
Usage: fxpack.py <pack.t3fxpack> <out.json>"""
import json, struct, sys, zlib

FEATURES = ('TELLTALE_TOOL SKINNING_ON SKINNING_SINGLE BUMP_TEXTURE EMISSIVE_TEXTURE ENV_TEXTURE DETAIL_TEXTURE '
  'DETAIL_BUMP_TEXTURE TOON_DETAIL SHARP_DETAIL_TEXTURE SPECULAR_COLOR_TEXTURE MESH_AMBIENT_OCCLUSION '
  'SUBSURFACE_SCATTERING SPECULAR_GLOSS LGT_TEXTURE STATIC_SHADOW_TEXTURE MESH_GBUFFER_GLOW TOON_ENV TOON_LIGHTING '
  'CARTOON_OUTLINE SCREEN_SPACE_UV VERTEX_COLOR SOFT_DEPTH_TEST PARTICLE_FACING PARTICLE_FACING_3D '
  'PARTICLE_SMOOTH_ANIMATION PARTICLE_VERTEX_TEXTURE PARTICLE_ROTATION_3D PARTICLE_ROTATION_3D_TEXTURE POST_LEVELS '
  'POST_RADIAL_BLUR POST_TONEMAP POST_TONEMAP_INTENSITY POST_TONEMAP_FILMIC POST_TONEMAP_RGB POST_TONEMAP_DOF '
  'POST_VIGNETTE_TINT POST_DEPTH_OF_FIELD_1X POST_DEPTH_OF_FIELD_2X POST_DEPTH_OF_FIELD_3X POST_NEW_DEPTH_OF_FIELD '
  'POST_NEW_DEPTH_OF_FIELD_DEBUG DOF_VIGNETTE BRUSH_OUTLINE BRUSH_DEPTH_OF_FIELD BRUSH_QUALITY_0 BRUSH_QUALITY_1 '
  'VAR_DIFFUSE_LIGHT VAR_SPECULAR_LIGHT VAR_SH VAR_RIM_LIGHT MESH_SPECULAR_ENVIRONMENT VAR_SHADOW VAR_FOG '
  'VAR_COLOR_CORRECTION VAR_CLIP_PLANE ALPHA_TEST VAR_ALPHA MESH_BRUSH VAR_PCF_SAMPLE VAR_SHARP_SHADOWS '
  'VAR_OUTPUT_DEPTH VAR_LINEAR_DEPTH_FETCH VAR_FRAMEBUFFER_FETCH VAR_LINEAR_DEPTHFETCH_BLEND').split()
# Index = (record address - 0xdeda78) / 0x20 in GameApp.exe (fxfeat_slots.py); T3_TECH_HIGH/LOW are not records.

def inflate_zctt(b):
    assert b[:4] == b'ZCTT'
    n = struct.unpack_from('<I', b, 8)[0]
    offs = struct.unpack_from('<%dQ' % (n + 1), b, 12)
    return b''.join(zlib.decompress(b[offs[i]:offs[i + 1]], -15) for i in range(n))

def parse(s):
    magic, ver, nprog, nshd, dataoff = struct.unpack_from('<5I', s, 0)
    assert magic == 0x844FF3C8, hex(magic)
    p = 20
    shaders = []
    for i in range(nshd):
        t, w0, w1, w2, off, size = struct.unpack_from('<6I', s, p); p += 24
        shaders.append({'type': t, 'params': [w0, w1, w2], 'offset': off, 'size': size})
    programs = []
    for i in range(nprog):
        et, f0, f1, f2, q, npass, nsamp = struct.unpack_from('<7I', s, p); p += 28
        samplers = [struct.unpack_from('<3I', s, p + 12 * k) for k in range(nsamp)]; p += 12 * nsamp
        passes = []
        for k in range(npass):
            w = struct.unpack_from('<6I2i', s, p); p += 32
            passes.append({'rs': list(w[:3]), 'rsMask': list(w[3:6]), 'vs': w[6], 'ps': w[7]})
        bits = f0 | (f1 << 32) | (f2 << 64)
        feats = [FEATURES[b] if b < len(FEATURES) else 'BIT%d' % b for b in range(96) if bits >> b & 1]
        programs.append({'effect': et, 'features': feats, 'quality': q, 'samplers': samplers, 'passes': passes})
    assert p <= dataoff, (p, dataoff)
    return {'version': ver, 'headerEnd': p, 'dataOffset': dataoff, 'shaders': shaders, 'programs': programs}

if __name__ == '__main__':
    s = inflate_zctt(open(sys.argv[1], 'rb').read())
    d = parse(s)
    print('version', d['version'], 'programs', len(d['programs']), 'shaders', len(d['shaders']),
          'tables end', d['headerEnd'], 'data at', d['dataOffset'], 'stream', len(s))
    last = d['shaders'][-1]; print('last shader ends', last['offset'] + last['size'])
    json.dump(d, open(sys.argv[2], 'w'))
