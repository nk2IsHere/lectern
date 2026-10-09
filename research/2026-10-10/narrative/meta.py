# Throwaway MSV5/MSV6 reader driven by TTK global.vdb member lists (reference data only).
# Every blocked member is length-checked, so a successful parse is self-validating.
import struct, sys, re
sys.path.insert(0, '/private/tmp/claude-502/-Users-nk2-Desktop-mcsm/bc65cfaa-bea6-4d67-8469-aa97361ba80c/scratchpad/research-narrative/scripts')
from names import crc64, name as tname, VDB, NAMES

INTR = {'int8':'b','uint8':'B','char':'b','int16':'h','uint16':'H','unsignedshort':'H','unsignedchar':'B','short':'h','ushort':'H',
        'int':'i','int32':'i','long':'i','uint32':'I','unsignedint':'I','unsignedlong':'I',
        'int64':'q','__int64':'q','uint64':'Q','unsigned__int64':'Q','float':'f','double':'d'}
# types whose own serialization is not wrapped in a block when they are a member
NONBLOCKED = set(INTR) | {'bool','Symbol','Flags','Vector2','Vector3','Vector4','Quaternion','Rect',
                          'BoundingBox','TRect<float>','LightType','EnumRenderLightmapUVGenerationType','ToolProps','Color'}
EXTRA_NONBLOCKED = set()

class ParseError(Exception): pass
MATH = {'Vector2':2,'Vector3':3,'Vector4':4,'Quaternion':4}

def split_targs(s):
    out, depth, cur = [], 0, ''
    for ch in s:
        if ch == '<': depth += 1
        if ch == '>': depth -= 1
        if ch == ',' and depth == 0:
            out.append(cur); cur = ''
        else: cur += ch
    out.append(cur)
    return out

def templ(t):
    m = re.match(r'^([A-Za-z_:0-9]+)<(.*)>$', t)
    if not m: return None, None
    return m.group(1), split_targs(m.group(2))

class Stream:
    def __init__(self, data, versions=None, log=None):
        self.b = data; self.p = 0
        self.versions = versions or {}   # type name -> version crc
        self.log = log
        self.unknown_types = []
    def u32(self):
        v = struct.unpack_from('<I', self.b, self.p)[0]; self.p += 4; return v
    def u64(self):
        v = struct.unpack_from('<Q', self.b, self.p)[0]; self.p += 8; return v
    def f32(self):
        v = struct.unpack_from('<f', self.b, self.p)[0]; self.p += 4; return v
    def bool_(self):
        c = self.b[self.p]; self.p += 1
        if c not in (0x30, 0x31): raise ParseError('bad bool %r at %d' % (c, self.p-1))
        return c == 0x31
    def string(self):
        n = self.u32()
        if n > len(self.b) - self.p: raise ParseError('bad string len %d at %d' % (n, self.p-4))
        s = self.b[self.p:self.p+n]; self.p += n
        return s.decode('latin-1')
    def sym(self):
        c = self.u64(); return ('sym', c)

    def is_blocked(self, t, mflags=0):
        if mflags & 2: return False
        if t in NONBLOCKED or t in EXTRA_NONBLOCKED: return False
        if t in ('EnumBase', 'KeyframedValueInterface'): return False  # tentative; checked empirically
        return True

    def members_of(self, t):
        vs = VDB.get(t)
        if not vs: return None
        v = self.versions.get(t)
        if v is not None and v in vs: return vs[v]
        if len(vs) == 1 and v is None: return list(vs.values())[0]
        if v is None:
            norm = lambda x: {'int':'int32','long':'int32','unsignedint':'uint32','unsigned__int64':'uint64','__int64':'int64'}.get(x, x)
            sigs = {tuple((m['name'], norm(m['type']), m['flags'] & 1) for m in mm) for mm in vs.values()}
            if len(sigs) == 1: return list(vs.values())[0]
            raise ParseError('no version for %s in class table (vdb has %d)' % (t, len(vs)))
        raise ParseError('version %08x of %s not in vdb' % (v, t))

    def read(self, t, depth=0):
        t = t.replace(' ', '')
        if t in INTR:
            f = INTR[t]; sz = struct.calcsize(f)
            v = struct.unpack_from('<'+f, self.b, self.p)[0]; self.p += sz; return v
        if t == 'bool': return self.bool_()
        if t == 'String': return self.string()
        if t == 'Symbol': return self.sym()
        if t == 'Flags': return ('flags', self.u32())
        if t in MATH:
            n = MATH[t]; v = struct.unpack_from('<%df' % n, self.b, self.p); self.p += 4*n; return v
        base, args = templ(t)
        if t in ('EnumBase', 'KeyframedValueInterface'): return None
        if t == 'HandleBase':
            c = self.u64()
            return ('handleT', c, self.u64()) if c else ('handle', 0)
        if base in ('Handle', 'HandleLock', 'HandleBase'):
            return ('handle', self.u64())
        if t == 'HandleBase': return ('handle', self.u64())
        if base in ('DCArray', 'List', 'Deque', 'Set', 'StdList', 'StdVector', 'Queue'):
            n = self.u32()
            if n > 1000000: raise ParseError('huge count %d for %s at %d' % (n, t, self.p-4))
            return [self.read(args[0], depth+1) for _ in range(n)]
        if base in ('Map', 'StdMap'):
            n = self.u32()
            if n > 1000000: raise ParseError('huge count %d for %s at %d' % (n, t, self.p-4))
            return [(self.read(args[0], depth+1), self.read(args[1], depth+1)) for _ in range(n)]
        if base == 'SArray':
            return [self.read(args[0], depth+1) for _ in range(int(args[1]))]
        if t == 'PropertySet': return self.propset(depth)
        if t in CUSTOM: return CUSTOM[t](self, depth)
        return self.klass(t, depth)

    def klass(self, t, depth=0):
        mem = self.members_of(t)
        if mem is None:
            raise ParseError('unknown type %s at %d' % (t, self.p))
        out = {'__type': t}
        for m in mem:
            if m['flags'] & 1: continue
            mt = m['type']
            if mt.startswith('Ptr<'): continue  # type-level MetaSerializeDisable
            if self.is_blocked(mt, m['flags']):
                start = self.p; size = self.u32()
                if size < 4 or start + size > len(self.b):
                    raise ParseError('%s.%s: bad block size %d at %d' % (t, m['name'], size, start))
                v = self.read(mt, depth+1)
                if self.p != start + size:
                    raise ParseError('%s.%s (%s): block end mismatch: at %d expected %d' % (t, m['name'], mt, self.p, start+size))
            else:
                v = self.read(mt, depth+1)
            out[m['name']] = v
        if t in POST: POST[t](self, out, depth)
        return out

    def block(self, fn):
        start = self.p; size = self.u32()
        v = fn()
        if self.p != start + size:
            raise ParseError('custom block end mismatch at %d expected %d' % (self.p, start+size))
        return v

    def propset(self, depth=0):
        ver = self.read('int32'); flags = self.u32()
        out = {'__type': 'PropertySet', 'version': ver, 'flags': flags, 'parents': [], 'props': []}
        def body():
            np = self.u32()
            out['parents'] = [self.u64() for _ in range(np)]
            if ver == 1:
                raise ParseError('propVersion 1 split block not handled')
            nt = self.u32()
            for _ in range(nt):
                tc = self.u64(); n = self.u32(); tn = tname(tc)
                for _ in range(n):
                    k = self.u64()
                    if tn.startswith('#'):
                        raise ParseError('unknown property value type %s (key %016x) at %d' % (tn, k, self.p))
                    v = self.read(tn, depth+1)
                    out['props'].append((k, tn, v))
            if flags & 0x400:
                out['embedded'] = self.propset(depth+1)
        self.block(body)
        return out

def scene_post(s, out, depth):
    def body():
        n = s.u32()
        out['agents'] = [s.klass('Scene::AgentInfo', depth+1) for _ in range(n)]
    s.block(body)

CUSTOM = {}
POST = {'Scene': scene_post}

def open_meta(path_or_bytes):
    b = open(path_or_bytes, 'rb').read() if isinstance(path_or_bytes, str) else path_or_bytes
    magic, ds, dbg, asy, n = struct.unpack_from('<4sIIII', b, 0)
    vers = {}; table = []
    for i in range(n):
        c, v = struct.unpack_from('<QI', b, 20 + 12*i)
        nm = tname(c); vers[nm] = v; table.append((nm, v))
    hdr = 20 + 12*n
    st = Stream(b[hdr:hdr+ds], vers)
    st.magic = magic; st.table = table
    st.debug = b[hdr+ds:hdr+ds+dbg]; st.asyncs = b[hdr+ds+dbg:hdr+ds+dbg+asy]
    return st

def parse(path, root=None):
    st = open_meta(path)
    root = root or st.table[0][0]
    v = st.read(root)
    return st, v

# ---- Animation (as embedded in ChoreResource.mControlAnimation) ----
def animation_post(s, out, depth):
    def body():
        total = s.u32(); dbs = s.u32(); ntypes = s.u32()
        types = []
        for _ in range(ntypes):
            c = s.u64(); cnt = struct.unpack_from('<H', s.b, s.p)[0]; ver = struct.unpack_from('<H', s.b, s.p+2)[0]; s.p += 4
            types.append((tname(c), cnt, ver))
        vals = []
        for tn, cnt, ver in types:
            for _ in range(cnt):
                vals.append(s.read(tn, depth+1))
        flags = [s.u32() for _ in range(total)]
        names = None
        if True:  # u16 present even when total == 0 [LOCAL]
            v = struct.unpack_from('<H', s.b, s.p)[0]; s.p += 2
            if v == 0:
                names = [s.u64() for _ in range(total)]
        out['valueTypes'] = types; out['values'] = vals; out['valueFlags'] = flags; out['valueNames'] = names
        out['dataBufferSize'] = dbs
    s.block(body)
POST['Animation'] = animation_post

def chore_post(s, out, depth):
    out['resources'] = [s.klass('ChoreResource', depth+1) for _ in range(out['mNumResources'])]
    out['agents'] = [s.klass('ChoreAgent', depth+1) for _ in range(out['mNumAgents'])]
POST['Chore'] = chore_post

def dependency_loader(s, depth):
    b = s.bool_()
    if not b: return None
    c = s.u64(); tn = tname(c)
    return {'type': tn, 'names': s.read(tn, depth+1)}
CUSTOM['DependencyLoader<1>'] = dependency_loader

def tool_props(s, depth):
    b = s.bool_()
    if b: return s.propset(depth+1)
    return None
CUSTOM['ToolProps'] = tool_props

def walk_path_post(s, out, depth):
    n = s.u32(); segs = []
    for _ in range(n):
        c = s.u64(); tn = tname(c); segs.append((tn, s.read(tn, depth+1)))
    out['segments'] = segs
POST['WalkPath'] = walk_path_post

def chore_resource_post(s, out, depth):
    if out.get('mbEmbedded'):
        h1 = s.u64(); h2 = s.u64(); tn = tname(h1)
        if out['mVersion'] == 0:
            raise ParseError('embedded with version 0 (string type name) not handled')
        out['embedded'] = (tn, s.read(tn, depth+1))
POST['ChoreResource'] = chore_resource_post

# ---- Dlg family ----
def dlg_object_props_post(s, out, depth):
    f = out['mFlags'][1]
    for bit, nm in ((1, 'user'), (2, 'production'), (4, 'tool')):
        if f & bit: out[nm] = s.propset(depth+1)
POST['DlgObjectProps'] = dlg_object_props_post

def dlg_vis_post(s, out, depth):
    if out['mFlags'][1] & 1: out['rule'] = s.klass('Rule', depth+1)
POST['DlgVisibilityConditions'] = dlg_vis_post

def poly_list(s, depth):
    n = s.u32(); items = []
    for _ in range(n):
        c = s.u64(); tn = tname(c); items.append(s.klass(tn, depth+1))
    return items
CUSTOM['DlgChildSet'] = lambda s, d: poly_list(s, d)
CUSTOM['DlgConditionSet'] = lambda s, d: poly_list(s, d)
CUSTOM['JiraRecordManager'] = lambda s, d: None   # lives in the debug section

def dlg_post(s, out, depth):
    nf = s.u32(); out['folders'] = [s.klass('DlgFolder', depth+1) for _ in range(nf)]
    out['nodes'] = poly_list(s, depth)
    if s.p < len(s.b):
        out['toolFlag'] = s.bool_()
POST['Dlg'] = dlg_post

def exch_post(s, out, depth):
    f = out['Baseclass_DlgNode']['mFlags'][1]
    if f & 1: raise ParseError('NoteCollection not implemented')
    if f & 2: out['lines'] = s.klass('DlgLineCollection', depth+1)
POST['DlgNodeExchange'] = exch_post

_orig_members_of = Stream.members_of
def _members_of(self, t):
    if t.startswith('ScriptEnum:') and t not in VDB:
        return [{'name': 'mCurValue', 'type': 'String', 'flags': 0}]
    return _orig_members_of(self, t)
Stream.members_of = _members_of
