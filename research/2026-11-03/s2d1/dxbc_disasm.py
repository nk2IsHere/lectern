#!/usr/bin/env python3
"""A small DXBC (Shader Model 4/5) disassembler for S2's shader packs.

Written from Microsoft's public tokenized-program description (d3d11TokenizedProgramFormat.hpp in
the Windows SDK) [SRC d3d11TokenizedProgramFormat.hpp]; it prints fxc-like assembly, enough to read
what a material or post shader computes. It handles the vertex, pixel and compute shaders S2 ships.

A pack shader blob (fxpack_s2.py dump) starts with Telltale's binding table before the DXBC
container [EXE2 0x1408ecb80]: u32 n, u32 dxbcSize, for vertex shaders 8 more bytes, then n records
of 7 bytes {u8 parameter, u8 0, u16 size, u8 slot, u8 sampler slot or 0xff, u8 0}; see the README.

Usage: dxbc_disasm.py <blob> [--table]
"""
import struct
import sys

OPS = ('add and break breakc call callc case continue continuec cut default deriv_rtx deriv_rty discard div '
       'dp2 dp3 dp4 else emit emitthencut endif endloop endswitch eq exp frc ftoi ftou ge iadd if ieq ige ilt '
       'imad imax imin imul ine ineg ishl ishr itof label ld ld_ms log loop lt mad min max customdata mov movc '
       'mul ne nop not or resinfo ret retc round_ne round_ni round_pi round_z rsq sample sample_c sample_c_lz '
       'sample_l sample_d sample_b sqrt switch sincos udiv ult uge umul umad umax umin ushr utof xor '
       'dcl_resource dcl_constantbuffer dcl_sampler dcl_index_range dcl_outputtopology dcl_inputprimitive '
       'dcl_maxout dcl_input dcl_input_sgv dcl_input_siv dcl_input_ps dcl_input_ps_sgv dcl_input_ps_siv '
       'dcl_output dcl_output_sgv dcl_output_siv dcl_temps dcl_indexableTemp dcl_globalFlags reserved0 lod '
       'gather4 sample_pos sample_info reserved1 hs_decls hs_control_point_phase hs_fork_phase hs_join_phase '
       'emit_stream cut_stream emitthencut_stream fcall bufinfo deriv_rtx_coarse deriv_rtx_fine '
       'deriv_rty_coarse deriv_rty_fine gather4_c gather4_po gather4_po_c rcp f32tof16 f16tof32 uaddc usubb '
       'countbits firstbit_hi firstbit_lo firstbit_shi ubfe ibfe bfi bfrev swapc dcl_stream dcl_function_body '
       'dcl_function_table dcl_interface dcl_input_control_point_count dcl_output_control_point_count '
       'dcl_tessellator_domain dcl_tessellator_partitioning dcl_tessellator_output_primitive '
       'dcl_hs_max_tessfactor dcl_hs_fork_phase_instance_count dcl_hs_join_phase_instance_count '
       'dcl_thread_group dcl_uav_typed dcl_uav_raw dcl_uav_structured dcl_tgsm_raw dcl_tgsm_structured '
       'dcl_resource_raw dcl_resource_structured ld_uav_typed store_uav_typed ld_raw store_raw ld_structured '
       'store_structured atomic_and atomic_or atomic_xor atomic_cmp_store atomic_iadd atomic_imax atomic_imin '
       'atomic_umax atomic_umin imm_atomic_alloc imm_atomic_consume imm_atomic_iadd imm_atomic_and '
       'imm_atomic_or imm_atomic_xor imm_atomic_exch imm_atomic_cmp_exch imm_atomic_imax imm_atomic_imin '
       'imm_atomic_umax imm_atomic_umin sync dadd dmax dmin dmul deq dge dlt dne dmov dmovc dtof ftod '
       'eval_snapped eval_sample_index eval_centroid dcl_gs_instance_count').split()

REG = {0: 'r', 1: 'v', 2: 'o', 3: 'x', 6: 's', 7: 't', 8: 'cb', 9: 'icb', 10: 'l', 11: 'vPrim',
       12: 'oDepth', 13: 'null', 15: 'oMask', 30: 'u', 31: 'g', 32: 'vThreadID', 33: 'vThreadGroupID',
       34: 'vThreadIDInGroup', 35: 'vCoverage', 36: 'vThreadIDInGroupFlattened', 38: 'oDepthGE',
       39: 'oDepthLE'}
DIMS = {1: 'buffer', 2: 'texture1d', 3: 'texture2d', 4: 'texture2dms', 5: 'texture3d', 6: 'texturecube',
        7: 'texture1darray', 8: 'texture2darray', 9: 'texture2dmsarray', 10: 'texturecubearray',
        11: 'raw_buffer', 12: 'structured_buffer'}
RET = {1: 'unorm', 2: 'snorm', 3: 'sint', 4: 'uint', 5: 'float', 6: 'mixed', 7: 'double'}
INTERP = {0: '', 1: 'constant', 2: 'linear', 3: 'linear centroid', 4: 'linear noperspective',
          5: 'linear noperspective centroid', 6: 'linear sample', 7: 'linear noperspective sample'}
SV = {1: 'position', 2: 'clip_distance', 3: 'cull_distance', 4: 'rendertarget_array_index',
      5: 'viewport_array_index', 6: 'vertex_id', 7: 'primitive_id', 8: 'instance_id', 9: 'is_front_face',
      10: 'sampleIndex'}
XYZW = 'xyzw'
NO_TEST = {'if', 'breakc', 'continuec', 'retc', 'discard', 'callc'}
DECL = {'dcl_resource', 'dcl_constantbuffer', 'dcl_sampler', 'dcl_input', 'dcl_input_sgv', 'dcl_input_siv',
        'dcl_input_ps', 'dcl_input_ps_sgv', 'dcl_input_ps_siv', 'dcl_output', 'dcl_output_sgv',
        'dcl_output_siv', 'dcl_temps', 'dcl_indexableTemp', 'dcl_globalFlags', 'dcl_thread_group',
        'dcl_uav_typed', 'dcl_uav_raw', 'dcl_uav_structured', 'dcl_tgsm_raw', 'dcl_tgsm_structured',
        'dcl_resource_raw', 'dcl_resource_structured'}


def f32(u):
    return struct.unpack('<f', struct.pack('<I', u))[0]


def imm(u):
    """An immediate printed as fxc does: a float when it reads as one, else an integer."""
    f = f32(u)
    if u == 0:
        return '0'
    if (u & 0x7f800000) and (u & 0x7f800000) != 0x7f800000 and 1e-8 < abs(f) < 1e9:
        return repr(f)
    return str(u if u < 0x80000000 else u - (1 << 32))


class Reader:
    def __init__(self, toks):
        self.t = toks
        self.i = 0

    def take(self):
        v = self.t[self.i]
        self.i += 1
        return v

    def operand(self):
        tok = self.take()
        ncomp = tok & 3
        sel = (tok >> 2) & 3
        typ = (tok >> 12) & 0xff
        ndim = (tok >> 20) & 3
        reps = [(tok >> (22 + 3 * k)) & 7 for k in range(3)]
        mod = ''
        if tok >> 31:
            ext = self.take()
            if ext & 0x3f == 1:
                mod = {1: '-', 2: '|', 3: '-|'}.get((ext >> 6) & 0xff, '')
        if typ in (4, 5):  # immediates
            n = 4 if ncomp == 2 else 1
            vals = [self.take() for _ in range(n)]
            if typ == 5:
                return 'd(%s)' % ', '.join(hex(v) for v in vals)
            return 'l(%s)' % ', '.join(imm(v) for v in vals)
        idx = []
        for k in range(ndim):
            r = reps[k]
            if r in (0, 3):
                v = self.take()
                s = str(v)
            elif r in (1, 4):
                v = self.take() | (self.take() << 32)
                s = str(v)
            else:
                s = ''
            if r in (2, 3, 4):
                rel = self.operand()
                s = rel + (' + ' + s if s and s != '0' else '')
            idx.append(s)
        name = REG.get(typ, 'op%d' % typ)
        if not idx:
            body = name
        elif typ in (0, 1, 2, 6, 7, 30, 31, 3) and len(idx) == 1 and idx[0].isdigit():
            body = name + idx[0]
        elif typ == 3 and len(idx) == 2:
            body = 'x%s[%s]' % (idx[0], idx[1])
        else:
            body = name + ''.join('[%s]' % s for s in idx)
        comp = ''
        if ncomp == 2:
            if sel == 0:
                m = (tok >> 4) & 0xf
                comp = '.' + ''.join(XYZW[k] for k in range(4) if m >> k & 1) if m != 0xf else ''
            elif sel == 1:
                sw = [(tok >> (4 + 2 * k)) & 3 for k in range(4)]
                comp = '.' + ''.join(XYZW[k] for k in sw)
                if comp == '.xyzw':
                    comp = ''
            else:
                comp = '.' + XYZW[(tok >> 4) & 3]
        s = body + comp
        if mod == '-':
            s = '-' + s
        elif mod == '|':
            s = '|' + s + '|'
        elif mod == '-|':
            s = '-|' + s + '|'
        return s


def signature(b, off):
    n = struct.unpack_from('<I', b, off)[0]
    out = []
    for k in range(n):
        name_off, sidx, sv, ctype, reg, mask, rw = struct.unpack_from('<5I2B', b, off + 8 + 24 * k)
        e = b.index(b'\0', off + name_off)
        out.append((b[off + name_off:e].decode(), sidx, sv, ctype, reg, mask, rw))
    return out


def chunks(dxbc):
    n = struct.unpack_from('<I', dxbc, 28)[0]
    out = {}
    for o in struct.unpack_from('<%dI' % n, dxbc, 32):
        out[dxbc[o:o + 4].decode('latin1')] = (o + 8, struct.unpack_from('<I', dxbc, o + 4)[0])
    return out


def disasm(dxbc):
    lines = []
    ch = chunks(dxbc)
    for tag in ('ISGN', 'OSGN'):
        if tag in ch:
            for name, sidx, sv, ctype, reg, mask, rw in signature(dxbc, ch[tag][0]):
                lines.append('// %s %s%d reg %d mask %s used %s sv %d type %d' % (
                    tag, name, sidx, reg, ''.join(XYZW[k] for k in range(4) if mask >> k & 1),
                    ''.join(XYZW[k] for k in range(4) if rw >> k & 1), sv, ctype))
    tag = 'SHEX' if 'SHEX' in ch else 'SHDR'
    off, size = ch[tag]
    toks = struct.unpack_from('<%dI' % (size // 4), dxbc, off)
    ver, length = toks[0], toks[1]
    kind = {0: 'ps', 1: 'vs', 2: 'gs', 3: 'hs', 4: 'ds', 5: 'cs'}.get(ver >> 16, '?')
    lines.append('%s_%d_%d' % (kind, (ver >> 4) & 0xf, ver & 0xf))
    i = 2
    indent = 0
    while i < length:
        tok = toks[i]
        opc = tok & 0x7ff
        name = OPS[opc] if opc < len(OPS) else 'op%d' % opc
        if name == 'customdata':
            n = toks[i + 1]
            cls = tok >> 11
            if cls == 3:
                vals = toks[i + 2:i + n]
                lines.append('dcl_immediateConstantBuffer { %s }' % ', '.join(
                    '{%s}' % ', '.join(imm(v) for v in vals[k:k + 4]) for k in range(0, len(vals), 4)))
            else:
                lines.append('customdata class %d, %d dwords' % (cls, n))
            i += n
            continue
        n = (tok >> 24) & 0x7f
        body = toks[i:i + n]
        r = Reader(list(body))
        r.take()
        ext = tok >> 31
        extra = ''
        while ext:
            e = r.take()
            et = e & 0x3f
            if et == 1:
                o = [((e >> s) & 0xf) for s in (9, 13, 17)]
                o = [v - 16 if v > 7 else v for v in o]
                extra += '_aoffimmi(%d,%d,%d)' % tuple(o)
            elif et == 2:
                extra += '_indexable(%s)' % DIMS.get((e >> 6) & 0x1f, '?')
            elif et == 3:
                extra += '(%s)' % ','.join(RET.get((e >> (6 + 4 * k)) & 0xf, '?') for k in range(4))
            ext = e >> 31
        sat = '_sat' if (tok >> 13) & 1 and name not in DECL and not name.startswith('dcl') else ''
        if name in NO_TEST:
            name += '_nz' if (tok >> 18) & 1 else '_z'
        if name in ('endif', 'endloop', 'endswitch', 'else', 'case', 'default'):
            indent = max(0, indent - 1)
        pre = '  ' * indent
        if name == 'dcl_temps':
            lines.append(pre + 'dcl_temps %d' % r.take())
        elif name == 'dcl_indexableTemp':
            a, b_, c = r.take(), r.take(), r.take()
            lines.append(pre + 'dcl_indexableTemp x%d[%d], %d' % (a, b_, c))
        elif name == 'dcl_globalFlags':
            lines.append(pre + 'dcl_globalFlags 0x%x' % ((tok >> 11) & 0x1fff))
        elif name == 'dcl_thread_group':
            lines.append(pre + 'dcl_thread_group %d, %d, %d' % (r.take(), r.take(), r.take()))
        elif name == 'dcl_resource':
            o = r.operand()
            rt = r.take()
            lines.append(pre + 'dcl_resource_%s (%s) %s' % (
                DIMS.get((tok >> 11) & 0x1f, '?'), ','.join(RET.get((rt >> (4 * k)) & 0xf, '?') for k in range(4)), o))
        elif name == 'dcl_constantbuffer':
            lines.append(pre + 'dcl_constantbuffer %s, %s' % (r.operand(), 'dynamicIndexed' if (tok >> 11) & 1 else 'immediateIndexed'))
        elif name == 'dcl_sampler':
            lines.append(pre + 'dcl_sampler %s, %s' % (r.operand(), {0: 'mode_default', 1: 'mode_comparison', 2: 'mode_mono'}.get((tok >> 11) & 0xf, '?')))
        elif name in ('dcl_input_ps', 'dcl_input_ps_siv', 'dcl_input_ps_sgv'):
            o = r.operand()
            s = (', ' + SV.get(r.take(), '?')) if name != 'dcl_input_ps' else ''
            lines.append(pre + '%s %s %s%s' % (name, INTERP.get((tok >> 11) & 0xf, '?'), o, s))
        elif name in ('dcl_input_siv', 'dcl_input_sgv', 'dcl_output_siv', 'dcl_output_sgv'):
            o = r.operand()
            lines.append(pre + '%s %s, %s' % (name, o, SV.get(r.take(), '?')))
        elif name.startswith('dcl_'):
            ops = []
            while r.i < n:
                ops.append(r.operand() if name in ('dcl_input', 'dcl_output', 'dcl_uav_typed', 'dcl_uav_raw',
                                                  'dcl_resource_raw') and not ops else str(r.take()))
            lines.append(pre + name + ' ' + ', '.join(ops))
        else:
            ops = []
            if name == 'resinfo':
                name += {0: '', 1: '_rcpFloat', 2: '_uint'}.get((tok >> 11) & 3, '')
            if name == 'sync':
                ops = []
                r.i = n
            while r.i < n:
                ops.append(r.operand())
            lines.append(pre + name + sat + extra + (' ' + ', '.join(ops) if ops else ''))
        if name in ('if_nz', 'if_z', 'loop', 'else', 'switch', 'case', 'default'):
            indent += 1
        i += n if n else 1
    return '\n'.join(lines)


def split_blob(blob):
    """(binding records, dxbc) of a pack shader blob."""
    i = blob.find(b'DXBC')
    n = struct.unpack_from('<I', blob, 0)[0]
    recs = [struct.unpack_from('<BBHBBB', blob, i - 7 * (n - k)) for k in range(n)]
    return recs, blob[i:]


def main():
    blob = open(sys.argv[1], 'rb').read()
    recs, dxbc = split_blob(blob) if blob[:4] != b'DXBC' else ([], blob)
    if '--table' in sys.argv:
        for p, z, size, slot, samp, z2 in recs:
            print('// param %d size %d slot %d sampler %s' % (p, size, slot, 'none' if samp == 0xff else samp))
    print(disasm(dxbc))


if __name__ == '__main__':
    main()
