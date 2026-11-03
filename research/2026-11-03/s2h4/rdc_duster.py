# rdc_duster.py: from one RenderDoc capture of the S2 oracle (DXVK's Vulkan),
# every Enlighten duster dispatch's inputs and output: its uniform blocks,
# the moment shadow map array it samples (every layer of the mip it reads), the
# input-point buffer and the visibility buffer after the dispatch. Runs
# inside qrenderdoc on the workstation (see s2d1/oracle/rdc_frame.py):
#   RDC_IN=<capture.rdc> RDC_OUT=<dir> [RDC_EIDS=<events>] [RDC_GPU=software] qrenderdoc --python rdc_duster.py
# Writes <dir>/d<eid>.json (the dispatch, its bindings) and d<eid>_<binding>.bin.
import json
import os
import struct

import renderdoc as rd

IN = os.environ['RDC_IN']
OUT = os.environ['RDC_OUT']
MIP = int(os.environ.get('RDC_MIP', '3'))
os.makedirs(OUT, exist_ok=True)
log = open(OUT + '/log.txt', 'w')


def say(*a):
    log.write(' '.join(str(x) for x in a) + '\n')
    log.flush()


def attrs(o, depth=0):
    # A RenderDoc struct as plain values, for the sampler state.
    if depth > 3 or isinstance(o, (int, float, str, bool)) or o is None:
        return o if isinstance(o, (int, float, str, bool)) or o is None else str(o)
    out = {}
    for k in dir(o):
        if k.startswith('_'):
            continue
        try:
            v = getattr(o, k)
        except Exception:
            continue
        if callable(v):
            continue
        out[k] = attrs(v, depth + 1)
    return out or str(o)


def main():
    rd.InitialiseReplay(rd.GlobalEnvironment(), [])
    cap = rd.OpenCaptureFile()
    if cap.OpenFile(IN, '', None) != rd.ResultCode.Succeeded:
        say('open failed')
        return
    opts = rd.ReplayOptions()
    if os.environ.get('RDC_GPU') == 'software':
        opts.forceGPUVendor = rd.GPUVendor.Software
    res, ctl = cap.OpenCapture(opts, None)
    if res != rd.ResultCode.Succeeded:
        say('replay failed', res)
        return
    sf = ctl.GetStructuredFile()
    texs = {t.resourceId: t for t in ctl.GetTextures()}
    bufs = {b.resourceId: b for b in ctl.GetBuffers()}
    found = []
    dumped = set()

    every = []

    def walk(actions, path):
        for a in actions:
            name = a.GetName(sf)
            if a.children:
                walk(a.children, path + [name])
            if a.flags & rd.ActionFlags.Dispatch:
                every.append((a, path))

    walk(ctl.GetRootActions(), [])
    say('all dispatches', len(every))
    # The duster programs are the only compute shaders holding the moment
    # reconstruction's matrix; DXVK keeps DXBC immediates as SPIR-V constants.
    only = {int(x) for x in os.environ.get('RDC_EIDS', '').split(',') if x}
    mark = struct.pack('<f', 0.22277399897575378)
    for a, path in every:
        ctl.SetFrameEvent(a.eventId, False)
        refl = ctl.GetPipelineState().GetShaderReflection(rd.ShaderStage.Compute)
        raw = bytes(refl.rawBytes) if refl else b''
        hit = mark in raw or a.eventId in only
        say('dispatch?', a.eventId, list(a.dispatchDimension), hit, len(raw),
            str(refl.encoding) if refl else '', len(refl.constantBlocks) if refl else 0,
            [r.name for r in refl.readOnlyResources] if refl else [],
            [r.name for r in refl.readWriteResources] if refl else [])
        if hit:
            found.append((a, path))
    say('dispatches', len(found))
    for a, path in found:
        eid = a.eventId
        ctl.SetFrameEvent(eid, True)
        pipe = ctl.GetPipelineState()
        st = rd.ShaderStage.Compute
        rec = {'eid': eid, 'path': path, 'dispatch': list(a.dispatchDimension), 'cbuffers': [],
               'ro': [], 'rw': []}
        refl = pipe.GetShaderReflection(st)
        for i, cb in enumerate(refl.constantBlocks if refl else []):
            try:
                if hasattr(pipe, 'GetConstantBlock'):
                    b = pipe.GetConstantBlock(st, i, 0).descriptor
                else:
                    b = pipe.GetConstantBuffer(st, i, 0)
                rid = b.resourceId if hasattr(b, 'resourceId') else b.resource
                data = bytes(ctl.GetBufferData(rid, b.byteOffset, b.byteSize)) if int(rid) else b''

                fn = 'd%d_cb%d.bin' % (eid, i)
                open(OUT + '/' + fn, 'wb').write(data)
                rec['cbuffers'].append({'name': cb.name, 'bind': cb.fixedBindNumber, 'file': fn,
                                        'size': len(data), 'offset': int(b.byteOffset),
                                        'vars': [v.name for v in cb.variables]})
            except Exception as e:
                rec['cbuffers'].append({'name': cb.name, 'error': repr(e)})
        for kind, getter in (('ro', pipe.GetReadOnlyResources), ('rw', pipe.GetReadWriteResources)):
            try:
                lst = getter(st)
            except Exception as e:
                rec[kind].append({'error': repr(e)})
                continue
            for k, b in enumerate(lst):
                ds = b.resources if hasattr(b, 'resources') else [b.descriptor]
                for d in ds:
                    rid = d.resourceId if hasattr(d, 'resourceId') else d.resource
                    if int(rid) == 0:
                        continue
                    e = {'index': k, 'id': str(int(rid))}
                    if rid in texs:
                        t = texs[rid]
                        e.update({'w': t.width, 'h': t.height, 'layers': t.arraysize,
                                  'mips': t.mips, 'fmt': str(t.format.Name())})
                        # The pass samples one mip (MIP); each texture is
                        # written once, every layer of that mip.
                        m = min(MIP, t.mips - 1)
                        files = ['t%d_m%d_l%d.bin' % (int(rid), m, l) for l in range(t.arraysize)]
                        if int(rid) not in dumped:
                            dumped.add(int(rid))
                            for l, fn in enumerate(files):
                                data = bytes(ctl.GetTextureData(rid, rd.Subresource(m, l, 0)))
                                open(OUT + '/' + fn, 'wb').write(data)
                        e.update({'mip': m, 'files': files})
                    elif rid in bufs:
                        # The view's range only: the exe sub-allocates these
                        # from large shared buffers.
                        off = int(getattr(d, 'byteOffset', 0))
                        size = int(getattr(d, 'byteSize', 0))
                        data = bytes(ctl.GetBufferData(rid, off, size))
                        fn = 'd%d_%s%d.bin' % (eid, kind, k)
                        open(OUT + '/' + fn, 'wb').write(data)
                        e.update({'offset': off, 'size': len(data), 'file': fn,
                                  'format': str(getattr(d, 'format', '')),
                                  'stride': int(getattr(d, 'elementByteSize', 0))})
                    rec[kind].append(e)
        try:
            rec['samplers'] = [attrs(x) for x in pipe.GetSamplers(st)]
        except Exception as e:
            rec['samplers'] = repr(e)
        json.dump(rec, open('%s/d%d.json' % (OUT, eid), 'w'), indent=1)
        say('dispatch', eid, path[-1] if path else '', rec['dispatch'])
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
