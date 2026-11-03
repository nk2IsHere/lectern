import 'dxbc_container.dart';
import 'dxbc_opcodes.dart';
import 'dxbc_program.dart';
import 'glsl_context.dart';

/// Coordinates per dimension: (sample coordinates, integer-load coordinates
/// before the mip level, gradient and offset lanes).
const _coords = {
  DxDim.buffer: (1, 1, 0),
  DxDim.tex1d: (1, 1, 1),
  DxDim.tex2d: (2, 2, 2),
  DxDim.tex2dms: (2, 2, 2),
  DxDim.tex3d: (3, 3, 3),
  DxDim.cube: (3, 3, 3),
  DxDim.tex1dArray: (2, 2, 1),
  DxDim.tex2dArray: (3, 3, 2),
  DxDim.tex2dmsArray: (3, 3, 2),
  DxDim.cubeArray: (4, 4, 3),
};

const _samplerTypes = {
  DxDim.buffer: 'samplerBuffer',
  DxDim.tex1d: 'sampler1D',
  DxDim.tex2d: 'sampler2D',
  DxDim.tex2dms: 'sampler2DMS',
  DxDim.tex3d: 'sampler3D',
  DxDim.cube: 'samplerCube',
  DxDim.tex1dArray: 'sampler1DArray',
  DxDim.tex2dArray: 'sampler2DArray',
  DxDim.tex2dmsArray: 'sampler2DMSArray',
  DxDim.cubeArray: 'samplerCubeArray',
};

const _imageTypes = {
  DxDim.buffer: 'imageBuffer',
  DxDim.tex1d: 'image1D',
  DxDim.tex2d: 'image2D',
  DxDim.tex3d: 'image3D',
  DxDim.tex1dArray: 'image1DArray',
  DxDim.tex2dArray: 'image2DArray',
};

/// Engine features by texture dimension, for the L0 list.
const _dimNeeds = {
  DxDim.buffer: 'buffer textures (samplerBuffer)',
  DxDim.tex1d: '1D textures',
  DxDim.tex2dms: 'multisampled texture reads (sampler2DMS)',
  DxDim.tex3d: '3D textures (sampler3D)',
  DxDim.tex1dArray: '1D array textures',
  DxDim.tex2dArray: '2D array textures (sampler2DArray)',
  DxDim.tex2dmsArray: 'multisampled array textures',
  DxDim.cubeArray: 'cube array textures',
};

/// Texture sampling and loads, raw and structured buffers, typed UAVs,
/// shared memory, atomics and barriers.
mixin GlslMemory on GlslEmitter {
  /// The scalar type a resource's texels come back in.
  String _texelType(int ret) => switch (ret & 0xf) {
    3 => 'i',
    4 => 'u',
    _ => 'f',
  };

  /// Texture [t] as GLSL sees it for an instruction: with sampler register
  /// [s], a combined-sampler constructor over the separate texture and
  /// sampler objects (`sampler2D(tex, s3)`), as D3D binds them apart and
  /// Metal allows no more sampler states than D3D's sixteen; with s < 0 (a
  /// load or a query), the texture itself (GL_EXT_samplerless_texture_functions).
  String sampler(int t, int s, {bool shadow = false}) {
    final tex = textureName(t);
    if (s < 0) return tex;
    final cmp = shadow || comparisonSamplers.contains(s);
    samplerObjects[s] = (samplerObjects[s] ?? false) || cmp;
    final (dim, ret) = textures[t] ?? (DxDim.tex2d, 5);
    final base = _samplerTypes[dim] ?? 'sampler2D';
    final ty = _texelType(ret);
    final ctor = shadow ? '${base}Shadow' : '${ty == 'f' ? '' : ty}$base';
    return '$ctor($tex, s$s)';
  }

  /// The texture object of register [t], named by its parameter.
  String textureName(int t) {
    usedTextures.add(t);
    return parameterName(t, constantBuffer: false);
  }

  /// The GLSL declaration type of texture [t] (`texture2DArray`, …).
  String textureType(int t) {
    final (dim, ret) = textures[t] ?? (DxDim.tex2d, 5);
    final base = (_samplerTypes[dim] ?? 'sampler2D').replaceFirst(
      'sampler',
      'texture',
    );
    final ty = _texelType(ret);
    if (ty != 'f') needs.add('integer textures');
    return '${ty == 'f' ? '' : ty}$base';
  }

  bool memory(DxInstruction ins) {
    switch (ins.op) {
      case DxOp.sample || DxOp.sampleB || DxOp.sampleL || DxOp.sampleD:
        _sample(ins);
      case DxOp.sampleC || DxOp.sampleCLz:
        _sampleCompare(ins);
      case DxOp.gather4 || DxOp.gather4C || DxOp.gather4Po || DxOp.gather4PoC:
        _gather(ins);
      case DxOp.ld || DxOp.ldMs:
        _load(ins);
      case DxOp.resinfo:
        _resinfo(ins);
      case DxOp.lod:
        _lod(ins);
      case DxOp.bufinfo:
        _bufinfo(ins);
      case DxOp.sampleInfo:
        final [d, res] = ins.operands;
        _texResult(
          d,
          res,
          'uvec4(uint(textureSamples(${sampler(res.reg, -1)})))',
          'u',
        );
      case DxOp.ldRaw || DxOp.ldStructured:
        _loadBuffer(ins);
      case DxOp.storeRaw || DxOp.storeStructured:
        _storeBuffer(ins);
      case DxOp.ldUavTyped:
        final [d, c, u] = ins.operands;
        final (dim, ret) = uavTyped[u.reg]!;
        _texResult(
          d,
          u,
          'imageLoad(u${u.reg}, ${_icoord(c, dim)})',
          _texelType(ret),
        );
      case DxOp.storeUavTyped:
        final [u, c, v] = ins.operands;
        final (dim, ret) = uavTyped[u.reg]!;
        emit(
          'imageStore(u${u.reg}, ${_icoord(c, dim)}, ${read(v, const [0, 1, 2, 3], _texelType(ret)).code});',
        );
      case DxOp.sync:
        _sync(ins.control);
      case >= DxOp.atomicAnd && <= DxOp.immAtomicUmin:
        _atomic(ins);
      default:
        return false;
    }
    return true;
  }

  /// Writes a texel (a `vec4` of type [t]) through the resource operand's
  /// swizzle to [d]'s lanes.
  void _texResult(DxOperand d, DxOperand res, String texel, String t) {
    final lanes = lanesOf(d);
    if (lanes.isEmpty) return;
    final comps = [for (final l in lanes) 'xyzw'[res.swizzle[l]]].join();
    write(d, GExpr('($texel).$comps', t, lanes.length));
  }

  String _fcoord(DxOperand c, int n) =>
      read(c, List.generate(n, (k) => k), 'f').code;

  String _icoord(DxOperand c, int dim) {
    final n = _coords[dim]!.$2;
    return read(c, List.generate(n, (k) => k), 'i').code;
  }

  String _offset(DxInstruction ins, int n) => n == 1
      ? '${ins.offsets[0]}'
      : 'ivec$n(${ins.offsets.take(n).join(', ')})';

  void _sample(DxInstruction ins) {
    final o = ins.operands;
    final (d, c, res, smp) = (o[0], o[1], o[2], o[3]);
    final (dim, ret) = textures[res.reg]!;
    final (n, _, g) = _coords[dim]!;
    final s = sampler(res.reg, smp.reg);
    final coord = _fcoord(c, n);
    final off = ins.hasOffsets ? _offset(ins, g) : null;
    final String call;
    switch (ins.op) {
      case DxOp.sample:
        call = off == null
            ? 'texture($s, $coord)'
            : 'textureOffset($s, $coord, $off)';
      case DxOp.sampleB:
        final bias = lane(o[4], 0, 'f');
        call = off == null
            ? 'texture($s, $coord, $bias)'
            : 'textureOffset($s, $coord, $off, $bias)';
      case DxOp.sampleL:
        final lod = lane(o[4], 0, 'f');
        call = off == null
            ? 'textureLod($s, $coord, $lod)'
            : 'textureLodOffset($s, $coord, $lod, $off)';
      default:
        final dx = _fcoord(o[4], g), dy = _fcoord(o[5], g);
        call = off == null
            ? 'textureGrad($s, $coord, $dx, $dy)'
            : 'textureGradOffset($s, $coord, $dx, $dy, $off)';
    }
    _texResult(d, res, call, _texelType(ret));
  }

  /// `sample_c` and `sample_c_lz`: a comparison sampler's result in every
  /// lane. Level zero is a zero gradient where GLSL has no `textureLod` for
  /// the sampler type.
  void _sampleCompare(DxInstruction ins) {
    final [d, c, res, smp, ref] = ins.operands;
    final (dim, _) = textures[res.reg]!;
    final (n, _, g) = _coords[dim]!;
    final s = sampler(res.reg, smp.reg, shadow: true);
    needs.add('comparison samplers');
    final r = lane(ref, 0, 'f');
    final cube4 = dim == DxDim.cubeArray;
    final coord = cube4 ? _fcoord(c, n) : 'vec${n + 1}(${_fcoord(c, n)}, $r)';
    final extra = cube4 ? ', $r' : '';
    final off = ins.hasOffsets ? _offset(ins, g) : null;
    String call;
    if (ins.op == DxOp.sampleC) {
      call = off == null
          ? 'texture($s, $coord$extra)'
          : 'textureOffset($s, $coord, $off)';
    } else if (dim == DxDim.tex2d || dim == DxDim.tex1d) {
      call = off == null
          ? 'textureLod($s, $coord, 0.0)'
          : 'textureLodOffset($s, $coord, 0.0, $off)';
    } else {
      final z = g == 1 ? '0.0' : 'vec$g(0.0)';
      call = off == null
          ? 'textureGrad($s, $coord, $z, $z)'
          : 'textureGradOffset($s, $coord, $z, $z, $off)';
    }
    _texResult(d, res, 'vec4($call)', 'f');
  }

  void _gather(DxInstruction ins) {
    final o = ins.operands;
    final po = ins.op == DxOp.gather4Po || ins.op == DxOp.gather4PoC;
    final cmp = ins.op == DxOp.gather4C || ins.op == DxOp.gather4PoC;
    final d = o[0], c = o[1];
    final res = o[po ? 3 : 2], smp = o[po ? 4 : 3];
    final (dim, ret) = textures[res.reg]!;
    final (n, _, _) = _coords[dim]!;
    final s = sampler(res.reg, smp.reg, shadow: cmp);
    final coord = _fcoord(c, n);
    final last = cmp ? lane(o[po ? 5 : 4], 0, 'f') : '${smp.component}';
    final String? off = po
        ? read(o[2], const [0, 1], 'i').code
        : ins.hasOffsets
        ? _offset(ins, 2)
        : null;
    if (cmp) needs.add('comparison samplers');
    final call = off == null
        ? 'textureGather($s, $coord, $last)'
        : 'textureGatherOffset($s, $coord, $off, $last)';
    _texResult(d, res, call, cmp ? 'f' : _texelType(ret));
  }

  /// `ld`/`ld2dms`: an integer fetch; the mip level is the coordinate lane
  /// after the address (D3D11 22.4.6).
  void _load(DxInstruction ins) {
    final o = ins.operands;
    final (d, c, res) = (o[0], o[1], o[2]);
    final (dim, ret) = textures[res.reg]!;
    final s = sampler(res.reg, -1);
    final n = _coords[dim]!.$2;
    final coord = _icoord(c, dim);
    final String call;
    if (dim == DxDim.buffer) {
      call = 'texelFetch($s, $coord)';
    } else if (ins.op == DxOp.ldMs ||
        dim == DxDim.tex2dms ||
        dim == DxDim.tex2dmsArray) {
      final sample = ins.op == DxOp.ldMs ? lane(o[3], 0, 'i') : '0';
      call = ins.hasOffsets
          ? 'texelFetchOffset($s, $coord, $sample, ${_offset(ins, 2)})'
          : 'texelFetch($s, $coord, $sample)';
    } else {
      final mip = lane(c, n, 'i');
      call = ins.hasOffsets
          ? 'texelFetchOffset($s, $coord, $mip, ${_offset(ins, _coords[dim]!.$3)})'
          : 'texelFetch($s, $coord, $mip)';
    }
    _texResult(d, res, call, _texelType(ret));
  }

  /// `resinfo`: width, height, depth or array size, mip count; sizes are 0
  /// past the last mip (DXVK selects on the level count); return type float,
  /// reciprocal float or uint.
  void _resinfo(DxInstruction ins) {
    final [d, lodOp, res] = ins.operands;
    final (dim, _) = textures[res.reg]!;
    final s = sampler(res.reg, -1);
    final lod = lane(lodOp, 0, 'u');
    final ms = dim == DxDim.tex2dms || dim == DxDim.tex2dmsArray;
    final dims = switch (dim) {
      DxDim.tex1d => 1,
      DxDim.tex2d || DxDim.tex1dArray || DxDim.cube || DxDim.tex2dms => 2,
      _ => 3,
    };
    final levels = ms ? '1u' : 'uint(textureQueryLevels($s))';
    final size = ms
        ? 'textureSize($s)'
        : 'textureSize($s, int(min($lod, $levels - 1u)))';
    final sz = dims == 1
        ? 'uvec3(uint($size), 0u, 0u)'
        : 'uvec3(uvec$dims($size)${dims == 2 ? ', 0u' : ''})';
    final mode = ins.control & 3;
    emit('{');
    indent++;
    emit('uint tl = $levels;');
    emit('uvec3 tz = ($lod < tl) ? $sz : uvec3(0u);');
    final m = ['true', '${dims > 1}', '${dims > 2}'].join(', ');
    final texel = switch (mode) {
      2 => 'uvec4(tz, tl)',
      1 => 'vec4(mix(vec3(0.0), vec3(1.0) / vec3(tz), bvec3($m)), float(tl))',
      _ => 'vec4(vec3(tz), float(tl))',
    };
    _texResult(d, res, texel, mode == 2 ? 'u' : 'f');
    indent--;
    emit('}');
  }

  void _lod(DxInstruction ins) {
    final [d, c, res, smp] = ins.operands;
    final (dim, _) = textures[res.reg]!;
    final g = _coords[dim]!.$3;
    final s = sampler(res.reg, smp.reg);
    _texResult(
      d,
      res,
      'vec4(textureQueryLod($s, ${_fcoord(c, g)}), 0.0, 0.0)',
      'f',
    );
  }

  void _bufinfo(DxInstruction ins) {
    final [d, res] = ins.operands;
    final String count;
    if (res.type == DxReg.uav && uavBuffers.containsKey(res.reg)) {
      final st = uavBuffers[res.reg]!;
      count = st == 0
          ? 'uint(u${res.reg}.d.length()) * 4u'
          : 'uint(u${res.reg}.d.length()) * 4u / ${st}u';
    } else if (res.type == DxReg.resource && srvBuffers.containsKey(res.reg)) {
      final st = srvBuffers[res.reg]!;
      count = st == 0
          ? 'uint(t${res.reg}_buf.d.length()) * 4u'
          : 'uint(t${res.reg}_buf.d.length()) * 4u / ${st}u';
    } else if (res.type == DxReg.uav) {
      count = 'uint(imageSize(u${res.reg}))';
    } else {
      count = 'uint(textureSize(${sampler(res.reg, -1)}))';
    }
    _texResult(d, res, 'uvec4($count)', 'u');
  }

  /// The word array behind a raw/structured operand (SRV, UAV or shared).
  (String, int) _words(DxOperand r) => switch (r.type) {
    DxReg.uav => ('u${r.reg}.d', uavBuffers[r.reg]!),
    DxReg.tgsm => ('g${r.reg}', tgsm[r.reg]!.$2),
    _ => ('t${r.reg}_buf.d', srvBuffers[r.reg]!),
  };

  /// The first word's index: a raw byte address, or element × stride plus a
  /// byte offset for structured buffers.
  String _address(DxOperand a, DxOperand? offset, int stride) {
    if (offset == null) return '(${lane(a, 0, 'u')} >> 2u)';
    return '((${lane(a, 0, 'u')} * ${stride}u + ${lane(offset, 0, 'u')}) >> 2u)';
  }

  void _loadBuffer(DxInstruction ins) {
    final o = ins.operands;
    final structured = ins.op == DxOp.ldStructured;
    final d = o[0], res = o[structured ? 3 : 2];
    final (arr, stride) = _words(res);
    final lanes = lanesOf(d);
    if (lanes.isEmpty) return;
    emit('{');
    indent++;
    emit('uint ta = ${_address(o[1], structured ? o[2] : null, stride)};');
    final items = [for (final l in lanes) '$arr[ta + ${res.swizzle[l]}u]'];
    final n = lanes.length;
    write(d, GExpr(n == 1 ? items[0] : 'uvec$n(${items.join(', ')})', 'u', n));
    indent--;
    emit('}');
  }

  void _storeBuffer(DxInstruction ins) {
    final o = ins.operands;
    final structured = ins.op == DxOp.storeStructured;
    final d = o[0], v = o[structured ? 3 : 2];
    final (arr, stride) = _words(d);
    emit('{');
    indent++;
    emit('uint ta = ${_address(o[1], structured ? o[2] : null, stride)};');
    final lanes = maskLanes(d.mask);
    emit('${glslType('u', lanes.length)} tv = ${read(v, lanes, 'u').code};');
    for (var k = 0; k < lanes.length; k++) {
      emit(
        '$arr[ta + ${lanes[k]}u] = tv${lanes.length == 1 ? '' : '.${'xyzw'[k]}'};',
      );
    }
    indent--;
    emit('}');
  }

  /// `sync`: memory barriers for the named memories, then the group
  /// barrier when threads synchronise (GroupMemoryBarrierWithGroupSync).
  void _sync(int flags) {
    if (flags & 2 != 0) emit('memoryBarrierShared();');
    if (flags & 4 != 0) emit('groupMemoryBarrier();');
    if (flags & 8 != 0) emit('memoryBarrier();');
    if (flags & 1 != 0) emit('barrier();');
  }

  void _atomic(DxInstruction ins) {
    final o = ins.operands;
    final imm = ins.op >= DxOp.immAtomicAlloc;
    if (ins.op == DxOp.immAtomicAlloc || ins.op == DxOp.immAtomicConsume) {
      throw DxbcError('append/consume counters are not supported');
    }
    final ret = imm ? o[0] : null;
    final dst = o[imm ? 1 : 0], addr = o[imm ? 2 : 1];
    final rest = o.sublist(imm ? 3 : 2);
    final name = switch (ins.op) {
      DxOp.atomicAnd || DxOp.immAtomicAnd => 'And',
      DxOp.atomicOr || DxOp.immAtomicOr => 'Or',
      DxOp.atomicXor || DxOp.immAtomicXor => 'Xor',
      DxOp.atomicIadd || DxOp.immAtomicIadd => 'Add',
      DxOp.atomicUmax || DxOp.immAtomicUmax => 'Max',
      DxOp.atomicUmin || DxOp.immAtomicUmin => 'Min',
      DxOp.immAtomicExch => 'Exchange',
      DxOp.atomicCmpStore || DxOp.immAtomicCmpExch => 'CompSwap',
      _ => throw DxbcError('signed atomics on word buffers are not supported'),
    };
    final vals = [for (final v in rest) lane(v, 0, 'u')];
    String call;
    if (dst.type == DxReg.uav && uavTyped.containsKey(dst.reg)) {
      call =
          'imageAtomic$name(u${dst.reg}, ${_icoord(addr, uavTyped[dst.reg]!.$1)}, ${vals.join(', ')})';
    } else {
      final (arr, stride) = _words(dst);
      final a = stride == 0
          ? '(${lane(addr, 0, 'u')} >> 2u)'
          : '((${lane(addr, 0, 'u')} * ${stride}u + ${lane(addr, 1, 'u')}) >> 2u)';
      call = 'atomic$name($arr[$a], ${vals.join(', ')})';
    }
    if (ret != null && ret.type != DxReg.nullReg) {
      write(ret, GExpr(call, 'u', 1));
    } else {
      emit('$call;');
    }
  }

  /// Records the L0 feature a texture dimension needs.
  void noteDim(int dim) {
    final n = _dimNeeds[dim];
    if (n != null) needs.add(n);
  }

  String imageType(int dim, int ret) {
    final base = _imageTypes[dim];
    if (base == null) throw DxbcError('typed UAV of dimension $dim');
    final t = _texelType(ret);
    return '${t == 'f' ? '' : t}$base';
  }
}
