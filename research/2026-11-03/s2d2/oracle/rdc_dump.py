# rdc_dump.py: writes out everything one recorded draw or dispatch needs, for metal_replay.swift to
# run our translation of it on Metal. Inside RenderDoc 1.46's qrenderdoc on the workstation:
#   HOME=<dir> DISPLAY=<Xvfb> RDC_IN=<capture.rdc> RDC_GLSL=<dir with map.json> RDC_OUT=<dir> \
#     RDC_ONLY=<ids> qrenderdoc --python <abs path>/rdc_dump.py
# Per id (a pixel or compute shader of the capture), its last draw or dispatch goes to
# RDC_OUT/<id>/: state.json (draw parameters, vertex layout, raster, depth and blend state,
# viewport, each stage's constant buffers, textures, texel buffers, samplers and push values, the
# targets) and the bytes it reads: buffers, the subresources each texture view covers, and each
# target before and after the call.
import json
import os
import struct
import traceback

import renderdoc as rd

IN, GL, OUT = os.environ['RDC_IN'], os.environ['RDC_GLSL'], os.environ['RDC_OUT']
ONLY = {x for x in os.environ.get('RDC_ONLY', '').split(',') if x}
os.makedirs(OUT, exist_ok=True)
log = open(OUT + '/log.txt', 'w')


def say(*a):
    log.write(' '.join(str(x) for x in a) + '\n')
    log.flush()


def module_name(b):
    w = struct.unpack('<%dI' % (len(b) // 4), b)
    i = 5
    while i < len(w):
        op, n = w[i] & 0xffff, w[i] >> 16
        if op == 7:
            return struct.pack('<%dI' % (n - 2), *w[i + 2:i + n]).split(b'\0')[0].decode()
        i += n
    return None


def plain(f):
    """A ResourceFormat as JSON."""
    return {'name': f.Name(), 'compCount': f.compCount, 'compByteWidth': f.compByteWidth,
            'compType': str(f.compType).split('.')[-1], 'type': str(f.type).split('.')[-1],
            'bgra': f.BGRAOrder(), 'srgb': f.SRGBCorrected()}


def border(smp):
    v = getattr(smp, 'borderColorValue', None)
    return list(getattr(v, 'floatValue', [])) if v is not None else None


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
    hash_to_id = json.load(open(GL + '/map.json'))
    last = {}  # id -> (action, previous event)
    prev = [0]

    def walk(actions):
        for a in actions:
            if a.children:
                walk(a.children)
            if a.flags & (rd.ActionFlags.Drawcall | rd.ActionFlags.Dispatch):
                ctl.SetFrameEvent(a.eventId, False)
                pipe = ctl.GetPipelineState()
                stage = rd.ShaderStage.Compute if a.flags & rd.ActionFlags.Dispatch else rd.ShaderStage.Pixel
                refl = pipe.GetShaderReflection(stage)
                if refl is not None:
                    idx = hash_to_id.get((module_name(bytes(refl.rawBytes)) or '').split('.')[-1])
                    if idx and (not ONLY or idx in ONLY):
                        last[idx] = (a, prev[0])
            prev[0] = a.eventId

    walk(ctl.GetRootActions())
    for idx, (a, before_eid) in sorted(last.items()):
        try:
            dump(ctl, texs, idx, a, before_eid)
        except Exception:
            say(idx, traceback.format_exc())
    say('done', len(last))
    ctl.Shutdown()
    cap.Shutdown()
    rd.ShutdownReplay()


def tex_info(t):
    return {'format': plain(t.format), 'type': str(t.type).split('.')[-1], 'width': t.width, 'height': t.height,
            'depth': t.depth, 'arraysize': t.arraysize, 'mips': t.mips, 'samples': t.msSamp}


def dump(ctl, texs, idx, a, before_eid):
    d = '%s/%s' % (OUT, idx)
    os.makedirs(d, exist_ok=True)
    blobs = [0]

    def blob(data, hint):
        name = '%s_%d.bin' % (hint, blobs[0])
        blobs[0] += 1
        open('%s/%s' % (d, name), 'wb').write(bytes(data))
        return name

    compute = bool(a.flags & rd.ActionFlags.Dispatch)
    ctl.SetFrameEvent(a.eventId, False)
    pipe = ctl.GetPipelineState()
    vk = ctl.GetVulkanPipelineState()
    st = {'event': a.eventId, 'kind': 'dispatch' if compute else 'draw', 'id': idx}
    stages = [rd.ShaderStage.Compute] if compute else [rd.ShaderStage.Vertex, rd.ShaderStage.Pixel]
    st['shaders'] = {}
    for stage in stages:
        refl = pipe.GetShaderReflection(stage)
        st['shaders'][str(stage).split('.')[-1]] = module_name(bytes(refl.rawBytes)) if refl else None
    if compute:
        st['dispatch'] = list(a.dispatchDimension)
    else:
        st['draw'] = {'indexed': bool(a.flags & rd.ActionFlags.Indexed), 'numIndices': a.numIndices,
                      'numInstances': a.numInstances, 'indexOffset': a.indexOffset, 'baseVertex': a.baseVertex,
                      'vertexOffset': a.vertexOffset, 'instanceOffset': a.instanceOffset}
        st['topology'] = str(pipe.GetPrimitiveTopology()).split('.')[-1]
        vi = vk.vertexInput
        st['attributes'] = [{'location': x.location, 'binding': x.binding, 'format': plain(x.format),
                             'byteOffset': x.byteOffset} for x in vi.attributes]
        st['bindings'] = [{'binding': x.vertexBufferBinding, 'perInstance': x.perInstance,
                           'divisor': x.instanceDivisor} for x in vi.bindings]
        ib = vk.inputAssembly.indexBuffer
        need_vertices = 0
        if st['draw']['indexed'] and int(ib.resourceId) != 0:
            stride = ib.byteStride or 2
            data = ctl.GetBufferData(ib.resourceId, ib.byteOffset + a.indexOffset * stride, a.numIndices * stride)
            st['indexBuffer'] = {'stride': stride, 'file': blob(data, 'ib')}
            ids = struct.unpack('<%d%s' % (a.numIndices, 'H' if stride == 2 else 'I'), data)
            need_vertices = (max(ids) if ids else 0) + a.baseVertex + 1
        else:
            need_vertices = a.vertexOffset + a.numIndices
        st['vertexBuffers'] = []
        per_inst = {b['binding']: b['perInstance'] for b in st['bindings']}
        for k, vb in enumerate(vi.vertexBuffers):
            if int(vb.resourceId) == 0:
                st['vertexBuffers'].append(None)
                continue
            count = (a.instanceOffset + a.numInstances) if per_inst.get(k) else need_vertices
            size = vb.byteStride * count if vb.byteStride else vb.byteSize
            size = min(size, vb.byteSize) if vb.byteSize else size
            st['vertexBuffers'].append({'stride': vb.byteStride, 'file': blob(
                ctl.GetBufferData(vb.resourceId, vb.byteOffset, size), 'vb')})
        r, ds = vk.rasterizer, vk.depthStencil
        st['raster'] = {'cull': str(r.cullMode).split('.')[-1], 'frontCCW': r.frontCCW,
                        'depthClamp': r.depthClampEnable, 'depthBias': r.depthBiasEnable,
                        'fill': str(r.fillMode).split('.')[-1]}
        st['depth'] = {'test': ds.depthTestEnable, 'write': ds.depthWriteEnable,
                       'func': str(ds.depthFunction).split('.')[-1], 'stencil': ds.stencilTestEnable}
        st['blends'] = []
        for b in pipe.GetColorBlends():
            st['blends'].append({'enabled': b.enabled, 'writeMask': b.writeMask,
                                 'color': [str(b.colorBlend.source).split('.')[-1],
                                           str(b.colorBlend.destination).split('.')[-1],
                                           str(b.colorBlend.operation).split('.')[-1]],
                                 'alpha': [str(b.alphaBlend.source).split('.')[-1],
                                           str(b.alphaBlend.destination).split('.')[-1],
                                           str(b.alphaBlend.operation).split('.')[-1]],
                                 'logic': b.logicOperationEnabled})
        st['blendFactor'] = list(vk.colorBlend.blendFactor)
        vp = pipe.GetViewport(0)
        sc = pipe.GetScissor(0)
        st['viewport'] = [vp.x, vp.y, vp.width, vp.height, vp.minDepth, vp.maxDepth]
        st['scissor'] = [sc.x, sc.y, sc.width, sc.height]
    st['stages'] = {}
    for stage in stages:
        st['stages'][str(stage).split('.')[-1]] = stage_resources(ctl, pipe, texs, stage, blob)
    # Targets: before (the event before) and after the call.
    outs = []
    if not compute:
        for k, t in enumerate(pipe.GetOutputTargets()):
            if int(t.resource) == 0:
                outs.append(None)
                continue
            _rids[int(t.resource)] = t.resource
            outs.append({'slot': k, 'resource': int(t.resource), 'mip': t.firstMip, 'slice': t.firstSlice,
                         'viewFormat': plain(t.format), 'texture': tex_info(texs[t.resource])})
        dt = pipe.GetDepthTarget()
        _rids[int(dt.resource)] = dt.resource
        st['depthTarget'] = ({'resource': int(dt.resource), 'mip': dt.firstMip, 'slice': dt.firstSlice,
                              'texture': tex_info(texs[dt.resource])} if int(dt.resource) != 0 else None)
    st['targets'] = outs
    for when, eid in (('before', before_eid), ('after', a.eventId)):
        ctl.SetFrameEvent(eid, True)
        for o in outs:
            if o:
                o[when] = blob(ctl.GetTextureData(res_id(texs, o['resource']),
                                                  rd.Subresource(o['mip'], o['slice'], 0)), 'rt' + when)
        if not compute and st['depthTarget'] and when == 'before':
            dtg = st['depthTarget']
            data = ctl.GetTextureData(res_id(texs, dtg['resource']), rd.Subresource(dtg['mip'], dtg['slice'], 0))
            dtg['before'] = blob(data, 'depth')
            dtg['bytes'] = len(data)
        if compute:
            for u in st['stages']['Compute'].get('rw', []):
                rid = res_id(texs, u['resource'], u.get('buffer'))
                if u.get('buffer'):
                    data = ctl.GetBufferData(rid, u['byteOffset'], u['byteSize'])
                else:
                    data = ctl.GetTextureData(rid, rd.Subresource(u['firstMip'], u['firstSlice'], 0))
                u[when] = blob(data, 'rw' + when)
    json.dump(st, open(d + '/state.json', 'w'), indent=1)
    say(idx, 'event', a.eventId, 'blobs', blobs[0])


_rids = {}


def res_id(texs, n, buffer=False):
    """The ResourceId for an int recorded in state.json."""
    return _rids[n]


def stage_resources(ctl, pipe, texs, stage, blob):
    refl = pipe.GetShaderReflection(stage)
    out = {'cbuffers': {}, 'push': {}, 'textures': {}, 'samplers': [], 'rw': []}
    for i, c in enumerate(refl.constantBlocks):
        if not c.bufferBacked:
            vars_ = ctl.GetCBufferVariableContents(pipe.GetGraphicsPipelineObject() if stage != rd.ShaderStage.Compute
                                                   else pipe.GetComputePipelineObject(), pipe.GetShader(stage),
                                                   stage, pipe.GetShaderEntryPoint(stage), i, rd.ResourceId.Null(),
                                                   0, 0)
            out['push'] = {v.name: v.value.u32v[0] for v in vars_}
    for u in pipe.GetConstantBlocks(stage):
        c = refl.constantBlocks[u.access.index]
        if not c.bufferBacked:
            continue
        d = u.descriptor
        _rids[int(d.resource)] = d.resource
        out['cbuffers'][c.name] = {'size': d.byteSize, 'declared': c.byteSize,
                                   'file': blob(ctl.GetBufferData(d.resource, d.byteOffset, d.byteSize), c.name)}
    for u in pipe.GetReadOnlyResources(stage):
        r = refl.readOnlyResources[u.access.index]
        d = u.descriptor
        if int(d.resource) == 0:
            continue
        _rids[int(d.resource)] = d.resource
        e = {'resource': int(d.resource), 'viewFormat': plain(d.format), 'textureType': str(r.textureType).split('.')[-1],
             'swizzle': [str(getattr(d.swizzle, c)).split('.')[-1] for c in ('red', 'green', 'blue', 'alpha')]}
        if d.resource in texs:
            t = texs[d.resource]
            e.update({'texture': tex_info(t), 'firstMip': d.firstMip, 'numMips': d.numMips,
                      'firstSlice': d.firstSlice, 'numSlices': d.numSlices, 'files': {}})
            for m in range(d.firstMip, d.firstMip + d.numMips):
                slices = range(d.firstSlice, d.firstSlice + d.numSlices) if t.depth <= 1 else [0]
                for s in slices:
                    e['files']['%d_%d' % (m, s)] = blob(ctl.GetTextureData(d.resource, rd.Subresource(m, s, 0)),
                                                        r.name)
        else:
            e.update({'buffer': True, 'byteOffset': d.byteOffset, 'byteSize': d.byteSize,
                      'elementByteSize': d.elementByteSize,
                      'file': blob(ctl.GetBufferData(d.resource, d.byteOffset, d.byteSize), r.name)})
        out['textures'][r.name] = e
    for u in pipe.GetSamplers(stage):
        s = u.sampler
        f = s.filter
        out['samplers'].append({'heapIndex': u.access.arrayElement,
                                'address': [str(x).split('.')[-1] for x in (s.addressU, s.addressV, s.addressW)],
                                'filter': [str(x).split('.')[-1] for x in (f.minify, f.magnify, f.mip, f.filter)],
                                'compare': str(s.compareFunction).split('.')[-1], 'maxAnisotropy': s.maxAnisotropy,
                                'minLOD': s.minLOD, 'maxLOD': s.maxLOD, 'mipBias': s.mipBias, 'border': border(s),
                                'unnormalized': s.unnormalized})
    if stage == rd.ShaderStage.Compute:
        for u in pipe.GetReadWriteResources(stage):
            r = refl.readWriteResources[u.access.index]
            d = u.descriptor
            if int(d.resource) == 0:
                continue
            _rids[int(d.resource)] = d.resource
            e = {'name': r.name, 'resource': int(d.resource), 'viewFormat': plain(d.format),
                 'textureType': str(r.textureType).split('.')[-1]}
            if d.resource in texs:
                e.update({'texture': tex_info(texs[d.resource]), 'firstMip': d.firstMip, 'firstSlice': d.firstSlice})
            else:
                e.update({'buffer': True, 'byteOffset': d.byteOffset, 'byteSize': d.byteSize})
            out['rw'].append(e)
    return out


try:
    main()
except Exception:
    say(traceback.format_exc())
log.close()
os._exit(0)
