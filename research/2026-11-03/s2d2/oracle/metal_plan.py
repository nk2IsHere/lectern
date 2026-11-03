#!/usr/bin/env python3
"""Runs rdc_dump.py's recorded calls on this Mac's Metal with our translations and compares the
targets with the exe's (the backend check's Metal half).

For each dumped id and each variant (impellerc's spirv_optimize x Metal's safe or fast math, with
invariance preserved, as the engine compiles a bundle's MSL at run time), it builds the MSL with
impellerc, writes plan.json with every resource at the index the MSL declares, runs metal_replay
and compares each target with the exe's after the same call.

Usage: metal_plan.py <impellerc> <metal_replay> <glsl dir> <dump dir> <out dir> [--equal=relaxed]
<glsl dir> is `mcsm shaders find`'s output for the capture (GLSL, <id>.json, map.json).
Writes <out>/metal.json: per id and variant the GPU ms per call and per target the pixels the exe's
call changed, ours changed, and the pixels and levels ours differs from the exe's.
"""
import json
import os
import re
import struct
import subprocess
import sys
import tempfile

VARIANTS = {'safe': (False, True), 'fast': (True, False), 'opt_safe': (True, True), 'noopt_fast': (False, False)}
FORMATS = {'R8G8B8A8_UNORM': 'rgba8Unorm', 'R8G8B8A8_SRGB': 'rgba8Unorm_srgb', 'B8G8R8A8_UNORM': 'bgra8Unorm',
           'B8G8R8A8_SRGB': 'bgra8Unorm_srgb', 'R16G16B16A16_FLOAT': 'rgba16Float',
           'R16G16B16A16_UNORM': 'rgba16Unorm', 'R32G32B32A32_FLOAT': 'rgba32Float',
           'R32G32B32A32_UINT': 'rgba32Uint', 'R32G32B32A32_SINT': 'rgba32Sint', 'R32G32_FLOAT': 'rg32Float',
           'R32G32_UINT': 'rg32Uint', 'R16G16_FLOAT': 'rg16Float', 'R11G11B10_FLOAT': 'rg11b10Float',
           'B10G11R11_UFLOAT': 'rg11b10Float', 'R32_FLOAT': 'r32Float', 'R32_UINT': 'r32Uint', 'R32_SINT': 'r32Sint',
           'R16_FLOAT': 'r16Float', 'R16_UNORM': 'r16Unorm', 'R8G8_UNORM': 'rg8Unorm', 'R8_UNORM': 'r8Unorm',
           'R10G10B10A2_UNORM': 'rgb10a2Unorm', 'BC1_UNORM': 'bc1_rgba', 'BC1_SRGB': 'bc1_rgba_srgb',
           'BC2_UNORM': 'bc2_rgba', 'BC3_UNORM': 'bc3_rgba', 'BC3_SRGB': 'bc3_rgba_srgb', 'BC4_UNORM': 'bc4_rUnorm',
           'BC5_UNORM': 'bc5_rgUnorm', 'BC7_UNORM': 'bc7_rgbaUnorm', 'BC7_SRGB': 'bc7_rgbaUnorm_srgb'}
BYTES = {'rgba8Unorm': 4, 'rgba8Unorm_srgb': 4, 'bgra8Unorm': 4, 'bgra8Unorm_srgb': 4, 'rgba16Float': 8,
         'rgba16Unorm': 8, 'rgba32Float': 16, 'rgba32Uint': 16, 'rgba32Sint': 16, 'rg32Float': 8, 'rg32Uint': 8,
         'rg16Float': 4, 'rg11b10Float': 4, 'r32Float': 4, 'r32Uint': 4, 'r32Sint': 4, 'r16Float': 2,
         'r16Unorm': 2, 'rg8Unorm': 2, 'r8Unorm': 1, 'rgb10a2Unorm': 4}
MSL_TYPES = {'texture2d': ('2d', 0), 'texture2d_array': ('2dArray', 1), 'texture3d': ('3d', 2),
             'texturecube': ('cube', 3), 'texture_buffer': ('buffer', None), 'depth2d': ('2d', 0),
             'depth2d_array': ('2dArray', 1)}


def metal_format(f):
    name = f['name']
    if name.startswith('D32') or name.startswith('D24'):
        return 'r32Float'
    if name.startswith('D16'):
        return 'r16Unorm'
    if name not in FORMATS:
        raise ValueError('format ' + name)
    return FORMATS[name]


def depth_plane(name, data, w, h):
    """A depth texture's bytes as float32 (or unorm16) texels, whatever RenderDoc packs with it."""
    n = w * h
    if name.startswith('D16'):
        return data[:2 * n]
    if name.startswith('D24'):
        v = struct.unpack('<%dI' % n, data[:4 * n])
        return struct.pack('<%df' % n, *[(x & 0xffffff) / 16777215.0 for x in v])
    if len(data) >= 8 * n and name.startswith('D32S8'):
        # Interleaved float + stencil (+ padding) per texel, or the depth plane then stencil.
        if len(data) == 5 * n:
            return data[:4 * n]
        return b''.join(data[8 * k:8 * k + 4] for k in range(n))
    return data[:4 * n]


def vertex_format(f):
    n, w, t = f['compCount'], f['compByteWidth'], f['compType']
    if f.get('type') == 'R10G10B10A2':
        return 'uint1010102Normalized'
    sfx = '' if n == 1 else str(n)
    base = {('Float', 4): 'float', ('Float', 2): 'half', ('UNorm', 1): 'uchar', ('UNorm', 2): 'ushort',
            ('SNorm', 1): 'char', ('SNorm', 2): 'short', ('UInt', 1): 'uchar', ('UInt', 2): 'ushort',
            ('UInt', 4): 'uint', ('SInt', 1): 'char', ('SInt', 2): 'short', ('SInt', 4): 'int'}[(t, w)]
    norm = 'Normalized' if t in ('UNorm', 'SNorm') else ''
    if base in ('uchar', 'char', 'ushort', 'short') and n == 3:
        sfx = '4'
    out = base + sfx + norm
    if f.get('bgra') and out == 'uchar4Normalized':
        out = 'uchar4Normalized_bgra'
    return out


def signature(msl, kind):
    """The entry point's name and its parameters: name -> (msl type, 'buffer'|'texture'|'sampler', index)."""
    m = re.search(r'^%s\s+\S+\s+(\w+)\((.*)\)\s*$' % kind, msl, re.M)
    parts, depth, cur = [], 0, ''
    for ch in m.group(2):
        depth += (ch == '<') - (ch == '>')
        if ch == ',' and depth == 0:
            parts.append(cur)
            cur = ''
        else:
            cur += ch
    parts.append(cur)
    params = {}
    for p in parts:
        q = re.match(r'\s*(?:constant |device |const device )?(.+?)[&*]?\s+(\w+)\s*\[\[(buffer|texture|sampler)\((\d+)\)\]\]',
                     p)
        if q:
            params[q.group(2)] = (q.group(1).strip(), q.group(3), int(q.group(4)))
    return m.group(1), params


def attributes(msl, entry):
    m = re.search(r'struct %s_in\s*\{(.*?)\};' % entry, msl, re.S)
    return {int(a.group(1)): int(a.group(2)) for a in re.finditer(r'vsi(\d+) \[\[attribute\((\d+)\)\]\]', m.group(1))} if m else {}


def compile_msl(imp, files, opt, tmp):
    """impellerc's metal_desktop MSL for each (key, file, type)."""
    spec = {k: {'type': ty, 'file': f, 'targets': ['metal_desktop'], 'spirv_optimize': opt,
                'metal_safe_math': True, 'metal_preserve_invariance': True} for k, f, ty in files}
    sb = '%s/m.sb' % tmp
    r = subprocess.run([imp, '--sl=' + sb, '--metal-version=2.3', '--shader-bundle=' + json.dumps(spec)],
                       capture_output=True, text=True)
    if r.returncode:
        raise RuntimeError(r.stdout[-400:] + r.stderr[-400:])
    b = open(sb, 'rb').read()
    u32 = lambda o: struct.unpack_from('<I', b, o)[0]

    def field(t, f):
        vt = t - struct.unpack_from('<i', b, t)[0]
        if 4 + 2 * f >= struct.unpack_from('<H', b, vt)[0]:
            return None
        off = struct.unpack_from('<H', b, vt + 4 + 2 * f)[0]
        return t + off if off else None

    deref = lambda o: o + u32(o)
    out = {}
    vec = deref(field(u32(0), 0))
    for k in range(u32(vec)):
        sh = deref(vec + 4 + 4 * k)
        nm = deref(field(sh, 0))
        code = deref(field(deref(field(sh, 2)), 5))
        path = '%s/%s.metal' % (tmp, b[nm + 4:nm + 4 + u32(nm)].decode())
        open(path, 'wb').write(b[code + 4:code + 4 + u32(code)])
        out[b[nm + 4:nm + 4 + u32(nm)].decode()] = path
    return out


def texture_spec(e, msl_type, dump, tmp, name):
    kind, view_type = MSL_TYPES[msl_type.split('<')[0]]
    fmt = metal_format(e['viewFormat'])
    if e.get('buffer'):
        return {'type': 'buffer', 'format': fmt, 'file': '%s/%s' % (dump, e['file'])}
    t = e['texture']
    depth_src = t['format']['name'][0] == 'D'
    base = '3d' if t['depth'] > 1 else ('cube' if t['type'].startswith('TextureCube') else
                                        ('2dArray' if t['arraysize'] > 1 else '2d'))
    levels = []
    for key, f in e['files'].items():
        m, s = map(int, key.split('_'))
        path = '%s/%s' % (dump, f)
        if depth_src:
            w, h = max(1, t['width'] >> m), max(1, t['height'] >> m)
            conv = '%s/%s_%s.depth' % (tmp, name, key)
            open(conv, 'wb').write(depth_plane(t['format']['name'], open(path, 'rb').read(), w, h))
            path = conv
        levels.append({'mip': m, 'slice': s, 'file': path})
    spec = {'type': base, 'format': fmt, 'width': t['width'], 'height': t['height'], 'depth': t['depth'],
            'layers': t['arraysize'] * (6 if base == 'cube' else 1) if base != '2d' else 1, 'mips': t['mips'],
            'levels': levels}
    if base == '2dArray' or base == 'cube':
        spec['layers'] = t['arraysize']
    spec['view'] = {'type': view_type, 'firstMip': e['firstMip'], 'numMips': e['numMips'],
                    'firstSlice': e['firstSlice'] if base != '3d' else 0,
                    'numSlices': e['numSlices'] if base != '3d' else 1}
    return spec


def sampler_spec(s):
    b = s.get('border') or [0, 0, 0, 0]
    border = 'opaqueWhite' if b[:3] == [1, 1, 1] else ('opaqueBlack' if b[3] == 1 else 'transparentBlack')
    return {'filter': s['filter'], 'address': s['address'], 'compare': s['compare'], 'maxAnisotropy': s['maxAnisotropy'],
            'minLOD': s['minLOD'], 'maxLOD': s['maxLOD'], 'border': border}


def stage_bindings(stage, msl, ours, res, dump, tmp, notes):
    """Buffers, textures and samplers of one stage at the indices its MSL declares."""
    entry, params = signature(msl, {'vertex': 'vertex', 'fragment': 'fragment', 'compute': 'kernel'}[stage])
    slot_of = {t['name']: t['slot'] for t in ours.get('textures', [])}
    bufs, texs, smps = [], [], []
    rw = {u['name']: u for u in res.get('rw', [])}
    for name, (ty, kind, index) in params.items():
        if kind == 'buffer' and re.match(r'cb\d+$', name):
            c = res['cbuffers'].get(name)
            if c is None:
                notes.append('%s %s not bound' % (stage, name))
                continue
            bufs.append({'stage': stage, 'index': index, 'file': '%s/%s' % (dump, c['file']),
                         'size': max(c['size'], c['declared'], 16)})
        elif kind == 'buffer':
            u = rw.get(name) or res['textures'].get(name)
            if u is None:
                notes.append('%s %s not bound' % (stage, name))
                continue
            f = u.get('before') or u.get('file')
            spec = {'stage': stage, 'index': index, 'file': '%s/%s' % (dump, f), 'size': u['byteSize']}
            if name in rw:
                spec['out'] = '%s/%s.out' % (tmp, name)
                spec['ref'] = '%s/%s' % (dump, u['after'])
            bufs.append(spec)
        elif kind == 'texture':
            if name in rw:
                u = rw[name]
                fmt = metal_format(u['viewFormat'])
                t = u['texture']
                spec = {'stage': stage, 'index': index, 'format': fmt, 'type': MSL_TYPES[ty.split('<')[0]][0],
                        'width': t['width'], 'height': t['height'], 'depth': t['depth'], 'layers': 1, 'mips': 1,
                        'writable': True, 'levels': [{'mip': 0, 'slice': 0, 'file': '%s/%s' % (dump, u['before'])}],
                        'out': '%s/%s.out' % (tmp, name), 'ref': '%s/%s' % (dump, u['after'])}
                texs.append(spec)
                continue
            slot = slot_of.get(name)
            e = res['textures'].get('t%s' % slot) if slot is not None else None
            if e is None:
                notes.append('%s texture %s (t%s) not bound' % (stage, name, slot))
                continue
            spec = texture_spec(e, ty, dump, tmp, name)
            spec.update({'stage': stage, 'index': index})
            texs.append(spec)
        elif kind == 'sampler':
            heap = res['push'].get(name)
            s = next((x for x in res['samplers'] if x['heapIndex'] == heap), None)
            if s is None:
                notes.append('%s sampler %s (heap %s) not found' % (stage, name, heap))
                continue
            if s['mipBias']:
                notes.append('%s sampler %s has LOD bias %s (Metal samplers have none)' % (stage, name, s['mipBias']))
            spec = sampler_spec(s)
            spec.update({'stage': stage, 'index': index})
            smps.append(spec)
    return entry, bufs, texs, smps


def decode(name, data):
    """Per pixel a tuple of integer codes, monotonic in the value (as rdc_cmp.decode)."""
    if 'R11G11B10' in name or 'B10G11R11' in name:
        return [(v & 0x7ff, (v >> 11) & 0x7ff, (v >> 22) & 0x3ff) for v in struct.unpack('<%dI' % (len(data) // 4), data)], 'r11g11b10 steps'
    if name.startswith('R8G8B8A8') or name.startswith('B8G8R8A8'):
        return [tuple(data[k:k + 4]) for k in range(0, len(data), 4)], '8-bit levels'
    if 'R16G16B16A16' in name and 'FLOAT' in name:
        h = struct.unpack('<%dH' % (len(data) // 2), data)
        return [tuple((x ^ 0xffff) if x & 0x8000 else (x | 0x8000) for x in h[k:k + 4]) for k in range(0, len(h), 4)], 'half ulps'
    if 'R16G16B16A16' in name:
        h = struct.unpack('<%dH' % (len(data) // 2), data)
        return [tuple(h[k:k + 4]) for k in range(0, len(h), 4)], '16-bit levels'
    if name in ('R32_FLOAT', 'R32_UINT', 'R32_SINT') or name.startswith('R32G32'):
        return [(x,) for x in struct.unpack('<%dI' % (len(data) // 4), data)], '32-bit words'
    return [tuple(data[k:k + 4]) for k in range(0, len(data), 4)], 'bytes (%s)' % name


def compare(name, ref, ours, before):
    a, unit = decode(name, ref)
    b, _ = decode(name, ours)
    z, _ = decode(name, before) if before is not None else (a, None)
    hist, worst, exe_changed, ours_changed = {}, 0, 0, 0
    for p, q, r in zip(a, b, z):
        exe_changed += p != r
        ours_changed += q != r
        d = max(abs(x - y) for x, y in zip(p, q))
        if d:
            hist[d] = hist.get(d, 0) + 1
            worst = max(worst, d)
    return {'unit': unit, 'pixels': len(a), 'exeChanged': exe_changed, 'oursChanged': ours_changed,
            'differing': sum(hist.values()), 'max': worst,
            'histogram': {str(k): v for k, v in sorted(hist.items())[:10]}}


def main():
    imp, replay, glsl, dumps, outdir = sys.argv[1:6]
    relaxed = '--equal=relaxed' in sys.argv
    os.makedirs(outdir, exist_ok=True)
    id_of = json.load(open('%s/map.json' % glsl))
    results = {}
    for idx in sorted(os.listdir(dumps)):
        sp = '%s/%s/state.json' % (dumps, idx)
        if not os.path.exists(sp):
            continue
        st = json.load(open(sp))
        dump = '%s/%s' % (dumps, idx)
        compute = st['kind'] == 'dispatch'
        stages = {'compute': 'Compute'} if compute else {'vertex': 'Vertex', 'fragment': 'Pixel'}
        ids = {s: id_of.get((st['shaders'][k] or '').split('.')[-1]) for s, k in stages.items()}
        ext = {'vertex': 'vert', 'fragment': 'frag', 'compute': 'comp'}
        results[idx] = rec = {'event': st['event'], 'shaders': ids, 'variants': {}}
        for var, (opt, safe) in VARIANTS.items():
            tmp = tempfile.mkdtemp(dir=outdir)
            notes = []
            try:
                msl = compile_msl(imp, [(s, '%s/%s.%s' % (glsl, ids[s], ext[s]), s) for s in stages], opt, tmp)
                plan = {'kind': st['kind'], 'options': {'safe': safe, 'invariance': True}, 'msl': msl, 'entry': {},
                        'buffers': [], 'textures': [], 'samplers': [], 'reps': 40, 'timing': tmp + '/timing.json'}
                for s, k in stages.items():
                    ours = json.load(open('%s/%s.json' % (glsl, ids[s])))
                    entry, b, t, m = stage_bindings(s, open(msl[s]).read(), ours, st['stages'][k], dump, tmp, notes)
                    plan['entry'][s] = entry
                    plan['buffers'] += b
                    plan['textures'] += t
                    plan['samplers'] += m
                if compute:
                    src = open('%s/%s.comp' % (glsl, ids['compute'])).read()
                    ls = [int(re.search(r'local_size_%s = (\d+)' % a, src).group(1)) for a in 'xyz']
                    plan['dispatch'] = {'groups': st['dispatch'], 'threads': ls}
                else:
                    add_draw_state(plan, st, open(msl['vertex']).read(), plan['entry']['vertex'], dump, tmp, relaxed)
                plan_path = tmp + '/plan.json'
                json.dump(plan, open(plan_path, 'w'), indent=1)
                r = subprocess.run([replay, plan_path], capture_output=True, text=True, timeout=600)
                if r.returncode:
                    rec['variants'][var] = {'error': (r.stderr or r.stdout)[-600:], 'notes': notes}
                    continue
                v = {'msPerCall': json.load(open(plan['timing']))['msPerCall'], 'notes': notes, 'targets': []}
                if compute:
                    for x in plan['textures'] + plan['buffers']:
                        if 'out' in x:
                            ref = open(x['ref'], 'rb').read()
                            v['targets'].append(compare('R32_UINT', ref, open(x['out'], 'rb').read()[:len(ref)],
                                                        open(x['levels'][0]['file'] if 'levels' in x else x['file'], 'rb').read()[:len(ref)]))
                else:
                    for t in plan['targets']:
                        name = t['rdFormat']
                        c = compare(name, open(t['ref'], 'rb').read(), open(t['out'], 'rb').read(),
                                    open(t['levels'][0]['file'], 'rb').read())
                        c['slot'] = t['slot']
                        v['targets'].append(c)
                rec['variants'][var] = v
            except Exception as e:
                import traceback
                rec['variants'][var] = {'error': traceback.format_exc()[-1500:], 'notes': notes}
            print(idx, var, json.dumps({k: x for k, x in rec['variants'][var].items() if k != 'notes'})[:400])
            json.dump(results, open('%s/metal.json' % outdir, 'w'), indent=1)


def add_draw_state(plan, st, vmsl, ventry, dump, tmp, relaxed):
    d = st['draw']
    loc_to_attr = attributes(vmsl, ventry)
    attrs, used = [], set()
    for a in st['attributes']:
        if a['location'] not in loc_to_attr:
            continue
        attrs.append({'index': loc_to_attr[a['location']], 'format': vertex_format(a['format']),
                      'offset': a['byteOffset'], 'buffer': 30 - a['binding']})
        used.add(a['binding'])
    layouts = []
    for b in st['bindings']:
        vb = st['vertexBuffers'][b['binding']] if b['binding'] < len(st['vertexBuffers']) else None
        if b['binding'] in used and vb:
            layouts.append({'buffer': 30 - b['binding'], 'stride': vb['stride'], 'perInstance': b['perInstance'],
                            'divisor': b['divisor'], 'file': '%s/%s' % (dump, vb['file'])})
    plan['vertex'] = {'attributes': attrs, 'layouts': layouts}
    plan['draw'] = {'primitive': st['topology'], 'count': d['numIndices'], 'instances': max(1, d['numInstances']),
                    'baseVertex': d['baseVertex'], 'baseInstance': d['instanceOffset'], 'vertexStart': d['vertexOffset']}
    if d['indexed']:
        plan['draw'].update({'indexFile': '%s/%s' % (dump, st['indexBuffer']['file']),
                             'indexType': st['indexBuffer']['stride'] * 8})
    x, y, w, h, n, f = st['viewport']
    if h < 0:
        y, h = y + h, -h
    plan['viewport'] = [x, y, w, h, n, f]
    plan['scissor'] = st['scissor']
    plan['raster'] = {'cull': st['raster']['cull'], 'winding': 'counterClockwise' if st['raster']['frontCCW'] else 'clockwise',
                      'depthClamp': st['raster']['depthClamp']}
    plan['blendFactor'] = st['blendFactor']
    plan['targets'] = []
    for t in st['targets']:
        if not t:
            continue
        b = st['blends'][t['slot']]
        wm = b['writeMask']
        tex = t['texture']
        spec = {'slot': t['slot'], 'type': '2d', 'format': metal_format(t['viewFormat']), 'rdFormat': t['viewFormat']['name'],
                'width': max(1, tex['width'] >> t['mip']), 'height': max(1, tex['height'] >> t['mip']), 'depth': 1,
                'layers': 1, 'mips': 1, 'levels': [{'mip': 0, 'slice': 0, 'file': '%s/%s' % (dump, t['before'])}],
                'writeMask': (8 if wm & 1 else 0) | (4 if wm & 2 else 0) | (2 if wm & 4 else 0) | (1 if wm & 8 else 0),
                'out': '%s/rt%d.out' % (tmp, t['slot']), 'ref': '%s/%s' % (dump, t['after'])}
        if b['enabled']:
            spec['blend'] = {'color': b['color'], 'alpha': b['alpha']}
        plan['targets'].append(spec)
    dt = st.get('depthTarget')
    if dt and st['depth']['test']:
        tex = dt['texture']
        w, h = max(1, tex['width'] >> dt['mip']), max(1, tex['height'] >> dt['mip'])
        conv = '%s/depth.f32' % tmp
        open(conv, 'wb').write(depth_plane(tex['format']['name'], open('%s/%s' % (dump, dt['before']), 'rb').read(), w, h))
        func = st['depth']['func']
        nudge = 0
        if relaxed and func == 'Equal':
            func, nudge = 'LessEqual', 64
        plan['depth'] = {'before': conv, 'width': w, 'height': h, 'compare': func, 'write': st['depth']['write'],
                         'nudge': nudge}


if __name__ == '__main__':
    main()
