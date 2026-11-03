# rdc_cmp.py: runs our translated shaders against the exe's on the oracle's recorded inputs.
# Inside RenderDoc 1.46's qrenderdoc on the workstation, over a capture of the S2 oracle (DXVK's
# Vulkan, descriptor heap off):
#   HOME=<dir with UI.config> DISPLAY=<Xvfb> RDC_IN=<capture.rdc> RDC_GLSL=<dir> RDC_OUT=<dir> \
#     qrenderdoc --python <abs path>/rdc_cmp.py
# RDC_GLSL holds <id>.vert/.geom/.frag (our GLSL, id = <pack>_<index>), <id>.json (its samplers)
# and map.json (DXVK shader hash, the DXBC checksum -> id), as `mcsm shaders find` writes them.
# RDC_LIST=1 only writes list.txt, the hashes of every shader the capture draws with.
# For every vertex, geometry and pixel shader the capture draws with, the script keeps the targets
# after the last draw of each target set, swaps DXVK's SPIR-V of the exe's shader for ours (the same
# GLSL body, its declarations rebound to the module's descriptor sets, bindings, push-constant
# sampler indices and attribute locations, compiled by RenderDoc's glslang), replays to the same
# event and compares each colour target (the depth target for depth-only draws) at the mip, layer
# and sample the draw renders to. A stand-in that writes constants (pixel), emits nothing
# (geometry) or collapses every vertex (vertex) shows what the draws cover. Same draws, constants,
# textures and GPU: the difference is the translation. Writes RDC_OUT/cmp.json and log.txt.
import json
import os
import re
import struct

import renderdoc as rd

IN, GL, OUT = os.environ['RDC_IN'], os.environ['RDC_GLSL'], os.environ['RDC_OUT']
# RDC_ONLY: a comma list of pack indices to compare (default: every shader).
ONLY = {x for x in os.environ.get('RDC_ONLY', '').split(',') if x}
LIST = os.environ.get('RDC_LIST') == '1'
# RDC_SPV=<variant>: replace with <id>.<variant>.<stage>.spv (impellerc's own SPIR-V, rebound to DXVK's
# bindings) instead of compiling our GLSL; GPU durations of the shader's draws are recorded too.
SPV = os.environ.get('RDC_SPV')
# skip.txt beside the script's working directory: ids an earlier check already proves.
DONE = set(open('skip.txt').read().split()) if os.path.exists('skip.txt') else set()
os.makedirs(OUT, exist_ok=True)
log = open(OUT + '/log.txt', 'w')


def say(*a):
    log.write(' '.join(str(x) for x in a) + '\n')
    log.flush()


def spirv_info(b):
    """Names, (set, binding) per name, the push block's members (offset, bits) and the DXVK hash."""
    w = struct.unpack('<%dI' % (len(b) // 4), b)
    names, dec, mem_off, types, members, s = {}, {}, {}, {}, {}, None
    i = 5
    while i < len(w):
        op, n = w[i] & 0xffff, w[i] >> 16
        a = w[i + 1:i + n]
        if op == 5:
            names[a[0]] = struct.pack('<%dI' % (n - 2), *a[1:]).split(b'\0')[0].decode()
        elif op == 7 and s is None:
            s = struct.pack('<%dI' % (n - 2), *a[1:]).split(b'\0')[0].decode()
        elif op == 71 and a[1] in (33, 34):
            dec.setdefault(a[0], {})[a[1]] = a[2]
        elif op == 72 and a[2] == 35:
            mem_off[(a[0], a[1])] = a[3]
        elif op == 21:
            types[a[0]] = a[1]
        elif op == 30:
            members[a[0]] = list(a[1:])
        i += n
    by_name = {names[k]: (v.get(34, 0), v.get(33, 0)) for k, v in dec.items() if k in names}
    push = []
    for sid, mt in members.items():
        if names.get(sid) == 'push_data_t':
            push = [(mem_off[(sid, k)], types.get(t, 32)) for k, t in enumerate(mt)]
    return by_name, push, s


GLSL_FORMATS = {'R32_UINT': 'r32ui', 'R32_SINT': 'r32i', 'R32_FLOAT': 'r32f', 'R16G16B16A16_UNORM': 'rgba16',
                'R16G16B16A16_FLOAT': 'rgba16f', 'R32G32B32A32_FLOAT': 'rgba32f', 'R32G32B32A32_UINT': 'rgba32ui',
                'R8G8B8A8_UNORM': 'rgba8', 'R32G32_FLOAT': 'rg32f', 'R32G32_UINT': 'rg32ui', 'R16G16_FLOAT': 'rg16f'}


def rebind(src, samplers, binds, push, uav_formats=None, for_impellerc=False):
    """Our GLSL with Impeller's declarations replaced by the DXVK module's descriptors.

    for_impellerc: the GLSL goes through impellerc (which defines its target and needs attributes at
    0..n-1); the SPIR-V is rebound after (spv_variants.py)."""
    # Our attributes are numbered 0..n-1 (impellerc); DXVK's sit at their registers.
    if not for_impellerc:
        src = re.sub(r'layout\(location = \d+\) in (\w+) vsi(\d+);', r'layout(location = \2) in \1 vsi\2;', src)
    out = []
    words = max([o // 4 + 1 for o, _ in push] or [1])
    out_head = ['#extension GL_EXT_nonuniform_qualifier : require',
                'layout(set = %d, binding = %d) uniform sampler sampler_heap[];' % binds.get('sampler_heap', (0, 0)),
                'layout(set = %d, binding = %d) uniform samplerShadow sampler_heap_cmp[];' % binds.get('sampler_heap', (0, 0)),
                'layout(push_constant) uniform RdPush { uint w[%d]; } rdpush;' % words]
    textures = {}
    samplerless = [False]
    for line in src.split('\n'):
        # Storage buffers and images: DXVK's descriptors, the views' formats as the frame binds them.
        m = re.match(r'layout\(std430\) (readonly )?buffer Raw([TU])(\d+) (.*) (\w+); //.*', line)
        if m:
            sb = binds['%s%s' % (m.group(2).lower(), m.group(3))]
            out.append('layout(std430, set = %d, binding = %d) %sbuffer Raw%s%s %s %s;' % (
                sb[0], sb[1], m.group(1) or '', m.group(2), m.group(3), m.group(4), m.group(5)))
            continue
        m = re.match(r'layout\((\w+)\) uniform (\w+) (u\d+);', line)
        if m:
            sb = binds[m.group(3)]
            fmt = (uav_formats or {}).get(m.group(3), m.group(1))
            out.append('layout(%s, set = %d, binding = %d) uniform %s %s;' % (fmt, sb[0], sb[1], m.group(2), m.group(3)))
            continue
        m = re.match(r'uniform (\w+) \{ uvec4 data\[(\d+)\]; \} (cb\d+);', line)
        if m:
            sb = binds[m.group(3)]
            out.append('layout(set = %d, binding = %d, std140) %s' % (sb[0], sb[1], line))
            continue
        # Separate texture and sampler objects: textures at DXVK's bindings, each sampler object
        # the heap entry DXVK's push constants name for that register.
        m = re.match(r'uniform (\w+) (\w+); // t(\d+)', line)
        if m:
            sb = binds['t%s' % m.group(3)]
            out.append('layout(set = %d, binding = %d) uniform %s %s;' % (sb[0], sb[1], m.group(1), m.group(2)))
            continue
        m = re.match(r'uniform sampler(Shadow)? s(\d+);', line)
        if m:
            info = samplers.get('s%s' % m.group(2), {})
            k = info.get('member')
            if k is not None and 0 <= k < len(push):
                off, bits = push[k]
                idx = '((rdpush.w[%d] >> %du) & 0x%xu)' % (off // 4, (off % 4) * 8, (1 << bits) - 1)
            else:
                idx = '0'
            heap = 'sampler_heap_cmp' if m.group(1) else 'sampler_heap'
            out.append('#define s%s %s[%s]' % (m.group(2), heap, idx))
            continue
        out.append(line)
        if line.startswith('#extension GL_EXT_samplerless_texture_functions'):
            # Further extensions, then the heap after them; compiled as impellerc's Vulkan
            # backend sees the GLSL.
            if samplers and 'sampler_heap' in binds:
                out.insert(len(out), out_head[0])
                if not for_impellerc:
                    out.append('#define IMPELLER_TARGET_VULKAN 1')
                out += out_head[1:]
            elif not for_impellerc:
                out.append('#define IMPELLER_TARGET_VULKAN 1')
    return '\n'.join(out)


def constant_shader(glsl, stage):
    """The same interface writing constants, emitting nothing or collapsing every vertex."""
    if stage == 'geom':
        return glsl[:glsl.index('void dxEmit() {')] + 'void main() {}\n'
    if stage == 'vert':
        return glsl[:glsl.index('void shaderMain() {')] + 'void main() { gl_Position = vec4(0.0); }\n'
    if stage == 'comp':
        # Poison every storage buffer word and image texel the thread grid reaches, so 'covered'
        # counts what the dispatches write even where last frame left the same values.
        head = glsl[:glsl.index('void shaderMain() {')]
        body = ['  uvec3 g = gl_GlobalInvocationID;', '  uint i = g.x + g.y * 4096u + g.z * 16777216u;']
        for m in re.finditer(r'buffer RawU(\d+) .* u(\d+);', head):
            body.append('  for (uint k = 0u; k < 4u; k++) { if (i * 4u + k < uint(u%s.d.length())) '
                        'u%s.d[i * 4u + k] = 0xdeadbeefu; }' % (m.group(2), m.group(2)))
        for m in re.finditer(r'uniform ([iu]?)image(\w+) (u\d+);', head):
            pre, dim, name = m.groups()
            coord = {'Buffer': 'int(i)', '2D': 'ivec2(g.xy)', '3D': 'ivec3(g)', '2DArray': 'ivec3(g)',
                     '1D': 'int(g.x)', '1DArray': 'ivec2(g.xy)'}.get(dim, 'ivec2(g.xy)')
            val = {'u': 'uvec4(0xdeadbeefu)', 'i': 'ivec4(-559038737)'}.get(pre, 'vec4(12345.0, -1.0, 0.5, 7.0)')
            body.append('  imageStore(%s, %s, %s);' % (name, coord, val))
        return head + 'void main() {\n' + '\n'.join(body) + '\n}\n'
    head = glsl[:glsl.index('void shaderMain() {')]
    outs = re.findall(r'layout\(location = (\d+)\) out (\w+) (pso\d+);', head)
    body = ''.join('  %s = %s(%s);\n' % (n, t, {'uvec4': '7u, 9u, 11u, 13u', 'ivec4': '7, 9, 11, 13'}.get(t, '0.123, 0.456, 0.789, 0.5'))
                   for _, t, n in outs)
    # A depth-only shader's stand-in discards everything: what changes is what its draws cover.
    return head + 'void main() {\n' + (body or '  discard;\n') + '}\n'


def r11g11b10(v):
    return (v & 0x7ff, (v >> 11) & 0x7ff, (v >> 22) & 0x3ff)


def decode(fmt, data):
    """Per pixel a tuple of integer codes, monotonic in the value (unsigned floats compare as ints)."""
    name = fmt.Name()
    if 'B10G11R11' in name or 'R11G11B10' in name:
        return [r11g11b10(v) for v in struct.unpack('<%dI' % (len(data) // 4), data)], 'r11g11b10 steps'
    if name.startswith('D16'):
        return [(x,) for x in struct.unpack('<%dH' % (len(data) // 2), data)], '16-bit depth steps'
    if name.startswith('D32') and len(data) % 4 == 0 and 'S8' not in name:
        return [(x,) for x in struct.unpack('<%dI' % (len(data) // 4), data)], 'float depth ulps'
    if name.startswith('R8G8B8A8') or name.startswith('B8G8R8A8'):
        return [tuple(data[k:k + 4]) for k in range(0, len(data), 4)], '8-bit levels'
    if 'R16G16B16A16' in name and 'FLOAT' in name.upper():
        h = struct.unpack('<%dH' % (len(data) // 2), data)
        # Half floats: sign-magnitude to a monotonic integer.
        return [tuple((x ^ 0xffff) if x & 0x8000 else (x | 0x8000) for x in h[k:k + 4]) for k in range(0, len(h), 4)], 'half ulps'
    if 'R16G16B16A16' in name:
        h = struct.unpack('<%dH' % (len(data) // 2), data)
        return [tuple(h[k:k + 4]) for k in range(0, len(h), 4)], '16-bit levels'
    return [tuple(data[k:k + 4]) for k in range(0, len(data), 4)], 'bytes (%s)' % name


def compare(fmt, ref, ours, before):
    a, unit = decode(fmt, ref)
    b, _ = decode(fmt, ours)
    z, _ = decode(fmt, before)
    # changedByDraw: pixels the exe's draws changed against the target before them (the replay starts
    # from the previous frame's targets, so a static view can leave this at 0 without saying anything
    # about coverage; see 'covered').
    hist, touched, worst = {}, 0, 0
    for p, q, r in zip(a, b, z):
        if p != r or q != r:
            touched += 1
        d = max(abs(x - y) for x, y in zip(p, q))
        if d:
            hist[d] = hist.get(d, 0) + 1
            worst = max(worst, d)
    diff = sum(hist.values())
    return {'unit': unit, 'pixels': len(a), 'changedByDraw': touched, 'differing': diff, 'max': worst,
            'histogram': {str(k): v for k, v in sorted(hist.items())[:12]}}


STAGES = {'vert': rd.ShaderStage.Vertex, 'geom': rd.ShaderStage.Geometry, 'frag': rd.ShaderStage.Pixel,
          'comp': rd.ShaderStage.Compute}


def rw_resources(pipe, refl):
    """A dispatch's read-write resources: (resource, mip, slice, our name u<slot>, view format)."""
    out = []
    for u in pipe.GetReadWriteResources(rd.ShaderStage.Compute):
        d = getattr(u, 'descriptor', u)
        rid = getattr(d, 'resource', None) or getattr(d, 'resourceId', None)
        if rid is None or int(rid) == 0:
            continue
        name = None
        try:
            name = refl.readWriteResources[u.access.index].name
        except Exception:
            pass
        fmt = d.format.Name() if hasattr(d, 'format') else ''
        out.append((rid, getattr(d, 'firstMip', 0), getattr(d, 'firstSlice', 0), name, fmt))
    return tuple(out)


def word_compare(ref, ours, cons):
    """32-bit words that differ, the largest difference between them, and what the dispatch changed."""
    n = min(len(ref), len(ours)) // 4
    a = struct.unpack('<%dI' % n, ref[:4 * n])
    b = struct.unpack('<%dI' % n, ours[:4 * n])
    c = struct.unpack('<%dI' % n, cons[:4 * n]) if cons is not None else None
    diff = [abs(x - y) for x, y in zip(a, b) if x != y]
    return {'unit': '32-bit words', 'pixels': n, 'differing': len(diff), 'max': max(diff or [0]),
            'covered': sum(1 for x, y in zip(a, c) if x != y) if c is not None else None}


def main():
    rd.InitialiseReplay(rd.GlobalEnvironment(), [])
    cap = rd.OpenCaptureFile()
    if cap.OpenFile(IN, '', None) != rd.ResultCode.Succeeded:
        say('open failed')
        return
    res, ctl = cap.OpenCapture(rd.ReplayOptions(), None)
    if res != rd.ResultCode.Succeeded:
        say('replay failed', res)
        return
    texs = {t.resourceId: t for t in ctl.GetTextures()}
    # Every texture the frame holds (what the engine must create): format, type, size, layers,
    # mips, samples.
    shapes = {}
    for t in texs.values():
        key = '%s %s %dx%dx%d layers %d mips %d samples %d' % (
            t.format.Name(), str(t.type).split('.')[-1], t.width, t.height, t.depth, t.arraysize, t.mips, t.msSamp)
        shapes[key] = shapes.get(key, 0) + 1
    json.dump(dict(sorted(shapes.items())), open(OUT + '/textures.json', 'w'), indent=1)
    hash_to_id = json.load(open(GL + '/map.json')) if os.path.exists(GL + '/map.json') else {}
    draws = {}  # (stage, module) -> [(eid, targets)]
    info = {}

    def targets(pipe):
        outs = []
        for d in pipe.GetOutputTargets():
            rid = getattr(d, 'resource', None) or getattr(d, 'resourceId', None)
            if rid is not None and int(rid) != 0:
                outs.append((rid, getattr(d, 'firstMip', 0), getattr(d, 'firstSlice', 0), 0))
        if not outs:
            # A depth-only draw (a shadow-map caster): the depth target, every sample.
            d = pipe.GetDepthTarget()
            rid = getattr(d, 'resource', None) or getattr(d, 'resourceId', None)
            if rid is not None and int(rid) != 0:
                n = max(1, texs[rid].msSamp) if rid in texs else 1
                outs = [(rid, getattr(d, 'firstMip', 0), getattr(d, 'firstSlice', 0), k) for k in range(n)]
        return tuple(outs)

    calls = {}

    def walk(actions):
        for a in actions:
            if a.children:
                walk(a.children)
            if LIST:
                # Copies, resolves, clears and indirect calls the frame makes (what else the engine needs).
                nm = a.GetName(ctl.GetStructuredFile()).split('(')[0]
                calls[nm] = calls.get(nm, 0) + 1
            if a.flags & rd.ActionFlags.Dispatch:
                ctl.SetFrameEvent(a.eventId, False)
                pipe = ctl.GetPipelineState()
                sid = pipe.GetShader(rd.ShaderStage.Compute)
                if int(sid) == 0:
                    continue
                refl = pipe.GetShaderReflection(rd.ShaderStage.Compute)
                if sid not in info:
                    info[sid] = spirv_info(bytes(refl.rawBytes))
                draws.setdefault(('comp', sid), []).append((a.eventId, rw_resources(pipe, refl)))
                continue
            if not a.flags & rd.ActionFlags.Drawcall:
                continue
            ctl.SetFrameEvent(a.eventId, False)
            pipe = ctl.GetPipelineState()
            if LIST:
                note_samplers(pipe)
            outs = None
            for st, stage in STAGES.items():
                if st == 'comp':
                    continue
                sid = pipe.GetShader(stage)
                if int(sid) == 0:
                    continue
                if sid not in info:
                    refl = pipe.GetShaderReflection(stage)
                    info[sid] = spirv_info(bytes(refl.rawBytes))
                if outs is None:
                    outs = targets(pipe)
                draws.setdefault((st, sid), []).append((a.eventId, outs))

    sampler_states = {}

    def note_samplers(pipe):
        # The sampler states the frame draws with (address modes, border colour, LOD range and
        # bias, anisotropy, comparison): set by the exe on the CPU, not in the DXBC.
        for stage in (rd.ShaderStage.Vertex, rd.ShaderStage.Pixel):
            try:
                used = pipe.GetSamplers(stage)
            except Exception as e:
                sampler_states['error'] = repr(e)
                return
            for u in used:
                smp = getattr(u, 'sampler', None) or getattr(u, 'descriptor', None)
                if smp is None:
                    continue
                key = []
                for f in ('addressU', 'addressV', 'addressW', 'filter', 'compareFunction', 'maxAnisotropy',
                          'minLOD', 'maxLOD', 'mipBias', 'borderColorValue', 'borderColorType', 'seamlessCubemaps',
                          'unnormalized'):
                    v = getattr(smp, f, None)
                    if v is None:
                        continue
                    if f == 'borderColorValue':
                        v = list(getattr(v, 'floatValue', [])) or str(v)
                    elif f == 'filter':
                        v = '%s/%s/%s/%s' % (getattr(v, 'minify', ''), getattr(v, 'magnify', ''), getattr(v, 'mip', ''),
                                             getattr(v, 'filter', ''))
                    key.append('%s=%s' % (f, v))
                k = ' '.join(key)
                sampler_states[k] = sampler_states.get(k, 0) + 1

    walk(ctl.GetRootActions())
    if LIST:
        json.dump({'samplers': sampler_states, 'calls': calls}, open(OUT + '/samplers.json', 'w'), indent=1)
        # Each module's descriptor bindings and push-constant sampler members, for SPIR-V built
        # elsewhere (impellerc) to be rebound to.
        uavs = {}
        for (st, sid), ds in draws.items():
            if st == 'comp':
                uavs[info[sid][2]] = {nm: GLSL_FORMATS[fmt] for _, outs in ds for _, _, _, nm, fmt in outs
                                      if nm and fmt in GLSL_FORMATS}
        json.dump({info[sid][2]: {'binds': info[sid][0], 'push': info[sid][1], 'uavFormats': uavs.get(info[sid][2], {})}
                   for (_, sid) in draws if info[sid][2]}, open(OUT + '/binds.json', 'w'))
        names = sorted({info[sid][2] or '' for (_, sid) in draws})
        open(OUT + '/list.txt', 'w').write('\n'.join(n for n in names if n) + '\n')
        say('listed', len(names))
        return
    results = []
    for (st, sid), ds in draws.items():
        binds, push, name = info[sid]
        idx = hash_to_id.get((name or '').split('.')[-1])
        rec = {'stage': st, 'dxvk': name, 'id': idx, 'draws': len(ds)}
        results.append(rec)
        if ONLY and idx not in ONLY:
            rec['skip'] = 'not asked'
            continue
        if idx in DONE:
            rec['skip'] = 'proven by an earlier check'
            continue
        path = '%s/%s.%s' % (GL, idx, st)
        spv_path = '%s/%s.%s.%s.spv' % (GL, idx, SPV, st) if SPV else None
        if idx is None or not os.path.exists(spv_path or path):
            rec['skip'] = 'no translation'
            continue
        src = open(path).read()
        meta = '%s/%s.json' % (GL, idx)
        samplers = {s['name']: s for s in json.load(open(meta))['samplers']} if os.path.exists(meta) else {}
        uav_formats = {}
        if st == 'comp':
            for outs in {o for _, o in ds}:
                for _, _, _, nm, fmt in outs:
                    if nm and fmt in GLSL_FORMATS:
                        uav_formats[nm] = GLSL_FORMATS[fmt]
        glsl = rebind(src, samplers, binds, push, uav_formats)
        open('%s/%s.replay.%s' % (OUT, idx, st), 'w').write(glsl)
        if spv_path:
            new, err = ctl.BuildTargetShader('main', rd.ShaderEncoding.SPIRV, open(spv_path, 'rb').read(),
                                             rd.ShaderCompileFlags(), STAGES[st])
        else:
            new, err = ctl.BuildTargetShader('main', rd.ShaderEncoding.GLSL, glsl.encode(), rd.ShaderCompileFlags(),
                                             STAGES[st])
        if int(new) == 0:
            rec['skip'] = 'build failed: ' + err[:2000]
            say(idx, st, 'build failed', err[:2000])
            continue
        cid, cerr = ctl.BuildTargetShader('main', rd.ShaderEncoding.GLSL, constant_shader(glsl, st).encode(),
                                          rd.ShaderCompileFlags(), STAGES[st])
        if int(cid) == 0:
            say(idx, st, 'stand-in failed', cerr[:500])
        rec['targets'] = []
        groups = {}
        for eid, outs in ds:
            groups.setdefault(outs, []).append(eid)
        for outs, eids in groups.items():
            if not outs:
                continue
            last = eids[-1]
            if st == 'comp':
                def grab_rw():
                    ctl.SetFrameEvent(last, True)
                    return [ctl.GetTextureData(o, rd.Subresource(m, sl, 0)) if o in texs else
                            ctl.GetBufferData(o, 0, 0) for o, m, sl, _, _ in outs]
                ref = grab_rw()
                ctl.ReplaceResource(sid, new)
                ours = grab_rw()
                ctl.RemoveReplacement(sid)
                cons = None
                if int(cid) != 0:
                    ctl.ReplaceResource(sid, cid)
                    cons = grab_rw()
                    ctl.RemoveReplacement(sid)
                for k, ((o, m, sl, nm, fmt), r, q) in enumerate(zip(outs, ref, ours)):
                    c = word_compare(r, q, cons[k] if cons else None)
                    c.update({'format': fmt or 'buffer', 'name': nm, 'mip': m, 'slice': sl, 'draws': len(eids)})
                    rec['targets'].append(c)
                continue

            def grab():
                ctl.SetFrameEvent(last, True)
                return [ctl.GetTextureData(o, rd.Subresource(m, sl, smp)) for o, m, sl, smp in outs]

            # The target before the draws is not read: the stand-in already shows what they cover,
            # and each extra replay to an event costs as much as the frame up to it.
            ref = grab()
            before = ref
            ctl.ReplaceResource(sid, new)
            ours = grab()
            ctl.RemoveReplacement(sid)
            cons = None
            if int(cid) != 0:
                ctl.ReplaceResource(sid, cid)
                cons = grab()
                ctl.RemoveReplacement(sid)
            for k, ((o, m, sl, smp), r, q, z) in enumerate(zip(outs, ref, ours, before)):
                t = texs[o]
                c = compare(t.format, r, q, z)
                if cons is not None:
                    c['covered'] = compare(t.format, r, cons[k], z)['differing']
                c.update({'format': t.format.Name(), 'size': [t.width, t.height], 'mip': m, 'slice': sl,
                          'sample': smp, 'draws': len(eids)})
                rec['targets'].append(c)
        if SPV:
            # GPU time of this shader's draws: the exe's, then ours (RenderDoc's EventGPUDuration).
            eids = {e for e, _ in ds}
            def gpu_ms():
                # The least of five replays: one is as noisy as the clocks.
                try:
                    return min(sum(r.value.d for r in ctl.FetchCounters([rd.GPUCounter.EventGPUDuration])
                                   if r.eventId in eids) for _ in range(5)) * 1000.0
                except Exception as e:
                    say('counters', repr(e))
                    return None
            rec['gpuMsExe'] = gpu_ms()
            ctl.ReplaceResource(sid, new)
            rec['gpuMsOurs'] = gpu_ms()
            ctl.RemoveReplacement(sid)
        ctl.FreeTargetResource(new)
        if int(cid) != 0:
            ctl.FreeTargetResource(cid)
        say(idx, st, json.dumps([(t['format'], t.get('covered'), t['differing'], t['max']) for t in rec['targets']]))
        # Written after every shader, so a run cut short keeps what it compared.
        json.dump(results, open(OUT + '/cmp.json', 'w'), indent=1)
    json.dump(results, open(OUT + '/cmp.json', 'w'), indent=1)
    say('done', len(results))
    ctl.Shutdown()
    cap.Shutdown()
    rd.ShutdownReplay()


try:
    main()
except Exception:
    import traceback
    say('error', traceback.format_exc())
log.close()
os._exit(0)
