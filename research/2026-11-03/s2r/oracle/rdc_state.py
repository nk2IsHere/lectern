# rdc_state.py: one RenderDoc capture of the S2 oracle written out draw by draw, for checking the
# port's S2 frame against the exe's: every draw's and dispatch's shaders, constant buffers, bound
# textures and samplers, vertex and index buffers, raster, depth and blend state, viewport and
# targets, and each render pass's targets at its end. Runs inside RenderDoc 1.46's qrenderdoc on
# the workstation:
#   HOME=<dir> DISPLAY=<Xvfb> RDC_IN=<capture.rdc> RDC_OUT=<dir> qrenderdoc --python <abs>/rdc_state.py
# Writes <dir>/frame.jsonl (one record per action), <dir>/blob/<sha1>.bin (constant buffers, the
# first bytes of vertex buffers, index ranges; each once), <dir>/tex.json (every texture's
# description and the sha1 of its first mip and slice), <dir>/target/<eid>_<k>.bin.z (each colour
# and depth target at the end of its pass, raw, zlib) and <dir>/log.txt.
import hashlib
import json
import os
import struct
import traceback
import zlib

import renderdoc as rd

IN, OUT = os.environ['RDC_IN'], os.environ['RDC_OUT']
for d in ('blob', 'target'):
    os.makedirs('%s/%s' % (OUT, d), exist_ok=True)
log = open(OUT + '/log.txt', 'w')
seen = set()
TEXS = {}
RW_BEFORE = []
# Events whose bound textures are written out whole (every layer of mip 0), the inputs a pass check
# needs that no render pass's targets hold (compute-written images): RDC_INPUTS=<eid,eid…>.
FULL_VB = os.environ.get('RDC_FULL_VB') == '1'
# RDC_FULL_VB_MAX: the largest buffer RDC_FULL_VB writes whole (a particle draw's ring chunk).
FULL_VB_MAX = int(os.environ.get('RDC_FULL_VB_MAX') or 65536)
INPUTS_AT = set(x for x in os.environ.get('RDC_INPUTS', '').split(',') if x)


def say(*a):
    log.write(' '.join(str(x) for x in a) + '\n')
    log.flush()


def blob(data):
    data = bytes(data)
    h = hashlib.sha1(data).hexdigest()
    if h not in seen:
        seen.add(h)
        open('%s/blob/%s.bin' % (OUT, h), 'wb').write(data)
    return h


def module_name(b):
    w = struct.unpack('<%dI' % (len(b) // 4), b)
    i = 5
    while i < len(w):
        op, n = w[i] & 0xffff, w[i] >> 16
        if op == 7:
            return struct.pack('<%dI' % (n - 2), *w[i + 2:i + n]).split(b'\0')[0].decode()
        i += n
    return None


def ename(x):
    return str(x).split('.')[-1]


def fmt(f):
    return f.Name()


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
    sf = ctl.GetStructuredFile()
    texs = {t.resourceId: t for t in ctl.GetTextures()}
    TEXS.update(texs)
    tex_out = {}

    def tex(rid):
        k = str(int(rid))
        if k not in tex_out and rid in texs:
            t = texs[rid]
            e = {'w': t.width, 'h': t.height, 'd': t.depth, 'layers': t.arraysize, 'mips': t.mips,
                 'samples': t.msSamp, 'fmt': fmt(t.format), 'type': ename(t.type)}
            try:
                e['sha1'] = hashlib.sha1(bytes(ctl.GetTextureData(rid, rd.Subresource(0, 0, 0)))).hexdigest()
            except Exception:
                pass
            tex_out[k] = e
        return k

    out = open(OUT + '/frame.jsonl', 'w')
    pass_no = [0]
    prev = [0]

    def walk(actions, path):
        for a in actions:
            name = a.GetName(sf)
            if a.children:
                walk(a.children, path + [name])
            f = a.flags
            if f & rd.ActionFlags.BeginPass:
                pass_no[0] += 1
            if not (f & (rd.ActionFlags.Drawcall | rd.ActionFlags.Dispatch | rd.ActionFlags.Clear |
                         rd.ActionFlags.Copy | rd.ActionFlags.Resolve | rd.ActionFlags.EndPass)):
                continue
            ctl.SetFrameEvent(a.eventId, True)
            rec = {'eid': a.eventId, 'name': name, 'pass': pass_no[0], 'flags': int(f)}
            try:
                if f & (rd.ActionFlags.Drawcall | rd.ActionFlags.Dispatch):
                    action(ctl, a, rec, tex)
                    if str(a.eventId) in INPUTS_AT:
                        inputs(ctl, rec)
                    if RW_BEFORE:
                        # A written buffer's contents before the call.
                        ctl.SetFrameEvent(prev[0], True)
                        for e, res, off, size in RW_BEFORE:
                            e['before'] = blob(ctl.GetBufferData(res, off, size))
                        del RW_BEFORE[:]
                        ctl.SetFrameEvent(a.eventId, True)
                if f & rd.ActionFlags.EndPass:
                    targets(ctl, a, rec, tex)
            except Exception:
                rec['error'] = traceback.format_exc()
            out.write(json.dumps(rec) + '\n')
            prev[0] = a.eventId

    walk(ctl.GetRootActions(), [])
    out.close()
    json.dump(tex_out, open(OUT + '/tex.json', 'w'), indent=0)
    say('done', len(seen), 'blobs', len(tex_out), 'textures')
    ctl.Shutdown()
    cap.Shutdown()
    rd.ShutdownReplay()


def action(ctl, a, rec, tex):
    pipe = ctl.GetPipelineState()
    vk = ctl.GetVulkanPipelineState()
    compute = bool(a.flags & rd.ActionFlags.Dispatch)
    stages = [rd.ShaderStage.Compute] if compute else [rd.ShaderStage.Vertex, rd.ShaderStage.Geometry,
                                                       rd.ShaderStage.Pixel]
    rec['stages'] = {}
    for s in stages:
        refl = pipe.GetShaderReflection(s)
        if refl is None:
            continue
        rec['stages'][ename(s)] = stage(ctl, pipe, s, refl, tex)
    if compute:
        rec['dispatch'] = list(a.dispatchDimension)
        return
    rec['draw'] = {'indexed': bool(a.flags & rd.ActionFlags.Indexed), 'numIndices': a.numIndices,
                   'numInstances': a.numInstances, 'indexOffset': a.indexOffset, 'baseVertex': a.baseVertex,
                   'vertexOffset': a.vertexOffset, 'instanceOffset': a.instanceOffset}
    rec['topology'] = ename(pipe.GetPrimitiveTopology())
    vi = vk.vertexInput
    rec['attributes'] = [{'location': x.location, 'binding': x.binding, 'format': fmt(x.format),
                          'offset': x.byteOffset} for x in vi.attributes]
    rec['vbs'] = []
    for vb in vi.vertexBuffers:
        if int(vb.resourceId) == 0:
            rec['vbs'].append(None)
            continue
        # The first vertices identify the mesh stream the draw reads.
        n = min(vb.byteSize, max(vb.byteStride, 1) * 64) if vb.byteSize else vb.byteStride * 64
        # RDC_FULL_VB=1: small buffers whole (a text's vertex colours).
        if FULL_VB and vb.byteSize and vb.byteSize <= FULL_VB_MAX:
            n = vb.byteSize
        rec['vbs'].append({'res': int(vb.resourceId), 'offset': vb.byteOffset, 'stride': vb.byteStride,
                           'size': vb.byteSize,
                           'head': blob(ctl.GetBufferData(vb.resourceId, vb.byteOffset, n))})
    ib = vk.inputAssembly.indexBuffer
    if rec['draw']['indexed'] and int(ib.resourceId) != 0:
        stride = ib.byteStride or 2
        rec['ib'] = {'res': int(ib.resourceId), 'offset': ib.byteOffset, 'stride': stride,
                     'range': blob(ctl.GetBufferData(ib.resourceId, ib.byteOffset + a.indexOffset * stride,
                                                     min(a.numIndices, 4096) * stride))}
    r, ds = vk.rasterizer, vk.depthStencil
    rec['raster'] = {'cull': ename(r.cullMode), 'frontCCW': r.frontCCW, 'depthClamp': r.depthClampEnable,
                     'depthBias': [r.depthBiasEnable, r.depthBias, r.depthBiasClamp, r.slopeScaledDepthBias],
                     'fill': ename(r.fillMode)}
    rec['depth'] = {'test': ds.depthTestEnable, 'write': ds.depthWriteEnable, 'func': ename(ds.depthFunction),
                    'stencil': ds.stencilTestEnable,
                    'front': [ename(ds.frontFace.function), ename(ds.frontFace.passOperation),
                              ds.frontFace.reference, ds.frontFace.compareMask, ds.frontFace.writeMask]}
    rec['blends'] = [{'on': b.enabled, 'mask': b.writeMask,
                      'c': [ename(b.colorBlend.source), ename(b.colorBlend.destination),
                            ename(b.colorBlend.operation)],
                      'a': [ename(b.alphaBlend.source), ename(b.alphaBlend.destination),
                            ename(b.alphaBlend.operation)]} for b in pipe.GetColorBlends()]
    vp = pipe.GetViewport(0)
    sc = pipe.GetScissor(0)
    rec['viewport'] = [vp.x, vp.y, vp.width, vp.height, vp.minDepth, vp.maxDepth]
    rec['scissor'] = [sc.x, sc.y, sc.width, sc.height]
    rec['outputs'] = [{'res': tex(t.resource), 'mip': t.firstMip, 'slice': t.firstSlice}
                      for t in pipe.GetOutputTargets() if int(t.resource) != 0]
    dt = pipe.GetDepthTarget()
    if int(dt.resource) != 0:
        rec['depthTarget'] = {'res': tex(dt.resource), 'mip': dt.firstMip, 'slice': dt.firstSlice}


def stage(ctl, pipe, s, refl, tex):
    o = {'shader': module_name(bytes(refl.rawBytes)), 'cb': {}, 'push': {}, 'tex': {}, 'smp': [], 'rw': {}}
    for i, c in enumerate(refl.constantBlocks):
        if not c.bufferBacked:
            obj = pipe.GetComputePipelineObject() if s == rd.ShaderStage.Compute else \
                pipe.GetGraphicsPipelineObject()
            vars_ = ctl.GetCBufferVariableContents(obj, pipe.GetShader(s), s, pipe.GetShaderEntryPoint(s), i,
                                                   rd.ResourceId.Null(), 0, 0)
            o['push'] = {v.name: v.value.u32v[0] for v in vars_}
    for u in pipe.GetConstantBlocks(s):
        c = refl.constantBlocks[u.access.index]
        if not c.bufferBacked:
            continue
        d = u.descriptor
        o['cb'][c.name] = blob(ctl.GetBufferData(d.resource, d.byteOffset, d.byteSize))
    for u in pipe.GetReadOnlyResources(s):
        r = refl.readOnlyResources[u.access.index]
        d = u.descriptor
        if int(d.resource) == 0:
            continue
        e = {'res': tex(d.resource), 'view': fmt(d.format), 'mips': [d.firstMip, d.numMips],
             'slices': [d.firstSlice, d.numSlices]}
        if d.resource not in TEXS:
            # A texel or structured buffer: its contents as this call reads them.
            e.update({'buffer': True, 'offset': d.byteOffset, 'size': d.byteSize,
                      'data': blob(ctl.GetBufferData(d.resource, d.byteOffset, d.byteSize))})
        o['tex'][r.name] = e
    for u in pipe.GetSamplers(s):
        sm = u.sampler
        fl = sm.filter
        o['smp'].append({'slot': u.access.index, 'heap': u.access.arrayElement,
                         'addr': [ename(x) for x in (sm.addressU, sm.addressV, sm.addressW)],
                         'filter': [ename(x) for x in (fl.minify, fl.magnify, fl.mip, fl.filter)],
                         'cmp': ename(sm.compareFunction), 'aniso': sm.maxAnisotropy,
                         'lod': [sm.minLOD, sm.maxLOD, sm.mipBias]})
    if s == rd.ShaderStage.Compute:
        for u in pipe.GetReadWriteResources(s):
            r = refl.readWriteResources[u.access.index]
            d = u.descriptor
            if int(d.resource) == 0:
                continue
            e = {'res': tex(d.resource), 'offset': d.byteOffset, 'size': d.byteSize,
                 'mip': d.firstMip, 'slice': d.firstSlice, 'view': fmt(d.format)}
            if d.resource not in TEXS:
                e['buffer'] = True
                e['after'] = blob(ctl.GetBufferData(d.resource, d.byteOffset, d.byteSize))
                RW_BEFORE.append((e, d.resource, d.byteOffset, d.byteSize))
            o['rw'][r.name] = e
    return o


def inputs(ctl, rec):
    rec['inputs'] = {}
    for st in rec.get('stages', {}).values():
        for name, e in st.get('tex', {}).items():
            if e.get('buffer'):
                continue
            rid = next((r for r in TEXS if str(int(r)) == e['res']), None)
            if rid is None:
                continue
            t = TEXS[rid]
            n = max(t.arraysize, t.depth)
            files = []
            for sl in range(n):
                data = bytes(ctl.GetTextureData(rid, rd.Subresource(0, sl, 0)))
                fname = 'in_%d_%s_%d.bin.z' % (rec['eid'], e['res'], sl)
                open('%s/target/%s' % (OUT, fname), 'wb').write(zlib.compress(data, 6))
                files.append(fname)
            rec['inputs'][e['res']] = files


def targets(ctl, a, rec, tex):
    rec['targets'] = []
    pipe = ctl.GetPipelineState()
    subs = {int(t.resource): (t.firstMip, t.firstSlice) for t in pipe.GetOutputTargets()}
    dt = pipe.GetDepthTarget()
    subs.setdefault(int(dt.resource), (dt.firstMip, dt.firstSlice))
    for k, o in enumerate(list(a.outputs) + [a.depthOut]):
        if int(o) == 0:
            continue
        rid = tex(o)
        mip, sl = subs.get(int(o), (0, 0))
        data = bytes(ctl.GetTextureData(o, rd.Subresource(mip, sl, 0)))
        name = '%05d_%d.bin.z' % (a.eventId, k)
        open('%s/target/%s' % (OUT, name), 'wb').write(zlib.compress(data, 6))
        rec['targets'].append({'res': rid, 'file': name, 'bytes': len(data), 'depth': k == len(a.outputs),
                               'mip': mip, 'slice': sl})


try:
    main()
except Exception:
    say(traceback.format_exc())
log.close()
os._exit(0)
