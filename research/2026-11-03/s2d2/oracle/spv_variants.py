#!/usr/bin/env python3
"""Builds impellerc's Vulkan SPIR-V of our translations, rebound to a capture's DXVK descriptors.

For the backend check: rdc_cmp.py (RDC_SPV=<variant>) replays the capture with this SPIR-V, the bytes
impellerc ships, in place of the exe's. Each variant sets impellerc's `spirv_optimize` and the GLSL's
Vulkan float controls (SignedZeroInfNanPreserve). The GLSL is rebound with rdc_cmp.rebind (for
impellerc), compiled in one bundle per variant, and the SPIR-V's DescriptorSet, Binding and attribute
Location decorations are set to DXVK's afterwards (impellerc numbers bindings itself; an optimized
module has lost its names, so its bindings are mapped through the unoptimized one's).

Usage: spv_variants.py <impellerc> <glsl dir with float controls> <glsl dir without> <binds.json>
       <out dir>
Writes <out>/<id>.<variant>.<stage>.spv and copies the GLSL dir's .json and map.json files there.
"""
import json
import os
import re
import shutil
import struct
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
_src = open(os.path.join(HERE, 'rdc_cmp.py')).read()
_g = {'re': re}
exec(_src[_src.index('GLSL_FORMATS'):_src.index('def r11g11b10')], _g)
rebind = _g['rebind']

VARIANTS = {  # name: (spirv_optimize, float controls)
    'safe': (False, True), 'fast': (True, False), 'opt_fc': (True, True), 'noopt_nofc': (False, False)}
STAGE_TYPE = {'frag': 'fragment', 'vert': 'vertex', 'comp': 'compute'}
DECL = re.compile(r'layout\(([^)]*)\)\s*(?:readonly\s+)?(?:uniform|buffer)\s+\w+\s+(?:\{[^}]*\}\s*)?(\w+)(\[\])?;')


def decl_bindings(glsl):
    """Variable name -> (set, binding) from the rebound GLSL's layouts."""
    out = {}
    for m in DECL.finditer(glsl):
        q = dict(kv.split('=') for kv in m.group(1).replace(' ', '').split(',') if '=' in kv)
        if 'set' in q and 'binding' in q:
            out[m.group(2)] = (int(q['set']), int(q['binding']))
    return out


def decorations(spv):
    """Per variable id: its name (if kept) and {decoration: value} for Location, Binding, Set."""
    w = struct.unpack('<%dI' % (len(spv) // 4), spv)
    names, dec, i = {}, {}, 5
    while i < len(w):
        op, n = w[i] & 0xffff, w[i] >> 16
        if op == 5:
            names[w[i + 1]] = struct.pack('<%dI' % (n - 2), *w[i + 2:i + n]).split(b'\0')[0].decode()
        elif op == 71 and n >= 4 and w[i + 2] in (30, 33, 34):
            dec.setdefault(w[i + 1], {})[w[i + 2]] = w[i + 3]
        i += n
    return names, dec


def binding_map(spv, names):
    """impellerc's (set, binding) -> DXVK's, and its attribute locations -> the D3D registers, read
    from a module that keeps its names (spirv-opt strips them; its bindings are the same)."""
    ids, dec = decorations(spv)
    sets, locs = {}, {}
    for v, d in dec.items():
        nm = ids.get(v)
        if nm in names and 33 in d:
            sets[(d.get(34, 0), d[33])] = names[nm]
        m = re.match(r'vsi(\d+)$', nm or '')
        if m and 30 in d:
            locs[d[30]] = int(m.group(1))
    return sets, locs


def patch(spv, maps):
    """Sets DescriptorSet/Binding and attribute Locations to DXVK's, by impellerc's own values."""
    sets, locs = maps
    w = list(struct.unpack('<%dI' % (len(spv) // 4), spv))
    _, dec = decorations(spv)
    i = 5
    while i < len(w):
        op, n = w[i] & 0xffff, w[i] >> 16
        if op == 71 and n >= 4 and w[i + 2] in (30, 33, 34):
            d = dec[w[i + 1]]
            if w[i + 2] == 30:
                # Only vertex inputs: outputs have no binding and keep impellerc's locations.
                if d.get(30) in locs and is_input(spv, w[i + 1]):
                    w[i + 3] = locs[d[30]]
            elif 33 in d:
                key = (d.get(34, 0), d[33])
                if key not in sets:
                    raise KeyError('no DXVK binding for %s' % (key,))
                w[i + 3] = sets[key][1] if w[i + 2] == 33 else sets[key][0]
        i += n
    return struct.pack('<%dI' % len(w), *w)


def is_input(spv, var):
    """Whether the variable is declared in the Input storage class."""
    w = struct.unpack('<%dI' % (len(spv) // 4), spv)
    i = 5
    while i < len(w):
        op, n = w[i] & 0xffff, w[i] >> 16
        if op == 59 and w[i + 2] == var:
            return w[i + 3] == 1
        i += n
    return False


def spirv_of(bundle):
    """Entry name -> its vulkan backend's shader bytes (flatbuffer, as shader_bundle_split.dart reads)."""
    b = open(bundle, 'rb').read()
    u32 = lambda o: struct.unpack_from('<I', b, o)[0]

    def field(t, f):
        vt = t - struct.unpack_from('<i', b, t)[0]
        if 4 + 2 * f >= struct.unpack_from('<H', b, vt)[0]:
            return None
        off = struct.unpack_from('<H', b, vt + 4 + 2 * f)[0]
        return t + off if off else None

    def deref(o):
        return o + u32(o)

    out = {}
    root = u32(0)
    vec = deref(field(root, 0))
    for k in range(u32(vec)):
        sh = deref(vec + 4 + 4 * k)
        nm = deref(field(sh, 0))
        name = b[nm + 4:nm + 4 + u32(nm)].decode()
        vk = field(sh, 5)
        if vk is None:
            continue
        vk = deref(vk)
        code = deref(field(vk, 5))
        out[name] = b[code + 4:code + 4 + u32(code)]
    return out


def main():
    imp, g_fc, g_nofc, binds_path, outdir = sys.argv[1:6]
    os.makedirs(outdir, exist_ok=True)
    binds = json.load(open(binds_path))
    id_of = json.load(open(os.path.join(g_fc, 'map.json')))
    shutil.copy(os.path.join(g_fc, 'map.json'), outdir)
    jobs = []
    for dxvk, b in binds.items():
        stage = {'fs': 'frag', 'vs': 'vert', 'cs': 'comp'}.get(dxvk.split('.')[0])
        sid = id_of.get(dxvk.split('.')[-1])
        if not stage or not sid or not os.path.exists('%s/%s.%s' % (g_fc, sid, stage)):
            continue
        shutil.copy('%s/%s.json' % (g_fc, sid), outdir)
        shutil.copy('%s/%s.%s' % (g_fc, sid, stage), outdir)
        jobs.append((sid, stage, b))
    raw = {}  # (float controls, entry) -> SPIR-V without spirv-opt, which keeps its names
    for var, (opt, fc) in sorted(VARIANTS.items(), key=lambda kv: kv[1][0]):
        tmp = tempfile.mkdtemp()
        spec, rebound = {}, {}
        for sid, stage, b in jobs:
            src = open('%s/%s.%s' % (g_fc if fc else g_nofc, sid, stage)).read()
            samplers = {s['name']: s for s in json.load(open('%s/%s.json' % (g_fc, sid)))['samplers']}
            push = [tuple(p) for p in b['push']]
            gl = rebind(src, samplers, {k: tuple(v) for k, v in b['binds'].items()}, push, b.get('uavFormats'),
                        for_impellerc=True)
            f = '%s/%s_%s.%s' % (tmp, sid, stage, stage)
            open(f, 'w').write(gl)
            key = 'e_%s_%s' % (sid, stage)
            spec[key] = {'type': STAGE_TYPE[stage], 'file': f, 'targets': ['vulkan'], 'spirv_optimize': opt}
            rebound[key] = (sid, stage, gl)
        sb = '%s/%s.shaderbundle' % (tmp, var)
        r = subprocess.run([imp, '--sl=' + sb, '--metal-version=2.3', '--shader-bundle=' + json.dumps(spec)],
                           capture_output=True, text=True)
        if r.returncode:
            # One bad entry fails the bundle: build them one by one.
            spvs = {}
            for key, e in spec.items():
                one = '%s/%s.shaderbundle' % (tmp, key)
                rr = subprocess.run([imp, '--sl=' + one, '--metal-version=2.3',
                                     '--shader-bundle=' + json.dumps({key: e})], capture_output=True, text=True)
                if rr.returncode:
                    print(var, key, 'failed:', [l for l in (rr.stdout + rr.stderr).split('\n') if 'rror' in l][:2])
                else:
                    spvs.update(spirv_of(one))
        else:
            spvs = spirv_of(sb)
        for key, code in spvs.items():
            sid, stage, gl = rebound[key]
            if not opt:
                raw[(fc, key)] = code
            if (fc, key) not in raw:
                print(var, key, 'no unoptimized module to map its bindings from')
                continue
            maps = binding_map(raw[(fc, key)], decl_bindings(gl))
            open('%s/%s.%s.%s.spv' % (outdir, sid, var, stage), 'wb').write(patch(code, maps))
        print(var, len(spvs), 'of', len(spec))
        shutil.rmtree(tmp)


if __name__ == '__main__':
    main()
