# rdc_frame.py: lists one RenderDoc capture of the S2 oracle (DXVK's Vulkan) pass by pass and saves
# each render pass's colour targets. Runs inside RenderDoc 1.46's qrenderdoc on the workstation:
#   HOME=<dir with .local/share/qrenderdoc/UI.config opting out of analytics> DISPLAY=<Xvfb>
#   RDC_IN=<capture.rdc> RDC_OUT=<dir> [RDC_GPU=software] qrenderdoc --python <abs path>/rdc_frame.py
# Writes <dir>/actions.jsonl (every draw, dispatch, clear and copy with its marker path, targets,
# viewport, shader module hashes and bound images), <dir>/spv/<sha1>.spv (each shader module's
# SPIR-V, to match against DXVK's shader dumps) and <dir>/pass<eid>_<k>.png (the colour targets
# at the end of each render pass).
import hashlib
import json
import os
import sys

import renderdoc as rd

IN = os.environ['RDC_IN']
OUT = os.environ['RDC_OUT']
os.makedirs(OUT + '/spv', exist_ok=True)
log = open(OUT + '/log.txt', 'w')


def say(*a):
    log.write(' '.join(str(x) for x in a) + '\n')
    log.flush()


def main():
    rd.InitialiseReplay(rd.GlobalEnvironment(), [])
    cap = rd.OpenCaptureFile()
    if cap.OpenFile(IN, '', None) != rd.ResultCode.Succeeded:
        say('open failed')
        return
    opts = rd.ReplayOptions()
    # The RTX loses the device replaying DXVK 3.1.1's captures; RDC_GPU=software replays on llvmpipe.
    if os.environ.get('RDC_GPU') == 'software':
        opts.forceGPUVendor = rd.GPUVendor.Software
    res, ctl = cap.OpenCapture(opts, None)
    if res != rd.ResultCode.Succeeded:
        say('replay failed', res)
        return
    sf = ctl.GetStructuredFile()
    names = {r.resourceId: r.name for r in ctl.GetResources()}
    texs = {t.resourceId: t for t in ctl.GetTextures()}
    spv_seen = {}
    out = open(OUT + '/actions.jsonl', 'w')

    def tex_desc(rid):
        t = texs.get(rid)
        if t is None:
            return {'id': str(int(rid)), 'name': names.get(rid, '')}
        return {'id': str(int(rid)), 'name': names.get(rid, ''), 'w': t.width, 'h': t.height,
                'd': t.depth, 'layers': t.arraysize, 'mips': t.mips, 'fmt': str(t.format.Name())}

    def shader_hash(pipe, stage):
        refl = pipe.GetShaderReflection(stage)
        if refl is None:
            return None
        raw = bytes(refl.rawBytes)
        h = hashlib.sha1(raw).hexdigest()
        if h not in spv_seen:
            spv_seen[h] = 1
            open('%s/spv/%s.spv' % (OUT, h), 'wb').write(raw)
        return h

    def walk(actions, path):
        for a in actions:
            name = a.GetName(sf)
            if a.children:
                walk(a.children, path + [name])
            f = a.flags
            if not (f & (rd.ActionFlags.Drawcall | rd.ActionFlags.Dispatch | rd.ActionFlags.Clear |
                         rd.ActionFlags.Copy | rd.ActionFlags.Resolve | rd.ActionFlags.EndPass)):
                continue
            ctl.SetFrameEvent(a.eventId, True)
            pipe = ctl.GetPipelineState()
            rec = {'eid': a.eventId, 'name': name, 'path': path, 'flags': int(f),
                   'outputs': [tex_desc(o) for o in a.outputs if int(o) != 0],
                   'depth': tex_desc(a.depthOut) if int(a.depthOut) != 0 else None,
                   'numIndices': a.numIndices, 'numInstances': a.numInstances,
                   'dispatch': list(a.dispatchDimension)}
            if f & (rd.ActionFlags.Drawcall | rd.ActionFlags.Dispatch):
                stages = [rd.ShaderStage.Compute] if f & rd.ActionFlags.Dispatch else \
                    [rd.ShaderStage.Vertex, rd.ShaderStage.Geometry, rd.ShaderStage.Pixel]
                rec['shaders'] = {str(s): shader_hash(pipe, s) for s in stages}
                rec['shaders'] = {k: v for k, v in rec['shaders'].items() if v}
                ro = []
                for s in stages:
                    try:
                        for b in pipe.GetReadOnlyResources(s):
                            for d in b.resources if hasattr(b, 'resources') else [b.descriptor]:
                                rid = d.resourceId if hasattr(d, 'resourceId') else d.resource
                                if int(rid) != 0:
                                    ro.append(tex_desc(rid))
                    except Exception as e:  # API shape differs between versions
                        rec.setdefault('errors', []).append(repr(e))
                rec['images'] = ro
                try:
                    vp = pipe.GetViewport(0)
                    rec['viewport'] = [vp.x, vp.y, vp.width, vp.height]
                except Exception:
                    pass
            out.write(json.dumps(rec) + '\n')
            if f & rd.ActionFlags.EndPass or (f & rd.ActionFlags.Dispatch):
                for k, o in enumerate(a.outputs):
                    if int(o) == 0:
                        continue
                    ts = rd.TextureSave()
                    ts.resourceId = o
                    ts.destType = rd.FileType.PNG
                    ts.alpha = rd.AlphaMapping.Discard
                    ctl.SaveTexture(ts, '%s/pass%05d_%d.png' % (OUT, a.eventId, k))

    walk(ctl.GetRootActions(), [])
    out.close()
    say('done', len(spv_seen), 'shader modules')
    ctl.Shutdown()
    cap.Shutdown()
    rd.ShutdownReplay()


try:
    main()
except Exception as e:
    import traceback
    say('error', traceback.format_exc())
log.close()
os._exit(0)
