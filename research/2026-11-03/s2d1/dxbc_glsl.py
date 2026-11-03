#!/usr/bin/env python3
"""A prototype DXBC (SM5 vertex and pixel shader) to GLSL 4.60 translator, for impellerc.

It proves the route the S2d design takes: a pack shader's DXBC, instruction for instruction, as
GLSL that Flutter's impellerc compiles for Metal, Vulkan and GLES. Not the product translator (that
is Dart, in the slicer); it covers the opcodes the post shaders and the Mesh programs use.

Rules it follows [SRC d3d11TokenizedProgramFormat.hpp] [SRC D3D11 functional specification]:
- registers are typeless: temps are `vec4` and integer instructions go through floatBitsToInt /
  floatBitsToUint and back, so every value keeps its bits;
- comparisons write 0xffffffff or 0; `movc` and conditionals test the bits for non-zero;
- `mad` is written a*b+c on `precise` temps, so nothing is contracted beyond the shader's own order;
- constant buffers become uniform blocks of vec4 arrays named by the binding table's parameter id;
- each (texture, sampler) pair the shader samples becomes one combined sampler; `ld` fetches from it;
- inputs and outputs keep their signature registers as locations; SV_Position becomes gl_FragCoord
  (pixel) or gl_Position (vertex).

Usage: dxbc_glsl.py <pack shader blob> <out.glsl>
"""
import re
import struct
import sys

# The disassembler's decoding tables and helpers (OPS, REG, Reader, chunks, signature, split_blob, f32),
# loaded from the file beside this one without running its main.
exec(open(__file__.rsplit('/', 1)[0] + '/dxbc_disasm.py').read().replace("if __name__ == '__main__':\n    main()", ''))

PARAM_NAMES = {0: 'BufferCamera', 1: 'BufferScene', 3: 'BufferObject', 4: 'BufferInstance', 6: 'BufferLightEnv',
               7: 'BufferLightCin', 13: 'BufferPost', 15: 'BufferLightEnvData', 19: 'BufferLightAmbient',
               27: 'BufferMaterialBase', 28: 'BufferMaterialMain'}


class Op:
    """One decoded operand: register kind, index, component selection and modifier."""

    def __init__(self, kind, index, comps, mod, imm=None, rel=None):
        self.kind, self.index, self.comps, self.mod, self.imm, self.rel = kind, index, comps, mod, imm, rel


def decode_operand(r):
    tok = r.take()
    ncomp = tok & 3
    sel = (tok >> 2) & 3
    typ = (tok >> 12) & 0xff
    ndim = (tok >> 20) & 3
    reps = [(tok >> (22 + 3 * k)) & 7 for k in range(3)]
    mod = 0
    if tok >> 31:
        ext = r.take()
        if ext & 0x3f == 1:
            mod = (ext >> 6) & 0xff
    if typ in (4, 5):
        n = 4 if ncomp == 2 else 1
        return Op('l', None, 'xyzw'[:n], 0, imm=[r.take() for _ in range(n)])
    idx, rel = [], None
    for k in range(ndim):
        rp = reps[k]
        v = r.take() if rp in (0, 3) else 0
        if rp in (2, 3):
            rel = (k, decode_operand(r))
        idx.append(v)
    comps = 'xyzw'
    if ncomp == 2:
        if sel == 0:
            m = (tok >> 4) & 0xf
            comps = ''.join('xyzw'[k] for k in range(4) if m >> k & 1)
        elif sel == 1:
            comps = ''.join('xyzw'[(tok >> (4 + 2 * k)) & 3] for k in range(4))
        else:
            comps = 'xyzw'[(tok >> 4) & 3]
    elif ncomp == 1:
        comps = 'x'
    return Op(REG.get(typ, 'op%d' % typ), idx, comps, mod, rel=rel)


class Translator:
    def __init__(self, blob):
        self.recs, self.dx = split_blob(blob)
        ch = chunks(self.dx)
        self.isgn = signature(self.dx, ch['ISGN'][0])
        self.osgn = signature(self.dx, ch['OSGN'][0])
        off, size = ch['SHEX']
        self.toks = struct.unpack_from('<%dI' % (size // 4), self.dx, off)
        self.kind = {0: 'ps', 1: 'vs'}[self.toks[0] >> 16]
        self.cbuf = {}        # slot -> (param, vec4 count)
        self.tex = {}         # t slot -> dimension
        self.texint = {}      # t slot -> '' (float), 'i' or 'u' (integer texels)
        self.pairs = {}       # (t, s) -> combined sampler name
        self.ntemps = 0
        self.body = []
        self.indent = 1
        self.param_of_slot = {(slot, 'cb'): p for p, _, size, slot, samp, _ in self.recs if size}
        self.sampler_of_tex = {slot: samp for p, _, size, slot, samp, _ in self.recs if not size and samp != 0xff}

    # --- operand text -----------------------------------------------------------------------
    def reg(self, o):
        if o.kind == 'r':
            return 'r%d' % o.index[0]
        if o.kind == 'v':
            return self.input_name(o.index[0])
        if o.kind == 'o':
            return 'o%d' % o.index[0]
        if o.kind == 'cb':
            slot, row = o.index
            p = self.param_of_slot.get((slot, 'cb'), slot)
            if o.rel:
                return 'cb%d[%s + %d]' % (p, self.int_scalar(o.rel[1]), row)
            return 'cb%d[%d]' % (p, row)
        raise NotImplementedError(o.kind)

    def input_name(self, reg):
        for name, sidx, sv, ctype, r, mask, rw in self.isgn:
            if r == reg and sv == 1 and self.kind == 'ps':
                return 'gl_FragCoord'
        return 'v%d' % reg

    def int_scalar(self, o):
        return 'floatBitsToInt(%s.%s)' % (self.reg(o), o.comps[0])

    def src(self, o, n, typ='f'):
        """Operand as an n-component expression of type f (float), i (int) or u (uint)."""
        if o.kind == 'l':
            vals = (o.imm * 4)[:n] if len(o.imm) == 1 else [o.imm['xyzw'.index(c)] for c in 'xyzw'[:n]]
            if typ == 'f':
                items = ['uintBitsToFloat(0x%08xu)' % v if not self.plain(v) else self.flit(v) for v in vals]
            elif typ == 'i':
                items = ['%d' % (v - (1 << 32) if v >= 1 << 31 else v) for v in vals]
            else:
                items = ['0x%08xu' % v for v in vals]
            t = {'f': 'vec', 'i': 'ivec', 'u': 'uvec'}[typ]
            return items[0] if n == 1 else '%s%d(%s)' % (t, n, ', '.join(items))
        comps = (o.comps * 4)[:n] if len(o.comps) == 1 else o.comps[:n]
        e = '%s.%s' % (self.reg(o), comps)
        if typ == 'i':
            e = 'floatBitsToInt(%s)' % e
        elif typ == 'u':
            e = 'floatBitsToUint(%s)' % e
        if o.mod in (2, 3):
            e = 'abs(%s)' % e
        if o.mod in (1, 3):
            e = '(-%s)' % e
        return e

    @staticmethod
    def plain(v):
        f = f32(v)
        return v == 0 or (repr(f) == repr(float(repr(f))) and 1e-30 < abs(f) < 1e30 and struct.unpack('<I', struct.pack('<f', float(repr(f))))[0] == v)

    @staticmethod
    def flit(v):
        f = f32(v)
        s = repr(f)
        if 'e' not in s and '.' not in s:
            s += '.0'
        return s

    def dest(self, o):
        return self.reg(o), o.comps

    def emit(self, line):
        self.body.append('  ' * self.indent + line)

    def assign(self, d, expr, n_expr, sat=False, typ='f'):
        name, mask = self.dest(d)
        n = len(mask)
        if typ == 'i':
            expr = 'intBitsToFloat(%s)' % expr
        elif typ == 'u':
            expr = 'uintBitsToFloat(%s)' % expr
        if sat:
            expr = 'clamp(%s, 0.0, 1.0)' % expr
        if n_expr == 4 and n < 4:
            expr = '(%s).%s' % (expr, mask)
        elif n_expr == 1 and n > 1:
            expr = 'vec%d(%s)' % (n, expr)
        self.emit('%s.%s = %s;' % (name, mask, expr))

    # --- instructions --------------------------------------------------------------------------
    def run(self):
        t = self.toks
        i = 2
        while i < t[1]:
            tok = t[i]
            opc = tok & 0x7ff
            name = OPS[opc]
            if name == 'customdata':
                i += t[i + 1]
                continue
            n = (tok >> 24) & 0x7f
            r = Reader(list(t[i:i + n]))
            r.take()
            ext = tok >> 31
            self.offset = None
            while ext:
                e = r.take()
                if e & 0x3f == 1:
                    o = [((e >> b) & 0xf) for b in (9, 13, 17)]
                    self.offset = [v - 16 if v > 7 else v for v in o]
                ext = e >> 31
            self.instr(name, tok, r, n)
            i += n
        return self

    def instr(self, name, tok, r, n):
        sat = bool((tok >> 13) & 1)
        nz = bool((tok >> 18) & 1)
        if name == 'dcl_constantbuffer':
            o = decode_operand(r)
            self.cbuf[o.index[0]] = o.index[1]
            return
        if name == 'dcl_resource':
            o = decode_operand(r)
            rt = r.take()
            self.tex[o.index[0]] = (tok >> 11) & 0x1f
            self.texint[o.index[0]] = {3: 'i', 4: 'u'}.get(rt & 0xf, '')
            return
        if name == 'dcl_temps':
            self.ntemps = r.take()
            return
        if name.startswith('dcl') or name in ('ret',):
            return
        ops = []
        while r.i < n:
            ops.append(decode_operand(r))
        if name in NO_TEST:
            name += '_nz'
        f = getattr(self, 'op_' + name, None)
        if f is None:
            raise NotImplementedError(name)
        f(ops, sat, nz)

    def lanes(self, d):
        return len(d.comps)

    def binary(self, ops, sat, fmt, typ='f'):
        d, a, b = ops
        n = 4
        self.assign(d, fmt % (self.src(a, n, typ), self.src(b, n, typ)), n, sat, typ)

    def op_mov(self, ops, sat, nz):
        self.assign(ops[0], self.src(ops[1], 4), 4, sat)

    def op_add(self, ops, sat, nz):
        self.binary(ops, sat, '(%s + %s)')

    def op_mul(self, ops, sat, nz):
        self.binary(ops, sat, '(%s * %s)')

    def op_div(self, ops, sat, nz):
        self.binary(ops, sat, '(%s / %s)')

    def op_min(self, ops, sat, nz):
        self.binary(ops, sat, 'min(%s, %s)')

    def op_max(self, ops, sat, nz):
        self.binary(ops, sat, 'max(%s, %s)')

    def op_mad(self, ops, sat, nz):
        d, a, b, c = ops
        self.assign(d, '(%s * %s + %s)' % (self.src(a, 4), self.src(b, 4), self.src(c, 4)), 4, sat)

    def dot(self, ops, sat, k):
        d, a, b = ops
        self.assign(d, 'dot(%s, %s)' % (self.src(a, k), self.src(b, k)), 1, sat)

    def op_dp2(self, ops, sat, nz):
        self.dot(ops, sat, 2)

    def op_dp3(self, ops, sat, nz):
        self.dot(ops, sat, 3)

    def op_dp4(self, ops, sat, nz):
        self.dot(ops, sat, 4)

    def unary(self, ops, sat, fn):
        self.assign(ops[0], '%s(%s)' % (fn, self.src(ops[1], 4)), 4, sat)

    def op_rsq(self, ops, sat, nz):
        self.unary(ops, sat, 'inversesqrt')

    def op_sqrt(self, ops, sat, nz):
        self.unary(ops, sat, 'sqrt')

    def op_exp(self, ops, sat, nz):
        self.unary(ops, sat, 'exp2')

    def op_log(self, ops, sat, nz):
        self.unary(ops, sat, 'log2')

    def op_frc(self, ops, sat, nz):
        self.unary(ops, sat, 'fract')

    def op_round_ni(self, ops, sat, nz):
        self.unary(ops, sat, 'floor')

    def op_round_pi(self, ops, sat, nz):
        self.unary(ops, sat, 'ceil')

    def op_round_z(self, ops, sat, nz):
        self.unary(ops, sat, 'trunc')

    def op_round_ne(self, ops, sat, nz):
        self.unary(ops, sat, 'roundEven')

    def op_rcp(self, ops, sat, nz):
        self.assign(ops[0], '(1.0 / %s)' % self.src(ops[1], 4), 4, sat)

    def compare(self, ops, glsl, typ='f'):
        d, a, b = ops
        self.assign(d, 'mix(uvec4(0u), uvec4(0xffffffffu), %s(%s, %s))' % (glsl, self.src(a, 4, typ), self.src(b, 4, typ)),
                    4, typ='u')

    def op_lt(self, ops, sat, nz):
        self.compare(ops, 'lessThan')

    def op_ge(self, ops, sat, nz):
        self.compare(ops, 'greaterThanEqual')

    def op_eq(self, ops, sat, nz):
        self.compare(ops, 'equal')

    def op_ne(self, ops, sat, nz):
        self.compare(ops, 'notEqual')

    def op_ilt(self, ops, sat, nz):
        self.compare(ops, 'lessThan', 'i')

    def op_ige(self, ops, sat, nz):
        self.compare(ops, 'greaterThanEqual', 'i')

    def op_ieq(self, ops, sat, nz):
        self.compare(ops, 'equal', 'i')

    def op_ine(self, ops, sat, nz):
        self.compare(ops, 'notEqual', 'i')

    def op_ult(self, ops, sat, nz):
        self.compare(ops, 'lessThan', 'u')

    def op_uge(self, ops, sat, nz):
        self.compare(ops, 'greaterThanEqual', 'u')

    def op_movc(self, ops, sat, nz):
        d, c, a, b = ops
        self.assign(d, 'mix(%s, %s, notEqual(%s, uvec4(0u)))' % (self.src(b, 4), self.src(a, 4), self.src(c, 4, 'u')), 4, sat)

    def bits(self, ops, fmt, typ='u'):
        d, a, b = ops
        self.assign(d, fmt % (self.src(a, 4, typ), self.src(b, 4, typ)), 4, typ=typ)

    def op_and(self, ops, sat, nz):
        self.bits(ops, '(%s & %s)')

    def op_or(self, ops, sat, nz):
        self.bits(ops, '(%s | %s)')

    def op_xor(self, ops, sat, nz):
        self.bits(ops, '(%s ^ %s)')

    def op_not(self, ops, sat, nz):
        self.assign(ops[0], '(~%s)' % self.src(ops[1], 4, 'u'), 4, typ='u')

    def op_iadd(self, ops, sat, nz):
        self.bits(ops, '(%s + %s)', 'i')

    def op_imul(self, ops, sat, nz):
        self.bits(ops[1:], '(%s * %s)', 'i')

    def op_ishl(self, ops, sat, nz):
        self.bits(ops, '(%s << (%s & 31))', 'i')

    def op_ishr(self, ops, sat, nz):
        self.bits(ops, '(%s >> (%s & 31))', 'i')

    def op_ushr(self, ops, sat, nz):
        self.bits(ops, '(%s >> (%s & 31u))')

    def op_imad(self, ops, sat, nz):
        d, a, b, c = ops
        self.assign(d, '(%s * %s + %s)' % (self.src(a, 4, 'i'), self.src(b, 4, 'i'), self.src(c, 4, 'i')), 4, typ='i')

    def op_ftoi(self, ops, sat, nz):
        self.assign(ops[0], 'ivec4(%s)' % self.src(ops[1], 4), 4, typ='i')

    def op_ftou(self, ops, sat, nz):
        self.assign(ops[0], 'uvec4(%s)' % self.src(ops[1], 4), 4, typ='u')

    def op_itof(self, ops, sat, nz):
        self.assign(ops[0], 'vec4(%s)' % self.src(ops[1], 4, 'i'), 4, sat)

    def op_utof(self, ops, sat, nz):
        self.assign(ops[0], 'vec4(%s)' % self.src(ops[1], 4, 'u'), 4, sat)

    def op_f16tof32(self, ops, sat, nz):
        d, a = ops
        name, mask = self.dest(d)
        comps = (a.comps * 4)[:4] if len(a.comps) == 1 else a.comps
        for k, c in enumerate('xyzw'):
            if c in mask:
                self.emit('%s.%s = unpackHalf2x16(floatBitsToUint(%s.%s) & 0xffffu).x;' % (name, c, self.reg(a), comps[k]))

    def op_ubfe(self, ops, sat, nz):
        d, w, o, a = ops
        name, mask = self.dest(d)
        for k, c in enumerate('xyzw'):
            if c in mask:
                self.emit('%s.%s = uintBitsToFloat(bitfieldExtract(%s, int(%s & 31u), int(%s & 31u)));' % (
                    name, c, self.src1(a, k, 'u'), self.src1(o, k, 'u'), self.src1(w, k, 'u')))

    def src1(self, o, k, typ):
        return '(%s).%s' % (self.src(o, 4, typ), 'xyzw'[k]) if o.kind != 'l' else self.src(Op('l', None, 'x', 0, imm=[(o.imm * 4)[k]]), 1, typ)

    def op_firstbit_lo(self, ops, sat, nz):
        self.assign(ops[0], 'findLSB(%s)' % self.src(ops[1], 4, 'u'), 4, typ='i')

    def op_deriv_rtx_coarse(self, ops, sat, nz):
        self.unary(ops, sat, 'dFdxCoarse')

    def op_deriv_rty_coarse(self, ops, sat, nz):
        self.unary(ops, sat, 'dFdyCoarse')

    def op_deriv_rtx(self, ops, sat, nz):
        self.unary(ops, sat, 'dFdx')

    def op_deriv_rty(self, ops, sat, nz):
        self.unary(ops, sat, 'dFdy')

    # --- flow ----------------------------------------------------------------------------------
    def cond(self, o, nz):
        return '(%s %s 0u)' % (self.src(o, 1, 'u'), '!=' if nz else '==')

    def op_if_nz(self, ops, sat, nz):
        self.emit('if %s {' % self.cond(ops[0], nz))
        self.indent += 1

    op_if_z = op_if_nz

    def op_else(self, ops, sat, nz):
        self.indent -= 1
        self.emit('} else {')
        self.indent += 1

    def op_endif(self, ops, sat, nz):
        self.indent -= 1
        self.emit('}')

    def op_loop(self, ops, sat, nz):
        self.emit('while (true) {')
        self.indent += 1

    op_endloop = op_endif

    def op_break(self, ops, sat, nz):
        self.emit('break;')

    def op_breakc_nz(self, ops, sat, nz):
        self.emit('if %s break;' % self.cond(ops[0], nz))

    op_breakc_z = op_breakc_nz

    def op_continue(self, ops, sat, nz):
        self.emit('continue;')

    def op_discard_nz(self, ops, sat, nz):
        self.emit('if %s discard;' % self.cond(ops[0], nz))

    op_discard_z = op_discard_nz

    # --- textures ------------------------------------------------------------------------------
    def sampler(self, t, s):
        key = (t, s)
        if key not in self.pairs:
            self.pairs[key] = 't%d_s%d' % key if s is not None else 't%d' % t
        return self.pairs[key]

    def coord(self, o, t):
        dim = self.tex.get(t, 3)
        n = {3: 2, 8: 3, 5: 3, 6: 3}.get(dim, 2)
        return self.src(o, n), n

    def swz(self, d, res):
        """Destination of a texture result: the resource operand's swizzle then the mask."""
        name, mask = self.dest(d)
        return name, mask, res.comps

    def tex_assign(self, d, res, expr):
        name, mask, rs = self.swz(d, res)
        self.emit('%s.%s = (%s).%s;' % (name, mask, expr, ''.join(rs['xyzw'.index(c)] for c in mask)))

    def op_sample(self, ops, sat, nz):
        d, c, res, smp = ops
        cc, _ = self.coord(c, res.index[0])
        self.tex_assign(d, res, 'texture(%s, %s)' % (self.sampler(res.index[0], smp.index[0]), cc))

    def op_sample_l(self, ops, sat, nz):
        d, c, res, smp, lod = ops
        cc, _ = self.coord(c, res.index[0])
        self.tex_assign(d, res, 'textureLod(%s, %s, %s)' % (self.sampler(res.index[0], smp.index[0]), cc, self.src(lod, 1)))

    def op_sample_d(self, ops, sat, nz):
        d, c, res, smp, dx, dy = ops
        cc, n = self.coord(c, res.index[0])
        g = 2 if n == 3 and self.tex.get(res.index[0]) == 8 else n
        self.tex_assign(d, res, 'textureGrad(%s, %s, %s, %s)' % (
            self.sampler(res.index[0], smp.index[0]), cc, self.src(dx, g), self.src(dy, g)))

    def op_ld(self, ops, sat, nz):
        d, c, res = ops
        t = res.index[0]
        s = self.sampler_of_tex.get(t)
        dim = self.tex.get(t, 3)
        name = self.sampler(t, s)
        if dim == 1:
            expr = 'texelFetch(%s, %s)' % (name, self.src(c, 1, 'i'))
        else:
            n = {3: 2, 8: 3, 5: 3}.get(dim, 2)
            lod = '(%s).%s' % (self.src(c, 4, 'i'), 'xyzw'[n])
            expr = 'texelFetch(%s, %s, %s)' % (name, self.src(c, n, 'i'), lod)
        kind = self.texint.get(t, '')
        if kind:
            expr = '%sBitsToFloat(%s)' % ({'u': 'uint', 'i': 'int'}[kind], expr)
        self.tex_assign(d, res, expr)

    def op_gather4(self, ops, sat, nz):
        d, c, res, smp = ops
        cc, _ = self.coord(c, res.index[0])
        comp = 'xyzw'.index(smp.comps[0])
        nm = self.sampler(res.index[0], smp.index[0])
        if self.offset:
            expr = 'textureGatherOffset(%s, %s, ivec2(%d, %d), %d)' % (nm, cc, self.offset[0], self.offset[1], comp)
        else:
            expr = 'textureGather(%s, %s, %d)' % (nm, cc, comp)
        self.tex_assign(d, res, expr)

    def op_bfi(self, ops, sat, nz):
        d, w, o, a, b = ops
        name, mask = self.dest(d)
        for k, c in enumerate('xyzw'):
            if c in mask:
                self.emit('%s.%s = uintBitsToFloat(bitfieldInsert(%s, %s, int(%s & 31u), int(%s & 31u)));' % (
                    name, c, self.src1(b, k, 'u'), self.src1(a, k, 'u'), self.src1(o, k, 'u'), self.src1(w, k, 'u')))

    def op_resinfo(self, ops, sat, nz):
        d, lod, res = ops
        t = res.index[0]
        expr = 'vec4(vec2(textureSize(%s, %s)), 0.0, 0.0)' % (self.sampler(t, self.sampler_of_tex.get(t)), self.src(lod, 1, 'i'))
        self.tex_assign(d, res, expr)

    # --- output --------------------------------------------------------------------------------
    def glsl(self):
        out = ['#version 460 core', '// Translated from a Minecraft2.exe pack shader by dxbc_glsl.py (research prototype).',
               'precision highp float;', '']
        for slot, rows in sorted(self.cbuf.items()):
            p = self.param_of_slot.get((slot, 'cb'), slot)
            out.append('uniform %s_%d { vec4 cb%d[%d]; };' % (PARAM_NAMES.get(p, 'Buffer'), p, p, rows))
        types = {1: 'samplerBuffer', 3: 'sampler2D', 8: 'sampler2DArray', 5: 'sampler3D', 6: 'samplerCube'}
        for (t, s), nm in sorted(self.pairs.items(), key=lambda kv: kv[1]):
            out.append('uniform %s%s %s;' % (self.texint.get(t, ''), types.get(self.tex.get(t, 3), 'sampler2D'), nm))
        for name, sidx, sv, ctype, reg, mask, rw in self.isgn:
            if sv == 1 and self.kind == 'ps':
                continue
            out.append('layout(location = %d) in vec4 v%d; // %s%d' % (reg, reg, name, sidx))
        for name, sidx, sv, ctype, reg, mask, rw in self.osgn:
            if sv == 1:
                continue
            out.append('layout(location = %d) out vec4 o%d; // %s%d' % (reg, reg, name, sidx))
        out.append('')
        out.append('void main() {')
        for k in range(self.ntemps):
            out.append('  precise vec4 r%d = vec4(0.0);' % k)
        if self.kind == 'vs':
            for name, sidx, sv, ctype, reg, mask, rw in self.osgn:
                if sv == 1:
                    out.append('  vec4 o%d = vec4(0.0);' % reg)
        out += self.body
        if self.kind == 'vs':
            for name, sidx, sv, ctype, reg, mask, rw in self.osgn:
                if sv == 1:
                    out.append('  gl_Position = o%d;' % reg)
        out.append('}')
        return '\n'.join(out) + '\n'


def main():
    t = Translator(open(sys.argv[1], 'rb').read()).run()
    open(sys.argv[2], 'w').write(t.glsl())


if __name__ == '__main__':
    main()
