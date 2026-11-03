#!/usr/bin/env python3
"""One oracle frame's pass list, from a RenderDoc capture converted to XML.

The capture is DXVK's Vulkan (`renderdoccmd convert -c xml`); DXVK labels each render pass with its
attachments and each draw or dispatch with its shaders' key hashes ([vs.952b2ac] [fs.514d399]).
DXVK's shader dumps (DXVK_SHADER_DUMP_PATH, `<stage>.<hash>.dxbc`) are matched byte for byte to the
pack shaders, and the pack's programs name the effect (and, for material programs, the material CRC
and features) each shader serves. Images print with their format, size and samples.

Usage: frame_graph.py <capture.xml> <dxvk dump dir> <exe_tables.json> <pack.bin> <pack index.json>
       [--json out.json]
"""
import collections
import glob
import hashlib
import json
import os
import re
import sys


def images(x):
    """DXVK's image names ('Image (79)', set with vkSetDebugUtilsObjectNameEXT) -> format and size."""
    info, out = {}, {}
    for m in re.finditer(r'<chunk [^>]*name="vkCreateImage".*?</chunk>', x, re.S):
        t = m.group(0)
        rid = re.findall(r'<ResourceId name="Image"[^>]*>(\d+)<', t)
        fmt = re.search(r'name="format" typename="VkFormat"[^>]*string="VK_FORMAT_([^"]*)"', t)
        w = re.search(r'name="width"[^>]*>(\d+)<', t)
        h = re.search(r'name="height"[^>]*>(\d+)<', t)
        layers = re.search(r'name="arrayLayers"[^>]*>(\d+)<', t)
        s = re.search(r'name="samples"[^>]*>(\d+)<', t)
        if rid:
            info[rid[-1]] = '%s %sx%s%s%s' % (fmt.group(1) if fmt else '?', w.group(1), h.group(1),
                                            'x%s' % layers.group(1) if layers and layers.group(1) != '1' else '',
                                            ' %sx' % s.group(1) if s and s.group(1) != '1' else '')
    for m in re.finditer(r'<chunk [^>]*name="vkSetDebugUtilsObjectNameEXT".*?</chunk>', x, re.S):
        obj = re.search(r'name="Object"[^>]*>(\d+)<', m.group(0))
        name = re.search(r'name="ObjectName"[^>]*>Image \((\d+)\)<', m.group(0))
        if obj and name and obj.group(1) in info:
            out[name.group(1)] = info[obj.group(1)]
    return out


def main():
    xml, dump, tables, pack, index = sys.argv[1:6]
    x = open(xml).read()
    imgs = images(x)
    eff = {e['id']: e['name'] for e in json.load(open(tables))['effects']}
    s = open(pack, 'rb').read()
    d = json.load(open(index))
    by_hash = {}
    for i, sh in enumerate(d['shaders']):
        b = s[sh['offset']:sh['offset'] + sh['size']]
        by_hash[hashlib.sha1(b[b.find(b'DXBC'):]).hexdigest()] = i
    progs = collections.defaultdict(list)
    for j, p in enumerate(d['programs']):
        for ps in p['passes']:
            for k in ps['shaders']:
                if k >= 0:
                    progs[k].append(j)
    dxvk = {}
    for f in glob.glob(dump + '/*.dxbc'):
        stage, key = os.path.basename(f).split('.')[:2]
        dxvk[(stage, key[:7])] = by_hash.get(hashlib.sha1(open(f, 'rb').read()).hexdigest())

    def describe(stage, key):
        i = dxvk.get((stage, key))
        if i is None:
            return '%s.%s ?' % (stage, key)
        ps = [d['programs'][j] for j in progs[i]]
        names = sorted({eff[p['effect']] for p in ps})
        mats = {p['materialCrc'] for p in ps if p['effect'] in (0, 7, 8, 9, 11, 12, 13, 14, 16)}
        label = '/'.join(names[:3]) + ('…' if len(names) > 3 else '')
        if mats and len(mats) <= 2:
            label += ' mat ' + ','.join('%016x' % m for m in mats)
        return '%s#%d %s' % (stage, i, label)

    out = []
    depth = 0
    for m in re.finditer(r'<chunk [^>]*name="(vkCmd(?:Begin|Insert|End)DebugUtilsLabelEXT)".*?</chunk>', x, re.S):
        kind = m.group(1)[5:-14]
        name = re.search(r'name="pLabelName"[^>]*>([^<]*)<', m.group(0))
        name = name.group(1) if name else ''
        if kind == 'EndDebu':
            depth -= 1
            continue
        line = re.sub(r'Image \((\d+)\)', lambda g: 'Image %s [%s]' % (g.group(1), imgs.get(g.group(1), '?')), name)
        shaders = re.findall(r'\[(vs|fs|cs|gs)\.([0-9a-f]{7})\]', name)
        if shaders:
            line = ' + '.join(describe(a, b) for a, b in shaders)
        out.append('  ' * depth + line)
        if kind == 'BeginDebu':
            depth += 1
    print('\n'.join(out))
    if '--json' in sys.argv:
        json.dump(out, open(sys.argv[sys.argv.index('--json') + 1], 'w'), indent=0)


if __name__ == '__main__':
    main()
