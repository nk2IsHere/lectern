#!/usr/bin/env python3
"""Reader and structure dump for Minecraft: Story Mode Season 2 `.enl` files (EnlightenData).

Usage:  python3 -I enl_reader.py <file-or-dir> [...]

Walks every .enl given (or every .enl in a directory), checks every layout fact
that docs/formats/s2/enlighten.md records, and prints a per-file structure summary
plus a totals line. Exit code 1 if any file fails. Stdlib only.

Layers (see docs/formats/s2/enlighten.md):
  MSV6 meta stream -> EnlightenData {EnlightenSignature, String name,
  DCArray<EnlightenSystemData>, DCArray<EnlightenProbeData>}
  -> per system four Enlighten blobs (RadSystemCore, InputWorkspace,
  ClusterAlbedoWorkspaceMaterialData, PrecomputedVisibilityData), per probe set
  one RadProbeSetCore blob.
A blob is the Enlighten object's struct image (pointers stale) followed by its
non-empty data blocks, each starting at the next 16-byte boundary
(Minecraft2.exe fix-ups 0x1401f9740, 0x1401f9590, 0x1401f9640, 0x1401e4b80).
"""
import os
import struct
import sys

# ---------------------------------------------------------------- helpers


class EnlError(Exception):
    pass


def check(cond, msg):
    if not cond:
        raise EnlError(msg)


def u16(d, o):
    return struct.unpack_from('<H', d, o)[0]


def u32(d, o):
    return struct.unpack_from('<I', d, o)[0]


def u64(d, o):
    return struct.unpack_from('<Q', d, o)[0]


def f32s(d, o, n):
    return struct.unpack_from('<%df' % n, d, o)


def align16(x):
    return (x + 15) & ~15


_P = 0x42F0E1EBA9EA3693
_M = (1 << 64) - 1
_T = []
for _i in range(256):
    _c = _i << 56
    for _ in range(8):
        _c = ((_c << 1) ^ _P) & _M if _c >> 63 else (_c << 1) & _M
    _T.append(_c)


def crc64(s):
    """CRC-64/ECMA-182 of the lowercased string (Telltale Symbol / type CRC)."""
    c = 0
    for b in s.lower().encode('latin1'):
        c = (_T[((c >> 56) ^ b) & 0xff] ^ (c << 8)) & _M
    return c


CLASS_NAMES = {crc64(n): n for n in (
    'EnlightenData', 'EnlightenSignature', 'EnlightenSystemData', 'EnlightenProbeData',
    'String', 'Symbol', 'int', 'uint', 'unsigned__int64', 'DCArray<EnlightenSystemData>',
    'DCArray<EnlightenProbeData>', 'BinaryBuffer')}

# Data block type ids (RadDataBlock::m_DataType, u16 at +0xc of a block record).
# Names from the exe's validator messages where it names the block [EXE]; others descriptive.
BLOCK_NAMES = {
    1: 'RadiosityPrecomp',          # RadSystemCore+0x30, 'GESG' v0x25 (0x140b0c7b0)
    4: 'InputWorkspacePrecomp',     # InputWorkspace+0x10, 'GEIW' at +0x20 (0x140b0c530)
    6: 'ClusterMaterials',          # ClusterAlbedoWorkspaceMaterialData+0x10 (0x140b0a780)
    8: 'MaterialGuids',             # ClusterAlbedoWorkspaceMaterialData+0x20 (0x140b0a860)
    15: 'ProjectedPointData',       # InputWorkspace+0x20, magic 0x83642912 v1 (0x140b0c530)
    17: 'OctreeData',               # RadProbeSetCore+0xa0 (IsOctreeProbeSet 0x140b15840)
    22: 'ClusterNormals?',          # InputWorkspace+0x30: 16 + 16*clusters bytes
    23: 'ClusterPositions?',        # InputWorkspace+0x40: 16 + 32*clusters bytes
    24: 'EntireProbeSetPrecomp',    # RadProbeSetCore+0x90, 'GESH' v0x27 (0x140b174f0, 0x140b16ee0)
    27: 'ResamplingData?',          # RadSystemCore+0x50, 'GERD' v2 (ResamplingData validator 0x140b0c8a0)
}


def read_blocks(blob, header_size, offsets, name):
    """Carve the data blocks of a blob: records {u64 ptr, u32 len, u16 type, u16 flag} at
    `offsets`; each non-empty block's data starts at the next 16-byte boundary."""
    check(len(blob) >= header_size, '%s: blob shorter than header' % name)
    pos = header_size
    out = []
    for o in offsets:
        ptr = u64(blob, o)
        ln, typ, flag = struct.unpack_from('<IHH', blob, o + 8)
        if ln > 0:
            pos = align16(pos)
            check(pos + ln <= len(blob), '%s: block at +0x%x overruns blob' % (name, o))
            data = blob[pos:pos + ln]
            pos += ln
        else:
            data = None
        out.append({'rec': o, 'ptr': ptr, 'len': ln, 'type': typ, 'flag': flag, 'data': data})
    # the exe accepts len == end or len == align16(end)
    check(pos == len(blob) or align16(pos) == len(blob),
          '%s: blob length %d != header + blocks %d' % (name, len(blob), pos))
    return out


def guid(d, o):
    return (u64(d, o), u64(d, o + 8))


def magic(data, off=0):
    if data is None or len(data) < off + 4:
        return '-'
    m = data[off:off + 4]
    return m.decode('latin1') if all(65 <= c <= 90 for c in m) else '0x%08x' % u32(data, off)


# ---------------------------------------------------------------- blob parsers


def parse_rad_system_core(b):
    """RadSystemCore: 0x70-byte header, blocks at +0x30/+0x40/+0x50/+0x60 [EXE 0x1401f9740]."""
    blk = read_blocks(b, 0x70, (0x30, 0x40, 0x50, 0x60), 'RadSystemCore')
    meta = struct.unpack_from('<8I', b, 0x10)
    r = {'guid': guid(b, 0), 'meta': meta, 'blocks': blk,
         'width': meta[0], 'height': meta[1], 'valid_pixels': meta[4],
         'directional': meta[6]}
    rp = blk[0]
    check(rp['data'] is not None, 'RadSystemCore: RadiosityPrecomp empty')
    check(rp['type'] == 1, 'RadSystemCore: RadiosityPrecomp type %d' % rp['type'])
    d = rp['data']
    check(d[:4] == b'GESG', 'RadSystemCore: GESG signature')
    check(u32(d, 4) == 0x25, 'RadSystemCore: RadiosityPrecomp version %d' % u32(d, 4))
    # 0x140b0c7b0: u16 +0x10 == meta width, u16 +0x12 == meta height, +0x18 == meta[+0x20]
    check(u16(d, 0x10) == meta[0] and u16(d, 0x12) == meta[1], 'RadSystemCore: GESG size != meta')
    check(u32(d, 0x18) == meta[4], 'RadSystemCore: GESG +0x18 != meta +0x20')
    check(meta[4] <= meta[0] * meta[1], 'RadSystemCore: more valid pixels than output texels')
    r['precomp_hdr'] = struct.unpack_from('<II', d, 8)          # (+8 persistent count, +0xc)
    r['persistent_size'] = u32(d, 8) * 4 + 8                     # CalcRequiredPersistentDataSize 0x140b14250
    rd = blk[2]
    if rd['data'] is not None:
        check(rd['type'] == 27, 'RadSystemCore: block +0x50 type %d' % rd['type'])
        check(rd['data'][:4] == b'GERD' and u32(rd['data'], 4) == 2, 'RadSystemCore: GERD v2')
        r['resampling'] = struct.unpack_from('<III', rd['data'], 8)
        check(r['resampling'][1] == u32(d, 8) + 1, 'RadSystemCore: GERD +0xc != GESG +8 + 1')
    for i in (1, 3):
        check(blk[i]['data'] is None, 'RadSystemCore: unexpected block at +0x%x' % blk[i]['rec'])
    return r


def parse_input_workspace(b):
    """InputWorkspace: 0x50-byte header, blocks at +0x10/+0x20/+0x30/+0x40 [EXE 0x1401f9590]."""
    blk = read_blocks(b, 0x50, (0x10, 0x20, 0x30, 0x40), 'InputWorkspace')
    r = {'guid': guid(b, 0), 'blocks': blk}
    p = blk[0]
    check(p['data'] is not None and p['type'] == 4, 'InputWorkspace: precomp block')
    d = p['data']
    check(d[0x20:0x24] == b'GEIW', 'InputWorkspace: GEIW signature')   # 0x140b0c530
    r['bbox'] = (f32s(d, 0, 3), f32s(d, 0x10, 3))
    pts, clusters, nodes = u32(d, 0x24), u32(d, 0x28), u32(d, 0x2c)
    o_pos, o_box, o_38, o_3c, o_40, o_tree = (u32(d, o) for o in range(0x30, 0x48, 4))
    r.update(points=pts, clusters=clusters, nodes=nodes)
    # point positions: 4 bytes each (u8 x,y,z,pad) dequantised in the cluster box (0x140b155a0)
    check(o_pos == 0x50, 'InputWorkspace: positions offset %d' % o_pos)
    check(o_box == o_pos + 4 * pts, 'InputWorkspace: cluster boxes offset')
    check(o_38 == o_box + 32 * clusters, 'InputWorkspace: +0x38 offset')
    check(o_38 <= o_3c <= o_40 <= o_tree < len(d), 'InputWorkspace: offsets not increasing')
    t = d[o_tree:]
    check(t[:4] == b'GEDG', 'InputWorkspace: GEDG sub-block at +0x44')
    check(u32(t, 8) == clusters, 'InputWorkspace: GEDG cluster count')
    check(u32(t, 8) + u32(t, 12) == nodes, 'InputWorkspace: GEDG counts != +0x2c')
    quads = t[0x10:0x10 + clusters]
    check(sum(quads) * 4 == pts, 'InputWorkspace: per-cluster point groups != points')
    r['gedg'] = (u32(t, 4), u32(t, 8), u32(t, 12))
    r['input_lighting_entries'] = u32(t, 8) + 1 + u32(t, 12)     # CalcInputLightingBufferSize 0x140b140b0
    check(blk[1]['data'] is None and blk[1]['type'] == 15, 'InputWorkspace: ProjectedPointData')
    for i, (typ, stride) in ((2, (22, 16)), (3, (23, 32))):
        x = blk[i]
        check(x['data'] is not None and x['type'] == typ, 'InputWorkspace: block type %d' % typ)
        check(u32(x['data'], 0) == clusters and x['len'] == 16 + stride * clusters,
              'InputWorkspace: block %d size' % typ)
    return r


def parse_cluster_albedo(b):
    """ClusterAlbedoWorkspaceMaterialData: 0x30-byte header, blocks at +0x10/+0x20 [EXE 0x1401e4b80]."""
    blk = read_blocks(b, 0x30, (0x10, 0x20), 'ClusterAlbedoWorkspaceMaterialData')
    cm, mg = blk
    check(cm['data'] is not None and cm['type'] == 6, 'CAWM: ClusterMaterials')   # 0x140b0a780
    check(mg['data'] is not None and mg['type'] == 8, 'CAWM: MaterialGuids')      # 0x140b0a860
    check(u32(cm['data'], 0) == cm['len'] and u32(mg['data'], 0) == mg['len'], 'CAWM: self sizes')
    return {'guid': guid(b, 0), 'blocks': blk,
            'cm_entries': u32(cm['data'], 4), 'cm_clusters': u32(cm['data'], 8),
            'cm_c': u32(cm['data'], 12), 'material_guids': u32(mg['data'], 0x24),
            'dyn_workspace': u32(cm['data'], 4) * 0x70 + 0x20}


def parse_visibility(b):
    """PrecomputedVisibilityData: flat, 'GEVS' v4, size = +0x28 + +0x2c [EXE 0x140b0c6b0, 0x140b24e20]."""
    check(b[:4] == b'GEVS', 'Visibility: GEVS signature')
    check(u32(b, 4) == 4, 'Visibility: version')
    check(u32(b, 0x28) + u32(b, 0x2c) == len(b), 'Visibility: size fields != blob')
    return {'guid': guid(b, 8), 'kind': u32(b, 0x1c), 'fields': struct.unpack_from('<10I', b, 0x18)}


def parse_probe_set(b):
    """RadProbeSetCore: 0xd0-byte header, blocks at +0x80..+0xc0 [EXE 0x1401f9640]."""
    blk = read_blocks(b, 0xd0, (0x80, 0x90, 0xa0, 0xb0, 0xc0), 'RadProbeSetCore')
    e = blk[1]
    check(e['data'] is not None and e['type'] == 24, 'ProbeSet: EntireProbeSetPrecomp')
    check(e['data'][:4] == b'GESH' and u32(e['data'], 4) == 0x27, 'ProbeSet: GESH v0x27')
    octree = blk[2]['data'] is not None and blk[2]['type'] == 17
    return {'guid': guid(b, 0), 'blocks': blk, 'probes': u32(b, 0x10),
            'probes_output': u32(b, 0x14), 'meta': struct.unpack_from('<9I', b, 0x10),
            'box': [f32s(b, 0x40 + 16 * i, 4) for i in range(4)], 'octree': octree}


# ---------------------------------------------------------------- file


def parse_enl(d):
    check(d[:4] == b'6VSM', 'not an MSV6 stream')
    dsz, dbg, asy, n = struct.unpack_from('<IIII', d, 4)
    check(dbg == 0 and asy == 0 and not dsz & 0x80000000, 'unexpected sections/compression')
    classes = [(u64(d, 20 + 12 * i), u32(d, 28 + 12 * i)) for i in range(n)]
    o = 20 + 12 * n
    check(o + dsz == len(d), 'MSV6 size mismatch')
    check(classes[0][0] == crc64('EnlightenData'), 'root class is not EnlightenData')
    out = {'classes': [(CLASS_NAMES.get(c, '0x%016x' % c), '0x%08x' % v) for c, v in classes]}
    # EnlightenSignature (blocked): u64 mSignature, u32 mMagicNumber, u32 mVersion
    bs = u32(d, o)
    check(bs == 20, 'signature block size')
    out['signature'] = (u64(d, o + 4), u32(d, o + 12), u32(d, o + 16))
    check(out['signature'][1] == 0x29384756, 'signature magic')   # checked at 0x1403d3ec7
    o += bs
    bs, ln = u32(d, o), u32(d, o + 4)                              # String mName
    check(bs == ln + 8, 'name block')
    out['name'] = d[o + 8:o + 8 + ln].decode('latin1')
    o += bs

    def blob(o):
        bs, ln = u32(d, o), u32(d, o + 4)
        check(bs == ln + 8, 'blob block size')
        return o + bs, d[o + 8:o + 8 + ln]

    end = o + u32(d, o)
    cnt = u32(d, o + 4)
    o += 8
    systems = []
    for i in range(cnt):
        name, env = u64(d, o), u64(d, o + 8)                       # Symbol mName, Symbol mEnvTileName
        o += 16
        bl = []
        for _ in range(4):
            o, b = blob(o)
            bl.append(b)
        s = {'name': name, 'env': env,
             'rsc': parse_rad_system_core(bl[0]), 'iw': parse_input_workspace(bl[1]),
             'cawm': parse_cluster_albedo(bl[2]), 'vis': parse_visibility(bl[3]),
             'sizes': [len(x) for x in bl]}
        g = s['rsc']['guid']
        for k in ('iw', 'cawm', 'vis'):
            check(s[k]['guid'] == g, 'system %d: %s GUID differs from RadSystemCore' % (i, k))
        iw, rsc, cawm = s['iw'], s['rsc'], s['cawm']
        check(cawm['cm_clusters'] == iw['clusters'], 'system %d: CAWM clusters != IW clusters' % i)
        if 'resampling' in rsc:
            check(rsc['resampling'][0] == iw['clusters'], 'system %d: GERD clusters != IW' % i)
        systems.append(s)
    check(o == end, 'system array size')
    end = o + u32(d, o)
    cnt = u32(d, o + 4)
    o += 8
    probes = []
    for i in range(cnt):
        env = u64(d, o)                                            # Symbol mEnvTileName
        o += 8
        o, b = blob(o)
        p = parse_probe_set(b)
        p['env'] = env
        p['size'] = len(b)
        probes.append(p)
    check(o == end and o == len(d), 'probe array / trailing bytes')
    out['systems'] = systems
    out['probes'] = probes
    return out


SYSTEM_NAMES = {}   # Symbol -> name; none resolved yet (docs/formats/s2/enlighten.md)


def summarize(path, e, w):
    w('%s  %r  signature=0x%016x magic=0x%08x v%d  systems=%d probe_sets=%d' % (
        os.path.basename(path), e['name'], e['signature'][0], e['signature'][1],
        e['signature'][2], len(e['systems']), len(e['probes'])))
    for i, s in enumerate(e['systems']):
        r, iw, c, v = s['rsc'], s['iw'], s['cawm'], s['vis']
        g = r['guid']
        w('  system %d name=0x%016x env=0x%x guid=(%d,0x%x)  blobs=%s' % (
            i, s['name'], s['env'], g[0], g[1], s['sizes']))
        w('    RadSystemCore  output %dx%d valid_pixels=%d directional=%d meta=%s precomp(+8,+0xc)=%s' % (
            r['width'], r['height'], r['valid_pixels'], r['directional'], list(r['meta']),
            r['precomp_hdr']))
        w('    InputWorkspace points=%d clusters=%d nodes=%d input_lighting_entries=%d bbox=%s..%s' % (
            iw['points'], iw['clusters'], iw['nodes'], iw['input_lighting_entries'],
            tuple(round(x, 2) for x in iw['bbox'][0]), tuple(round(x, 2) for x in iw['bbox'][1])))
        w('    ClusterAlbedo  entries=%d clusters=%d c=%d material_guids=%d' % (
            c['cm_entries'], c['cm_clusters'], c['cm_c'], c['material_guids']))
        w('    Visibility     kind=%d size=%d fields=%s' % (v['kind'], s['sizes'][3], list(v['fields'])))
        for nm, x in (('rsc', r), ('iw', iw), ('cawm', c)):
            w('    %-4s blocks: %s' % (nm, ', '.join(
                '+0x%x %s t%d f%d %d %s' % (b['rec'], BLOCK_NAMES.get(b['type'], '?'), b['type'],
                                           b['flag'], b['len'], magic(b['data'], 0x20 if b['type'] == 4 else 0))
                for b in x['blocks'] if b['len'] or b['type'])))
    for i, p in enumerate(e['probes']):
        w('  probe set %d env=0x%x guid=(0x%x,0x%x) probes=%d output=%d octree=%s size=%d meta=%s' % (
            i, p['env'], p['guid'][0], p['guid'][1], p['probes'], p['probes_output'], p['octree'],
            p['size'], list(p['meta'])))
        w('    box rows=%s' % [tuple(round(x, 2) for x in r) for r in p['box']])
        w('    blocks: %s' % ', '.join('+0x%x %s t%d f%d %d %s' % (
            b['rec'], BLOCK_NAMES.get(b['type'], '?'), b['type'], b['flag'], b['len'], magic(b['data']))
            for b in p['blocks'] if b['len'] or b['type']))


def main(argv):
    paths = []
    for a in argv:
        if os.path.isdir(a):
            paths += sorted(os.path.join(a, f) for f in os.listdir(a) if f.endswith('.enl'))
        else:
            paths.append(a)
    w = print
    ok = fail = 0
    tot = {'bytes': 0, 'systems': 0, 'probe_sets': 0, 'points': 0, 'clusters': 0,
           'texels': 0, 'valid_pixels': 0, 'probes': 0}
    for p in paths:
        d = open(p, 'rb').read()
        try:
            e = parse_enl(d)
        except (EnlError, struct.error, IndexError) as x:
            fail += 1
            w('FAIL %s: %s' % (p, x))
            continue
        ok += 1
        summarize(p, e, w)
        tot['bytes'] += len(d)
        tot['systems'] += len(e['systems'])
        tot['probe_sets'] += len(e['probes'])
        for s in e['systems']:
            tot['points'] += s['iw']['points']
            tot['clusters'] += s['iw']['clusters']
            tot['texels'] += s['rsc']['width'] * s['rsc']['height']
            tot['valid_pixels'] += s['rsc']['valid_pixels']
        for pr in e['probes']:
            tot['probes'] += pr['probes']
    w('TOTAL files=%d ok=%d failed=%d %s' % (len(paths), ok, fail,
                                             ' '.join('%s=%d' % kv for kv in tot.items())))
    return 1 if fail else 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:] or ['.']))
