# replay_plan.py <st dir> <checksum map> <slice dir> <out dir> [first pass] [last pass]: an S2 frame
# plan (mcsm_look's frame_plan_json.dart, format mcsm.s2frame/1) that replays an oracle capture's
# passes on our engine with the exe's own constant buffers, textures and states, so the GPU side of
# the port's S2 frame can be checked pass by pass apart from the CPU side.
# Inputs: rdc_state.py's dump, mem_checksums.json (tools/mcsm/tool/xlate_one.dart --map), the slice
# (shaders/programs.json, meshes/*.s2vtx, textures/*.bin) and match_meshes.py's meshes.json.
# Writes <out>/plan.json and <out>/blob/<name>; targets not drawn yet start cleared. With SKINNED=1
# the GPU-skinned draws stay in, their skinned streams as named frame buffers (for checks).
import glob
import hashlib
import json
import os
import struct
import sys

st, cmap_path, sl, out = sys.argv[1:5]
first = int(sys.argv[5]) if len(sys.argv) > 5 else 0
SKINNED = os.environ.get('SKINNED') == '1'
gpu_buffers = {}
last = int(sys.argv[6]) if len(sys.argv) > 6 else 10 ** 9
cmap = json.load(open(cmap_path))
programs = json.load(open(sl + '/shaders/programs.json'))
shaders = programs['shaders']
tex = json.load(open(st + '/tex.json'))
meshes = json.load(open(st + '/../meshes.json'))
os.makedirs(out + '/blob', exist_ok=True)


def put(data):
    h = hashlib.sha1(data).hexdigest()
    p = '%s/blob/%s' % (out, h)
    if not os.path.exists(p):
        open(p, 'wb').write(data)
    return h


def blob(h):
    return open('%s/blob/%s.bin' % (st, h), 'rb').read()


def sid(name):
    if not name:
        return None
    h = name.split('.')[-1].split('_')[-1]
    return 'mem_%d' % cmap[h] if h in cmap else None


# Slice textures by the sha1 of their first mip of layer 0, as RenderDoc reads it.
files = {}
for j in glob.glob(sl + '/textures/*.json'):
    side = json.load(open(j))
    b = j[:-5] + '.bin'
    if not side.get('rawFile') or not os.path.exists(b):
        continue
    w, h, f = side['width'], side['height'], side['rawFormat']
    n = {'dxt1': ((w + 3) // 4) * ((h + 3) // 4) * 8, 'dxt5': ((w + 3) // 4) * ((h + 3) // 4) * 16,
         'a8': w * h, 'l8': w * h, 'rg8': w * h * 2, 'argb4': w * h * 2, 'rgba16f': w * h * 8}.get(f, w * h * 4)
    with open(b, 'rb') as fh:
        files[hashlib.sha1(fh.read(n)).hexdigest()] = os.path.basename(j)[:-5]


# Mesh index buffers, to tell default from shadow batches.
def streams(stem):
    b = open('%s/meshes/%s.s2vtx' % (sl, stem), 'rb').read()
    n = struct.unpack_from('<I', b, 8)[0]
    hd = json.loads(b[12:12 + n])
    pay = (12 + n + 15) & ~15
    return [b[pay + ib['offset']: pay + ib['offset'] + 2 * ib['count']] for ib in hd['indexBuffers']]


ibs = {}
records = [json.loads(l) for l in open(st + '/frame.jsonl')]
targets, used = {}, set()


def target(res):
    t = tex[res]
    targets.setdefault('r' + res, {'width': t['w'], 'height': t['h'], 'format': t['fmt'],
                                   'layers': max(t['layers'], t['d']), 'mips': t['mips'], 'samples': t['samples'],
                                   'volume': t['type'] == 'Texture3D'})
    return 'r' + res


written = set()
for r in records:
    for o in r.get('outputs', []):
        written.add(o['res'])
    if 'depthTarget' in r:
        written.add(r['depthTarget']['res'])
    for s in r.get('stages', {}).values():
        for e in s.get('rw', {}).values():
            if not e.get('buffer'):
                written.add(e['res'])

ADDR = {'Wrap': 'wrap', 'ClampEdge': 'clamp', 'ClampBorder': 'border', 'Mirror': 'mirror', 'MirrorOnce': 'mirrorOnce'}
CMP = {'Never': None, 'Less': 'less', 'LessEqual': 'lessEqual', 'Greater': 'greater',
       'GreaterEqual': 'greaterEqual', 'Equal': 'equal', 'NotEqual': 'notEqual', 'AlwaysTrue': 'always'}


def sampler(e):
    mn, mg, mp, kind = e['filter']
    an = e['aniso'] if mn == 'Anisotropic' else 1
    cmp = CMP.get(e['cmp']) if kind == 'Comparison' else None
    return {'min': mn != 'Point', 'mag': mg != 'Point', 'mip': mp != 'Point', 'address': [ADDR[a] for a in e['addr']],
            'anisotropy': int(an), 'compare': cmp, 'lod': e['lod'], 'border': 'transparentBlack'}


warn = []
# The engine's 1×1 default textures (transparent black, opaque white) by the sha1 of their texel.
ONE_TEXEL = {hashlib.sha1(b).hexdigest(): b for b in (bytes(4), bytes([255] * 4), bytes([0, 0, 0, 255]))}


def resources(stage, shader_id):
    info = shaders[shader_id]
    res = {'blocks': {}, 'textures': {}, 'samplers': {}, 'storage': {}}
    for name, e in stage.get('rw', {}).items():
        if e.get('buffer'):
            data = put(blob(e['before']))
            if e['view'] == 'Undefined':
                res['storage']['Raw' + name.upper()] = {'inline': data}
            else:
                res['storage'][name] = {'inline': data, 'format': e['view']}
        else:
            t = target(e['res'])
            targets[t]['storage'] = True
            res['storage'][name] = {'image': t, 'mip': e['mip'], 'layer': e['slice']}
    by_slot = {b['slot']: b['name'] for b in info.get('blocks', [])}
    for name, h in stage['cb'].items():
        slot = int(name[2:])
        if slot in by_slot:
            res['blocks'][by_slot[slot]] = put(blob(h))
    tex_slot = {t['slot']: t for t in info.get('textures', [])}
    for name, e in stage['tex'].items():
        t = tex_slot.get(int(name[1:]))
        if t is None and not e.get('buffer'):
            continue
        if e.get('buffer') and t is not None and 'Buffer' not in t['type']:
            t = None
        if e.get('buffer') and t is None:
            res['storage']['RawT%s' % name[1:]] = {'inline': put(blob(e['data']))}
            continue
        if e.get('buffer'):
            res['textures'][t['name']] = {'buffer': put(blob(e['data'])), 'format': e['view']}
        elif e['res'] in written:
            res['textures'][t['name']] = {'target': target(e['res']), 'mip': e['mips'][0], 'mips': e['mips'][1],
                                          'layer': e['slices'][0], 'layers': e['slices'][1]}
        elif tex.get(e['res'], {}).get('sha1') in files:
            res['textures'][t['name']] = {'file': files[tex[e['res']]['sha1']], 'srgb': e['view'].endswith('SRGB')}
        elif tex.get(e['res'], {}).get('sha1') in ONE_TEXEL:
            res['textures'][t['name']] = {'constant': put(ONE_TEXEL[tex[e['res']]['sha1']]),
                                          'format': 'R8G8B8A8_UNORM', 'type': t['type']}
        elif tex.get(e['res'], {}).get('samples', 1) > 1:
            # A target from an earlier frame (the moment blurs read last frame's shadow map): the
            # same-shaped target of this frame stands in.
            want = {k: tex[e['res']][k] for k in ('w', 'h', 'fmt', 'samples')}
            alt = next(r2 for r2 in sorted(written) if {k: tex[r2][k] for k in want} == want)
            res['textures'][t['name']] = {'target': target(alt), 'mip': 0, 'mips': 1, 'layer': 0, 'layers': 1}
            warn.append('%s %s: earlier-frame target %s stands in by %s' % (shader_id, t['name'], e['res'], alt))
        else:
            warn.append('%s %s: texture %s (%s) unknown' % (shader_id, t['name'], e['res'], tex.get(e['res'])))
    heap = {e['heap']: e for e in stage['smp']}
    for name, h in stage['push'].items():
        if name.startswith('s') and name[1:].isdigit() and h in heap:
            res['samplers'][name[1:]] = sampler(heap[h])
    return res


def viewport(v):
    x, y, w, h, z0, z1 = v
    if h < 0:
        y, h = y + h, -h
    return [x, y, w, h, z0, z1]


BLEND = {'Zero': 'zero', 'One': 'one', 'SrcAlpha': 'srcAlpha', 'InvSrcAlpha': 'invSrcAlpha', 'SrcColor': 'srcColor',
         'InvSrcColor': 'invSrcColor', 'DstColor': 'dstColor', 'InvDstColor': 'invDstColor', 'DstAlpha': 'dstAlpha',
         'InvDstAlpha': 'invDstAlpha', 'FactorColor': 'factorColor', 'SrcAlphaSat': 'srcAlphaSat'}
OP = {'Add': 'add', 'Subtract': 'subtract', 'ReversedSubtract': 'reverseSubtract'}


def state(r):
    ra, d = r['raster'], r['depth']
    return {'cull': {'Back': 'back', 'Front': 'front'}.get(ra['cull'], 'none'),
            # DXVK flips the viewport and with it the winding; D3D's front is clockwise unless flipped.
            'frontCCW': not ra['frontCCW'], 'depthTest': d['test'], 'depthWrite': d['write'],
            'depthFunc': CMP.get(d['func']) or 'always',
            'depthBias': [ra['depthBias'][1], ra['depthBias'][3], ra['depthBias'][2]] if ra['depthBias'][0] else [0, 0, 0],
            'topology': 'triangleStrip' if r['topology'] == 'TriangleStrip' else 'triangleList',
            # The front face's stencil test (rdc_state: function, pass operation, reference, compare and
            # write masks); the capture keeps no fail operations, which the port takes as keep.
            **({'stencil': {'func': CMP.get(d['front'][0]) or 'never', 'pass': d['front'][1].lower(),
                            'read': d['front'][3], 'write': d['front'][4]}} if d['stencil'] else {}),
            'blends': [{'on': b['on'], 'color': [BLEND.get(x, x) for x in b['c'][:2]] + [OP.get(b['c'][2], 'add')],
                        'alpha': [BLEND.get(x, x) for x in b['a'][:2]] + [OP.get(b['a'][2], 'add')],
                        'mask': b['mask']} for b in r['blends']]}


def inline_fits(r, d):
    if any(a['binding'] != 0 for a in r.get('attributes', [])):
        return False
    vb = r['vbs'][0]
    have = len(blob(vb['head'])) // max(vb['stride'], 1)
    if not d['indexed']:
        return d['numIndices'] <= have
    idx = blob(r['ib']['range'])[:2 * d['numIndices']]
    if len(idx) < 2 * d['numIndices']:
        return False
    return max(struct.unpack('<%dH' % d['numIndices'], idx)) + d['baseVertex'] < have


passes, cur = [], None
for r in records:
    if not (first <= r['pass'] <= last):
        continue
    if 'dispatch' in r:
        cs = sid(r['stages']['Compute']['shader'])
        if cs is None:
            warn.append('%d: compute shader not in _mem' % r['eid'])
            continue
        passes.append({'dispatch': 'e%d' % r['eid'], 'shader': cs, 'groups': r['dispatch'],
                       'cs': resources(r['stages']['Compute'], cs)})
        cur = None
        continue
    if 'draw' not in r:
        continue
    vs = sid(r['stages'].get('Vertex', {}).get('shader'))
    ps = sid(r['stages'].get('Pixel', {}).get('shader'))
    if vs is None:
        warn.append('%d: vertex shader not in _mem' % r['eid'])
        continue
    if vs not in shaders or (ps and ps not in shaders):
        warn.append('%d: %s/%s not in the slice' % (r['eid'], vs, ps))
        continue
    if cur is None or cur['pass'] != r['pass']:
        def att(o, depth=False):
            name = target(o['res'])
            a = {'target': name, 'mip': o['mip'], 'layer': o['slice']}
            if name not in used:
                used.add(name)
                if depth:
                    # Reversed depth (Greater tests) clears to 0, the shadow maps' standard depth to 1.
                    a['clearDepth'] = 0.0 if 'Greater' in r['depth']['func'] else 1.0
                    a['clearStencil'] = 0
                else:
                    a['clear'] = [0, 0, 0, 0]
            return a
        cur = {'pass': r['pass'], 'render': 'p%d' % r['pass'], 'colors': [att(o) for o in r['outputs']],
               'depth': att(r['depthTarget'], True) if 'depthTarget' in r else None, 'draws': []}
        passes.append(cur)
    d = r['draw']
    mnames = meshes.get(str(r['eid'])) or [None]
    m = mnames[0]
    used_bindings = {a['binding'] for a in r.get('attributes', [])}
    gpu = {b for b in used_bindings if b < len(mnames) and mnames[b] == '?'}
    if gpu and m and m != '?' and not SKINNED:
        # A vertex stream written on the GPU (compute skinning): not replayed yet.
        warn.append('%d: reads a GPU-written vertex stream' % r['eid'])
        continue
    if r.get('vbs') and m and m != '?':
        stem = m.split('#')[0]
        if stem not in ibs:
            ibs[stem] = streams(stem)
        rng = blob(r['ib']['range'])
        k = next((k for k, ib in enumerate(ibs[stem]) if ib[d['indexOffset'] * 2: d['indexOffset'] * 2 + len(rng)] == rng), 0)
        geo = {'mesh': stem, 'ibuffer': k, 'first': d['indexOffset'], 'count': d['numIndices'],
               'instances': d['numInstances']}
        if gpu:
            # SKINNED=1 (checks only): the skinned stream as a frame buffer named by the GPU
            # buffer and offset it sits at, its inputs by location.
            geo['streams'] = {}
            for a in r['attributes']:
                if a['binding'] not in gpu:
                    continue
                vb = r['vbs'][a['binding']]
                name = 'gpu%s@%d' % (vb['res'], vb['offset'])
                gpu_buffers[name] = {'size': vb['size']}
                geo['streams'][str(a['location'])] = [{'buffer': name, 'offset': a['offset']}, vb['stride'],
                                                      a['format']]
    elif not r.get('vbs'):
        geo = {'vertices': d['numIndices'], 'instances': d['numInstances']}
    elif r['vbs'][0] is not None and inline_fits(r, d):
        # An engine vertex buffer (a screen quad, a text's glyphs, the cursor): its vertices (and
        # indices) inline, when every vertex read is in the dump's head of the buffer.
        vb = r['vbs'][0]
        regs = {str(a['location']): [a['format'], a['offset']] for a in r['attributes'] if a['binding'] == 0}
        geo = {'stride': vb['stride'], 'registers': regs, 'vertices': d['numIndices'],
               'instances': d['numInstances']}
        if d['indexed']:
            idx = blob(r['ib']['range'])[:2 * d['numIndices']]
            n = max(struct.unpack('<%dH' % d['numIndices'], idx)) + 1
            geo['indices'] = put(idx)
        else:
            n = d['numIndices']
        geo['inline'] = put(blob(vb['head'])[:vb['stride'] * n])
    else:
        warn.append('%d: mesh unknown' % r['eid'])
        continue
    cur['draws'].append({'label': 'e%d' % r['eid'], 'vertex': vs, 'pixel': ps, 'geometry': geo, 'state': state(r),
                         'stencilRef': r['depth']['front'][2], 'viewport': viewport(r['viewport']),
                         'vs': resources(r['stages']['Vertex'], vs),
                         'ps': resources(r['stages']['Pixel'], ps) if ps else {}})
for p in passes:
    p.pop('pass', None)
json.dump({'format': 'mcsm.s2frame/1', 'targets': targets, 'passes': passes, 'buffers': gpu_buffers},
          open(out + '/plan.json', 'w'))
print('%d passes, %d draws, %d targets' % (len(passes), sum(len(p.get('draws', [])) for p in passes), len(targets)))
for w in sorted(set(warn))[:40]:
    print('warn', w)
