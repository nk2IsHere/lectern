"""Minimal Direct3D 9 shader-model-3 bytecode disassembler (token format per the public D3D9 DDI docs),
with CTAB constant naming. Used to read MCSM's compiled effects. Usage: as module (disasm(bytes))."""
import struct

OPS = {0:'nop',1:'mov',2:'add',3:'sub',4:'mad',5:'mul',6:'rcp',7:'rsq',8:'dp3',9:'dp4',10:'min',11:'max',
 12:'slt',13:'sge',14:'exp',15:'log',16:'lit',17:'dst',18:'lrp',19:'frc',20:'m4x4',21:'m4x3',22:'m3x4',23:'m3x3',
 24:'m3x2',25:'call',26:'callnz',27:'loop',28:'ret',29:'endloop',30:'label',31:'dcl',32:'pow',33:'crs',34:'sgn',
 35:'abs',36:'nrm',37:'sincos',38:'rep',39:'endrep',40:'if',41:'ifc',42:'else',43:'endif',44:'break',45:'breakc',
 46:'mova',47:'defb',48:'defi',64:'texcoord',65:'texkill',66:'texld',81:'def',88:'cmp',89:'bem',90:'dp2add',
 91:'dsx',92:'dsy',93:'texldd',94:'setp',95:'texldl',96:'breakp'}
NSRC = {1:1,2:2,3:2,4:3,5:2,6:1,7:1,8:2,9:2,10:2,11:2,12:2,13:2,14:1,15:1,16:1,17:2,18:3,19:1,20:2,21:2,22:2,
 23:2,24:2,32:2,33:2,34:3,35:1,36:1,37:1,40:1,41:2,45:2,46:1,65:0,66:2,88:3,90:3,91:1,92:1,93:4,94:2,95:2,96:1,
 25:1,26:2,27:2,38:1,30:1}
NODST = {25,26,27,28,29,30,38,39,40,41,42,43,44,45,96}
RT = {0:'r',1:'v',2:'c',3:'a',4:'oRast',5:'oAttr',6:'o',7:'i',8:'oC',9:'oDepth',10:'s',14:'b',15:'aL',17:'vMisc',19:'p'}
CMP = {1:'_gt',2:'_eq',3:'_ge',4:'_lt',5:'_ne',6:'_le'}
USAGE = {0:'position',1:'blendweight',2:'blendindices',3:'normal',4:'psize',5:'texcoord',6:'tangent',7:'binormal',
 8:'tessfactor',9:'positiont',10:'color',11:'fog',12:'depth',13:'sample'}
TEXT = {1:'_1d',2:'_2d',3:'_cube',4:'_volume'}

def regtype(t): return ((t >> 28) & 7) | ((t >> 8) & 0x18)

def ctab(words):
    """Parse the CTAB comment -> {(set, reg): name} and list of (name, set, reg, count)."""
    names, table = {}, []
    i = 1
    while i < len(words):
        t = words[i]
        if t & 0xffff == 0xfffe:
            n = (t >> 16) & 0x7fff
            blob = struct.pack('<%dI' % n, *words[i + 1:i + 1 + n])
            if blob[:4] == b'CTAB':
                b = blob[4:]
                size, creator, ver, nconst, cinfo, flags, target = struct.unpack_from('<7I', b, 0)
                def s(o): return b[o:b.index(b'\0', o)].decode()
                for k in range(nconst):
                    no, rset, ridx, rcnt, _, ti, dv = struct.unpack_from('<IHHHHII', b, cinfo + 20 * k)
                    table.append((s(no), rset, ridx, rcnt))
            i += n + 1
        else:
            break
    return table

def disasm(code):
    # Telltale wraps each shader: u32 0x13375005, u32 nParams, u32 codeSize, param records, then D3D9 bytecode.
    for tok in (b'\x00\x03\xfe\xff', b'\x00\x03\xff\xff'):
        j = code.find(tok)
        if j >= 0 and j % 4 == 0:
            code = code[j:]; break
    code = code[:len(code) // 4 * 4]
    w = struct.unpack('<%dI' % (len(code) // 4), code)
    ver = w[0]
    kind = 'ps' if ver >> 16 == 0xffff else 'vs'
    table = ctab(w)
    cname = {}
    for name, rset, ridx, rcnt in table:
        pre = {0: 'b', 1: 'i', 2: 'c', 3: 's'}[rset]
        for k in range(rcnt):
            cname[pre + str(ridx + k)] = '%s[%d]' % (name, k) if rcnt > 1 else name
    out = ['%s_%d_%d' % (kind, (ver >> 8) & 0xff, ver & 0xff)]
    for name, rset, ridx, rcnt in table:
        out.append('// %s %s%d..%d' % (name, 'bics'[rset], ridx, ridx + rcnt - 1))
    def reg(t, rel=None):
        rt, n = regtype(t), t & 0x7ff
        r = RT.get(rt, 'R%d_' % rt) + str(n)
        if rt == 17: r = {0: 'vPos', 1: 'vFace'}.get(n, r)
        if rt == 2 and r in cname: r += '{' + cname[r] + '}'
        if rt == 10 and r in cname: r += '{' + cname[r] + '}'
        return r
    def src(t, rel):
        r = reg(t)
        if t & 0x2000 and rel is not None: r = r.split('{')[0] + '[%s]' % rel
        sw = (t >> 16) & 0xff
        comps = ''.join('xyzw'[(sw >> (2 * k)) & 3] for k in range(4))
        if comps == 'xyzw': comps = ''
        elif len(set(comps)) == 1: comps = comps[0]
        mod = (t >> 24) & 0xf
        s = r + ('.' + comps if comps else '')
        return {0: s, 1: '-' + s, 2: s + '_bias', 3: '-' + s + '_bias', 4: s + '_bx2', 5: '-' + s + '_bx2', 6: '1-' + s,
                7: s + '_x2', 8: '-' + s + '_x2', 9: s + '_dz', 10: s + '_dw', 11: '|' + s + '|', 12: '-|' + s + '|',
                13: '!' + s}.get(mod, s + '_mod%d' % mod)
    def dst(t):
        m = (t >> 16) & 0xf
        mods = ('_sat' if t & 0x100000 else '') + ('_pp' if t & 0x200000 else '') + ('_centroid' if t & 0x400000 else '')
        return mods, reg(t) + ('' if m == 0xf else '.' + ''.join('xyzw'[k] for k in range(4) if m >> k & 1))
    i = 1
    while i < len(w):
        t = w[i]
        op = t & 0xffff
        if op == 0xfffe:
            i += ((t >> 16) & 0x7fff) + 1; continue
        if op == 0xffff: break
        ln = (t >> 24) & 0xf
        toks = w[i + 1:i + 1 + ln]
        name = OPS.get(op, 'op%d' % op)
        ctl = (t >> 16) & 0xff
        if op == 31:
            u, d = toks[0], toks[1]
            if regtype(d) == 10:
                out.append('dcl%s %s' % (TEXT.get((u >> 27) & 0xf, ''), reg(d)))
            else:
                us = USAGE.get(u & 0x1f, '?') + (str((u >> 16) & 0xf) if (u >> 16) & 0xf else '')
                out.append('dcl_%s %s' % (us, dst(d)[1]))
        elif op == 81:
            f = struct.unpack('<4f', struct.pack('<4I', *toks[1:5]))
            out.append('def %s, %s' % (reg(toks[0]), ', '.join('%g' % x for x in f)))
        elif op in (47, 48):
            out.append('%s %s, %s' % (name, reg(toks[0]), list(toks[1:])))
        else:
            if op in (41, 45, 94): name += CMP.get(ctl, '')
            if op == 66 and ctl == 1: name = 'texldp'
            if op == 66 and ctl == 2: name = 'texldb'
            args, mods = [], ''
            k = 0
            if op not in NODST and ln > 0:
                mods, d = dst(toks[0]); args.append(d); k = 1
            while k < len(toks):
                s = toks[k]; rel = None
                if s & 0x2000 and k + 1 < len(toks):
                    rel = src(toks[k + 1], None); k += 1
                args.append(src(s, rel)); k += 1
            pred = '(p) ' if t & 0x10000000 else ''
            out.append(pred + name + mods + ' ' + ', '.join(args))
        i += ln + 1
    return '\n'.join(out)
