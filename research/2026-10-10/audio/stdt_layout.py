"""Deterministic parser for the STDT chunk of an FMOD Studio 1.x *.strings.bank (research).

No scanning or heuristics: every region is located from counts stored in the chunk, and the
parse must consume the chunk exactly. Layout (derived 2026-10-10 on S1 = API 1.06.02 / bank
FileVersion 0x3F and S2 = 1.09.04 / 0x58; matches FModBankParser @b7cfcfc, see the research note):

  u32   type                      1 = radix tree, 24-bit indices ("StringTable_RadixTree_24Bit")
  X16   (nodeCount << 1) | 1      element list header ...
  u16   nodeSize = 8              ... followed by one element size for the whole list
  node[nodeCount]                 { u32 key, u32 child }
          key   = (lower(firstLabelByte) << 24) | labelOffset      (labelOffset 0xFFFFFF = no label)
          child = (childCount << 24) | firstChild                   (childCount > 0: children are
                  nodes firstChild .. firstChild+childCount-1; childCount == 0: leaf, low 24 bits
                  are the string index)
  X16   (stringCount << 1) | 1
  u16   guidSize = 16
  guid[stringCount]               16-byte GUIDs, string index order (Windows GUID byte layout)
  X16   labelPoolSize
  u8    labelPool[labelPoolSize]  NUL-terminated path fragments
  X16   leafCount (== stringCount)
  u24   leafNode[stringCount]     string index -> leaf node
  X16   parentCount (== nodeCount)
  u24   parentNode[nodeCount]     node -> parent node (0xFFFFFF for the root)

X16 = variable-length count: u16 v; if v & 0x8000 then a second u16 h follows and the value is
(v & 0x7FFF) | (h << 15).

Tree shape (all asserted below): node 0 is the unlabelled root. Child blocks are laid out in
depth-first pre-order; siblings are sorted by raw label bytes and their key bytes are unique. A
path that is also a prefix of other paths ends in an unlabelled leaf (key 0x00FFFFFF), which
sorts first among its siblings. Label offsets are not shared. GUIDs are sorted ascending (by
Data1 at least; no Data1 ties occur, so the tie-break is unobserved).

Usage: python3 -I stdt_layout.py <strings.bank> [<strings.bank> ...] [--show N] [--tsv OUT]
  --show N   print the first N (index, GUID, path) rows of each bank
  --tsv OUT  write all rows to OUT (one file per bank: OUT.<n>.tsv); keep OUT outside the repo
"""
import struct
import sys
from collections import Counter

NONE24 = 0xFFFFFF
PREFIXES = ('event:/', 'bus:/', 'snapshot:/', 'vca:/', 'bank:/')


class Reader:
    def __init__(self, buf):
        self.b, self.o, self.regions = buf, 0, []

    def take(self, n, what):
        if self.o + n > len(self.b):
            raise ValueError('%s: need %d bytes at %d, chunk is %d' % (what, n, self.o, len(self.b)))
        start = self.o
        self.o += n
        self.regions.append((start, n, what))
        return self.b[start:self.o]

    def u16(self, what):
        return struct.unpack('<H', self.take(2, what))[0]

    def u32(self, what):
        return struct.unpack('<I', self.take(4, what))[0]

    def x16(self, what):
        start = self.o
        v = struct.unpack_from('<H', self.b, self.o)[0]
        self.o += 2
        if v & 0x8000:
            h = struct.unpack_from('<H', self.b, self.o)[0]
            self.o += 2
            v = (v & 0x7FFF) | (h << 15)
        self.regions.append((start, self.o - start, '%s (X16 = %d)' % (what, v)))
        return v

    def elem_list(self, what, size):
        raw = self.x16(what + ' header: count<<1|flag')
        assert raw & 1 == 1, '%s: list flag bit is 0 (per-element sizes?) - unsupported' % what
        count = raw >> 1
        es = self.u16(what + ' element size')
        assert es == size, '%s: element size %d != %d' % (what, es, size)
        data = self.take(count * es, '%s[%d] x %d B' % (what, count, es))
        return [data[i * es:(i + 1) * es] for i in range(count)]

    def array24(self, what):
        n = self.x16(what + ' count')
        data = self.take(3 * n, '%s[%d] x u24' % (what, n))
        return [data[3 * i] | data[3 * i + 1] << 8 | data[3 * i + 2] << 16 for i in range(n)]


def riff_chunks(data):
    """Yield (path, offset, size) for every chunk in RIFF('FEV '), descending into LISTs."""
    assert data[:4] == b'RIFF' and data[8:12] == b'FEV ', 'not an FMOD Studio bank'
    end = 8 + struct.unpack_from('<I', data, 4)[0]
    assert end == len(data), 'RIFF size %d != file size %d' % (end, len(data))

    def walk(off, end, path):
        while off < end:
            cid = data[off:off + 4].decode('latin1')
            size = struct.unpack_from('<I', data, off + 4)[0]
            if cid == 'LIST':
                p = path + ['LIST(%s)' % data[off + 8:off + 12].decode('latin1')]
                yield '/'.join(p), off, size
                yield from walk(off + 12, off + 8 + size, p)
            else:
                yield '/'.join(path + [cid]), off, size
            off += 8 + size + (size & 1)  # RIFF word alignment
        assert off == end, 'chunk overrun in %s' % '/'.join(path)

    yield from walk(12, end, [])


def guid_str(g):
    d1, d2, d3 = struct.unpack('<IHH', g[:8])
    return '{%08x-%04x-%04x-%s-%s}' % (d1, d2, d3, g[8:10].hex(), g[10:16].hex())


def parse_stdt(body):
    r = Reader(body)
    typ = r.u32('type')
    assert typ == 1, 'string table type %d: only 1 (radix tree, 24-bit) is known' % typ
    nodes = [struct.unpack('<II', e) for e in r.elem_list('nodes', 8)]
    guids = r.elem_list('guids', 16)
    pool = r.take(r.x16('label pool size'), 'label pool')
    leaf = r.array24('leafNode')
    parent = r.array24('parentNode')
    assert r.o == len(body), 'unconsumed bytes: %d of %d' % (len(body) - r.o, len(body))
    return dict(type=typ, nodes=nodes, guids=guids, pool=pool, leaf=leaf, parent=parent,
                regions=r.regions)


def label(pool, key):
    off = key & 0xFFFFFF
    if off == NONE24:
        return b''
    end = pool.index(b'\0', off)
    return pool[off:end]


def verify(t):
    """Rebuild every path top-down and bottom-up and check all structural invariants."""
    nodes, guids, pool, leaf, parent = t['nodes'], t['guids'], t['pool'], t['leaf'], t['parent']
    n_nodes, n_str = len(nodes), len(guids)
    assert len(leaf) == n_str, 'leafNode count %d != GUID count %d' % (len(leaf), n_str)
    assert len(parent) == n_nodes, 'parentNode count %d != node count %d' % (len(parent), n_nodes)
    assert nodes[0][0] == NONE24 and parent[0] == NONE24, 'root must be unlabelled and parentless'

    # 1. top-down: child ranges, parent links, first-char key byte, sibling order, leaves
    paths = [None] * n_str
    seen = [False] * n_nodes
    seen[0] = True
    # Child blocks are allocated in depth-first pre-order: when a node is visited its whole
    # child block is allocated next, then each child (first to last) is visited in turn.
    next_child = 1
    stack = [(0, b'')]
    while stack:
        u, s = stack.pop()
        child = nodes[u][1]
        cnt, x = child >> 24, child & 0xFFFFFF
        if cnt == 0:
            assert 0 <= x < n_str and paths[x] is None, 'leaf %d: bad/duplicate string index %d' % (u, x)
            assert leaf[x] == u, 'leafNode[%d] = %d, expected %d' % (x, leaf[x], u)
            paths[x] = s
            continue
        assert x == next_child, 'node %d: children start at %d, DFS pre-order expects %d' % (u, x, next_child)
        next_child += cnt
        prev, tops, kids = None, set(), []
        for c in range(x, x + cnt):
            assert not seen[c], 'node %d reached twice' % c
            seen[c] = True
            assert parent[c] == u, 'parentNode[%d] = %d, expected %d' % (c, parent[c], u)
            ckey = nodes[c][0]
            lab = label(pool, ckey)
            top = ckey >> 24
            want = lab[:1].lower()[0] if lab else 0
            assert top == want, 'node %d: key byte %#x != lower(first label byte) %#x' % (c, top, want)
            assert top not in tops, 'node %d: key byte repeated among siblings' % c
            tops.add(top)
            assert prev is None or lab > prev, 'node %d: siblings not ascending by label bytes' % c
            prev = lab
            if not lab:
                assert nodes[c][1] >> 24 == 0, 'unlabelled node %d is not a leaf' % c
            kids.append((c, s + lab))
        stack.extend(reversed(kids))
    assert next_child == n_nodes and all(seen), 'child ranges do not cover nodes 1..%d' % (n_nodes - 1)
    assert all(p is not None for p in paths), 'some string index has no leaf'

    # 2. bottom-up (leafNode + parentNode, as a GUID -> path lookup would do) must agree
    for i in range(n_str):
        segs, u, guard = [], leaf[i], 0
        while u != NONE24:
            segs.append(label(pool, nodes[u][0]))
            u = parent[u]
            guard += 1
            assert guard <= n_nodes, 'parent cycle'
        assert b''.join(reversed(segs)) == paths[i], 'bottom-up path mismatch at %d' % i

    # 3. content checks
    strs = [p.decode('utf-8') for p in paths]
    for i, s in enumerate(strs):
        assert s.startswith(PREFIXES), 'string %d has unknown prefix: %r' % (i, s)
    assert len(set(strs)) == n_str, 'duplicate paths'
    assert len(set(x.lower() for x in strs)) == n_str, 'paths collide case-insensitively'
    assert len(set(guids)) == n_str, 'duplicate GUIDs'

    # 4. label pool accounting: every byte belongs to some referenced NUL-terminated label
    offs = {k & 0xFFFFFF for k, _ in nodes if k & 0xFFFFFF != NONE24}
    cover = bytearray(len(pool))
    for o in offs:
        e = pool.index(b'\0', o)
        for j in range(o, e + 1):
            cover[j] = 1
    stats = dict(
        label_offsets=len(offs),
        labelled_nodes=sum(1 for k, _ in nodes if k & 0xFFFFFF != NONE24),
        unlabelled_leaves=sum(1 for k, _ in nodes[1:] if k & 0xFFFFFF == NONE24),
        pool_uncovered=len(pool) - sum(cover),
        pool_ends_nul=pool[-1:] == b'\0',
        mid_label_refs=sum(1 for o in offs if o > 0 and pool[o - 1] != 0),
        max_children=max(c >> 24 for _, c in nodes),
        ascii=all(p.isascii() for p in strs),
        pool_in_node_order=[k & 0xFFFFFF for k, _ in nodes if k & 0xFFFFFF != NONE24] == sorted(offs),
        empty_leaf_only_child=sum(1 for i, (k, _) in enumerate(nodes)
                                  if i and k & 0xFFFFFF == NONE24 and nodes[parent[i]][1] >> 24 < 2),
        single_child_inner=sum(1 for i, (_, c) in enumerate(nodes) if c >> 24 == 1),
        guids_sorted_raw_bytes=guids == sorted(guids),
        guids_sorted_text=[guid_str(g) for g in guids] == sorted(guid_str(g) for g in guids),
        guid_data1_ties=n_str - len({g[:4] for g in guids}),
        paths_sorted=strs == sorted(strs),
        paths_sorted_ci=[s.lower() for s in strs] == sorted(s.lower() for s in strs),
        kinds=Counter(s.split(':/', 1)[0] + ':/' for s in strs),
    )
    return strs, stats


def main():
    args = sys.argv[1:]
    show = int(args[args.index('--show') + 1]) if '--show' in args else 0
    tsv = args[args.index('--tsv') + 1] if '--tsv' in args else None
    banks = [a for i, a in enumerate(args) if not a.startswith('--') and (i == 0 or args[i - 1] not in ('--show', '--tsv'))]
    for bi, fn in enumerate(banks):
        data = open(fn, 'rb').read()
        chunks = list(riff_chunks(data))
        fmt = [c for c in chunks if c[0] == 'FMT ']
        ver = struct.unpack_from('<II', data, fmt[0][1] + 8) if fmt else None
        stdt = [c for c in chunks if c[0].endswith('/STDT')]
        assert len(stdt) == 1, 'expected one STDT chunk'
        _, off, size = stdt[0]
        body = data[off + 8:off + 8 + size]
        t = parse_stdt(body)
        strs, st = verify(t)
        print('== %s  FMT %s  STDT @%#x size %d' % (fn, ver, off, size))
        print('   %-9s %-8s  %s' % ('offset', 'bytes', 'region'))
        for o, n, what in t['regions']:
            print('   %-9d %-8d  %s' % (o, n, what))
        print('   consumed %d / %d bytes exactly' % (t['regions'][-1][0] + t['regions'][-1][1], size))
        print('   nodes %d, strings %d, label pool %d B, kinds %s' % (
            len(t['nodes']), len(strs), len(t['pool']), dict(sorted(st['kinds'].items()))))
        print('   checks OK: DFS pre-order child blocks cover all nodes; parent/leaf links; key byte = '
              'lower(first label byte), unique per sibling set; siblings ascending by label bytes; '
              'top-down == bottom-up; prefixes; paths unique (also case-insensitively); GUIDs unique')
        print('   stats: %s' % {k: v for k, v in st.items() if k != 'kinds'})
        for i in range(min(show, len(strs))):
            print('   %5d %s %s' % (i, guid_str(t['guids'][i]), strs[i]))
        if tsv:
            with open('%s.%d.tsv' % (tsv, bi), 'w') as f:
                for i, s in enumerate(strs):
                    f.write('%d\t%s\t%s\n' % (i, guid_str(t['guids'][i]), s))


if __name__ == '__main__':
    main()
