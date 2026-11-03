# rdc_cmp.py: runs our translated pixel shaders against the exe's on the oracle's recorded inputs.
# Inside RenderDoc 1.46's qrenderdoc on the workstation, over a capture of the S2 oracle (DXVK's
# Vulkan, descriptor heap off):
#   HOME=<dir with UI.config> DISPLAY=<Xvfb> RDC_IN=<capture.rdc> RDC_GLSL=<dir> RDC_OUT=<dir> \
#     qrenderdoc --python <abs path>/rdc_cmp.py
# RDC_GLSL holds s<pack index>.frag (our GLSL) and s<pack index>.json (its samplers) and map.json
# (DXVK shader hash -> pack index). For every pixel shader the capture draws with, the script keeps
# the frame's targets after its last draw, swaps DXVK's SPIR-V of the exe's shader for ours (the same
# GLSL body, its declarations rebound to the module's descriptor sets, bindings and push-constant
# sampler indices, compiled by RenderDoc's glslang), replays to the same event and compares every
# colour target. Same draws, constants, textures and GPU: the difference is the translation.
# Writes RDC_OUT/cmp.json and log.txt.
import json
import os
import re
import struct

import renderdoc as rd

IN, GL, OUT = os.environ['RDC_IN'], os.environ['RDC_GLSL'], os.environ['RDC_OUT']
# RDC_ONLY: a comma list of pack indices to compare (default: every shader).
ONLY = {int(x) for x in os.environ.get('RDC_ONLY', '').split(',') if x}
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


def rebind(src, samplers, binds, push):
    """Our GLSL with Impeller's declarations replaced by the DXVK module's descriptors."""
    out = []
    words = max([o // 4 + 1 for o, _ in push] or [1])
    out_head = ['#extension GL_EXT_nonuniform_qualifier : require',
                'layout(set = %d, binding = %d) uniform sampler sampler_heap[];' % binds.get('sampler_heap', (0, 0)),
                'layout(push_constant) uniform RdPush { uint w[%d]; } rdpush;' % words]
    textures = {}
    for line in src.split('\n'):
        m = re.match(r'uniform (\w+) \{ uvec4 data\[(\d+)\]; \} (cb\d+);', line)
        if m:
            sb = binds[m.group(3)]
            out.append('layout(set = %d, binding = %d, std140) %s' % (sb[0], sb[1], line))
            continue
        m = re.match(r'uniform ([iu]?)sampler(\w+?)(Shadow)? (\w+);', line)
        if m and m.group(4) in samplers:
            pre, dim, shadow, name = m.groups()
            info = samplers[name]
            t = 't%d' % info['texture']
            if t not in textures:
                textures[t] = 1
                sb = binds[t]
                out.append('layout(set = %d, binding = %d) uniform %stexture%s rd_%s;' % (sb[0], sb[1], pre, dim, t))
            k = info['member']
            if k is not None and k < len(push):
                off, bits = push[k]
                idx = '((rdpush.w[%d] >> %du) & 0x%xu)' % (off // 4, (off % 4) * 8, (1 << bits) - 1)
            else:
                idx = '0'
            out.append('#define %s %ssampler%s%s(rd_%s, sampler_heap[%s])' % (name, pre, dim, shadow or '', t, idx))
            continue
        out.append(line)
        if line.startswith('#version'):
            out += out_head
    return '\n'.join(out)


def constant_shader(glsl):
    """The same interface writing constants to every target: what the draws cover."""
    head = glsl[:glsl.index('void shaderMain() {')]
    outs = re.findall(r'layout\(location = (\d+)\) out (\w+) (pso\d+);', head)
    body = ''.join('  %s = %s(%s);\n' % (n, t, {'uvec4': '7u, 9u, 11u, 13u', 'ivec4': '7, 9, 11, 13'}.get(t, '0.123, 0.456, 0.789, 0.5'))
                   for _, t, n in outs)
    return head + 'void main() {\n' + body + '}\n'


def r11g11b10(v):
    return (v & 0x7ff, (v >> 11) & 0x7ff, (v >> 22) & 0x3ff)


def decode(fmt, data):
    """Per pixel a tuple of integer codes, monotonic in the value (unsigned floats compare as ints)."""
    name = fmt.Name()
    if 'B10G11R11' in name or 'R11G11B10' in name:
        return [r11g11b10(v) for v in struct.unpack('<%dI' % (len(data) // 4), data)], 'r11g11b10 steps'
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
    say('encodings', [str(e) for e in ctl.GetTargetShaderEncodings()])
    texs = {t.resourceId: t for t in ctl.GetTextures()}
    hash_to_idx = json.load(open(GL + '/map.json'))
    draws = {}  # pixel shader module -> [(eid, outputs)]
    info = {}

    def walk(actions):
        for a in actions:
            if a.children:
                walk(a.children)
            if not a.flags & rd.ActionFlags.Drawcall:
                continue
            ctl.SetFrameEvent(a.eventId, False)
            pipe = ctl.GetPipelineState()
            sid = pipe.GetShader(rd.ShaderStage.Pixel)
            if int(sid) == 0:
                continue
            if sid not in info:
                refl = pipe.GetShaderReflection(rd.ShaderStage.Pixel)
                info[sid] = spirv_info(bytes(refl.rawBytes))
            outs = []
            for d in pipe.GetOutputTargets():
                rid = getattr(d, 'resource', None) or getattr(d, 'resourceId', None)
                if rid is not None and int(rid) != 0:
                    outs.append((rid, getattr(d, 'firstMip', 0), getattr(d, 'firstSlice', 0)))
            draws.setdefault(sid, []).append((a.eventId, tuple(outs)))

    walk(ctl.GetRootActions())
    results = []
    for sid, ds in draws.items():
        binds, push, name = info[sid]
        key = (name or '').split('.')[-1]
        idx = hash_to_idx.get(key)
        rec = {'dxvk': name, 'pack': idx, 'draws': len(ds)}
        results.append(rec)
        if ONLY and idx not in ONLY:
            continue
        if idx is None or not os.path.exists('%s/s%d.frag' % (GL, idx)):
            rec['skip'] = 'no translation'
            continue
        src = open('%s/s%d.frag' % (GL, idx)).read()
        samplers = {s['name']: s for s in json.load(open('%s/s%d.json' % (GL, idx)))['samplers']}
        glsl = rebind(src, samplers, binds, push)
        open('%s/s%d.replay.frag' % (OUT, idx), 'w').write(glsl)
        new, err = ctl.BuildTargetShader('main', rd.ShaderEncoding.GLSL, glsl.encode(), rd.ShaderCompileFlags(),
                                         rd.ShaderStage.Pixel)
        if int(new) == 0:
            rec['skip'] = 'build failed: ' + err[:2000]
            say(idx, 'build failed', err[:2000])
            continue
        const = constant_shader(glsl)
        cid, cerr = ctl.BuildTargetShader('main', rd.ShaderEncoding.GLSL, const.encode(), rd.ShaderCompileFlags(),
                                          rd.ShaderStage.Pixel)
        if int(cid) == 0:
            say(idx, 'constant shader failed', cerr[:500])
        rec['targets'] = []
        # Each set of targets the shader draws into is compared after its last draw: the full
        # subresource each draw renders to, ours against the exe's. A shader that writes constants
        # shows which pixels the draws cover ('covered'); 0 there means the check saw nothing.
        groups = {}
        for eid, outs in ds:
            groups.setdefault(outs, []).append(eid)
        for outs, eids in groups.items():
            last = eids[-1]

            def grab():
                ctl.SetFrameEvent(last, True)
                return [ctl.GetTextureData(o, rd.Subresource(m, sl, 0)) for o, m, sl in outs]

            ctl.SetFrameEvent(eids[0] - 1, True)
            before = [ctl.GetTextureData(o, rd.Subresource(m, sl, 0)) for o, m, sl in outs]
            ref = grab()
            ctl.ReplaceResource(sid, new)
            ours = grab()
            ctl.RemoveReplacement(sid)
            cons = None
            if int(cid) != 0:
                ctl.ReplaceResource(sid, cid)
                cons = grab()
                ctl.RemoveReplacement(sid)
            for k, ((o, m, sl), r, q, z) in enumerate(zip(outs, ref, ours, before)):
                t = texs[o]
                c = compare(t.format, r, q, z)
                if cons is not None:
                    c['covered'] = compare(t.format, r, cons[k], z)['differing']
                c.update({'format': t.format.Name(), 'size': [t.width, t.height], 'mip': m, 'slice': sl,
                          'draws': len(eids)})
                rec['targets'].append(c)
        ctl.FreeTargetResource(new)
        if int(cid) != 0:
            ctl.FreeTargetResource(cid)
        say(idx, json.dumps(rec['targets']))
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
