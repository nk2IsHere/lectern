import 'dart:typed_data';

import 'package:telltale/telltale.dart';

import 'dxbc_container.dart';
import 'dxbc_program.dart';
import 'glsl_prelude.dart';

/// A GLSL expression of [n] lanes and scalar type `f` (float), `u` (uint),
/// `i` (int) or `b` (bool).
class GExpr {
  const GExpr(this.code, this.type, this.n);
  final String code;
  final String type;
  final int n;
}

/// The GLSL vector type of [n] lanes of scalar type [t].
String glslType(String t, int n) {
  if (n == 1) {
    return const {'f': 'float', 'u': 'uint', 'i': 'int', 'b': 'bool'}[t]!;
  }
  return '${const {'f': '', 'u': 'u', 'i': 'i', 'b': 'b'}[t]}vec$n';
}

const _xyzw = 'xyzw';

/// The lanes set in a write mask, in order.
List<int> maskLanes(int mask) => [
  for (var k = 0; k < 4; k++)
    if (mask >> k & 1 != 0) k,
];

/// The state a translation shares across its instruction groups: the
/// program, the binding table, the declarations seen, the body being written
/// and the helpers and engine features it needs.
///
/// Registers are typeless in DXBC [SRC D3D11 functional specification]: every
/// temp, indexable temp, input and output lives here as `uvec4`, and each
/// instruction reads its operands through bit casts in the type it computes
/// in, so moves keep every bit as D3D requires.
abstract class GlslEmitter {
  GlslEmitter(this.program, this.bindings);
  final DxProgram program;
  final List<FxBinding> bindings;

  final body = StringBuffer();
  int indent = 1;
  GlslPrelude prelude = GlslPrelude();

  /// Register name stems: a vertex stage fused with a geometry stage writes
  /// its outputs where the geometry stage reads its inputs (glsl_geometry.dart).
  String inputPrefix = 'v', outputPrefix = 'o', mainName = 'shaderMain';

  /// Engine features the shader needs that Flutter GPU lacks today (the L0
  /// list); see [GlslShader.engineNeeds].
  final needs = <String>{};

  /// cb slot → rows declared.
  final cbRows = <int, int>{};
  final cbDynamic = <int>{};

  /// t# → (dimension, return type nibble).
  final textures = <int, (int, int)>{};

  /// t# or u# raw/structured buffers: slot → stride (0 for raw).
  final srvBuffers = <int, int>{};
  final uavBuffers = <int, int>{};

  /// u# typed → (dimension, return type nibble).
  final uavTyped = <int, (int, int)>{};

  /// g# shared memory → word count, stride (0 for raw).
  final tgsm = <int, (int, int)>{};
  final comparisonSamplers = <int>{};

  /// Texture registers used, and sampler registers used (true: a
  /// comparison sampler).
  final usedTextures = <int>{};
  final samplerObjects = <int, bool>{};

  void emit(String line) => body.writeln('${'  ' * indent}$line');

  FxBinding? bindingFor(int slot, {required bool constantBuffer}) {
    for (final b in bindings) {
      if (b.slot == slot && b.isConstantBuffer == constantBuffer) return b;
    }
    return null;
  }

  String parameterName(int slot, {required bool constantBuffer}) {
    final b = bindingFor(slot, constantBuffer: constantBuffer);
    if (b == null) return constantBuffer ? 'CB$slot' : 'T$slot';
    return b.parameter < s2Parameters.length
        ? s2Parameters[b.parameter].name
        : 'P${b.parameter}';
  }

  String cbInstance(int slot) => 'cb$slot';

  // --- literals -----------------------------------------------------------

  /// A float literal that reads back to exactly [bits], or a bit cast.
  static String floatLiteral(int bits) {
    final f = (ByteData(4)..setUint32(0, bits)).getFloat32(0);
    if (f.isNaN ||
        f.isInfinite ||
        (bits & 0x7f800000 == 0 && bits & 0x7fffff != 0)) {
      return 'uintBitsToFloat(0x${bits.toRadixString(16).padLeft(8, '0')}u)';
    }
    if (bits == 0x80000000) return '-0.0';
    for (var p = 1; p <= 9; p++) {
      final s = f.toStringAsPrecision(p);
      final back = (ByteData(4)..setFloat32(0, double.parse(s))).getUint32(0);
      if (back == bits) {
        return s.contains('.') || s.contains('e') ? s : '$s.0';
      }
    }
    return 'uintBitsToFloat(0x${bits.toRadixString(16).padLeft(8, '0')}u)';
  }

  static String literal(int bits, String t) => switch (t) {
    'f' => floatLiteral(bits),
    'u' => '0x${bits.toRadixString(16).padLeft(8, '0')}u',
    'i' => bits == 0x80000000 ? 'int(0x80000000u)' : '${bits.toSigned(32)}',
    _ => bits != 0 ? 'true' : 'false',
  };

  // --- reading operands ---------------------------------------------------

  /// The `uvec4` storage expression of a register operand, without swizzle.
  String regBase(DxOperand o) {
    String idx(int k) {
      final i = o.indices[k];
      if (i.rel == null) return '${i.imm}';
      final r = read(i.rel!, const [0], 'i').code;
      return i.imm == 0 ? r : '$r + ${i.imm}';
    }

    switch (o.type) {
      case DxReg.temp:
        return 'r${o.reg}';
      case DxReg.input:
        // A geometry stage's inputs are v[vertex][register]; only point
        // input (vertex 0) is fused (glsl_geometry.dart).
        if (o.indices.length > 1 &&
            (o.indices[0].imm != 0 || o.indices[0].rel != null)) {
          throw DxbcError('geometry input from vertex ${o.indices[0].imm}');
        }
        return '$inputPrefix${o.indices.length > 1 ? o.indices[1].imm : o.reg}';
      case DxReg.output:
        return '$outputPrefix${o.reg}';
      case DxReg.indexableTemp:
        return 'x${o.reg}[${idx(1)}]';
      case DxReg.constantBuffer:
        final slot = o.reg;
        if (o.indices[1].rel != null) cbDynamic.add(slot);
        return '${cbInstance(slot)}.data[${idx(1)}]';
      case DxReg.immediateConstantBuffer:
        return 'icb[${idx(0)}]';
      case DxReg.threadId:
        return 'uvec4(gl_GlobalInvocationID, 0u)';
      case DxReg.threadGroupId:
        return 'uvec4(gl_WorkGroupID, 0u)';
      case DxReg.threadIdInGroup:
        return 'uvec4(gl_LocalInvocationID, 0u)';
      case DxReg.threadIdInGroupFlattened:
        return 'uvec4(gl_LocalInvocationIndex)';
      case DxReg.inputPrimitiveId:
        return 'uvec4(uint(gl_PrimitiveID))';
      case DxReg.inputCoverageMask:
        return 'uvec4(uint(gl_SampleMaskIn[0]))';
    }
    throw DxbcError('cannot read operand type ${o.type}');
  }

  /// Operand [o] for destination [lanes], as type [t], modifiers applied.
  GExpr read(DxOperand o, List<int> lanes, String t) {
    final n = lanes.length;
    String code;
    if (o.isImm) {
      final vals = [
        for (final l in lanes) o.imm.length == 1 ? o.imm[0] : o.imm[l],
      ];
      final items = [for (final v in vals) literal(v, t)];
      code = n == 1 ? items[0] : '${glslType(t, n)}(${items.join(', ')})';
    } else {
      final comps = [for (final l in lanes) _xyzw[o.swizzle[l]]].join();
      code = convert('${regBase(o)}.$comps', 'u', t, n);
    }
    if (o.abs) code = 'abs($code)';
    if (o.neg) {
      code = t == 'u'
          ? '${glslType('u', n)}(-${glslType('i', n)}($code))'
          : '(-$code)';
    }
    return GExpr(code, t, n);
  }

  /// One lane of [o] as type [t].
  String lane(DxOperand o, int l, String t) => read(o, [l], t).code;

  /// Converts [code] of [n] lanes from scalar type [from] to [to], keeping
  /// bits between float and integers.
  static String convert(String code, String from, String to, int n) {
    if (from == to) return code;
    final ty = glslType(to, n);
    return switch ((from, to)) {
      ('u', 'f') => 'uintBitsToFloat($code)',
      ('i', 'f') => 'intBitsToFloat($code)',
      ('f', 'u') => 'floatBitsToUint($code)',
      ('f', 'i') => 'floatBitsToInt($code)',
      ('b', 'u') =>
        n == 1
            ? '($code ? 0xffffffffu : 0u)'
            : 'mix($ty(0u), $ty(0xffffffffu), $code)',
      _ => '$ty($code)',
    };
  }

  // --- writing ------------------------------------------------------------

  /// Writes [e] (lanes in mask order) to destination [d], converting to the
  /// destination's storage; [sat] clamps a float result to [0, 1] with NaN
  /// to 0, as D3D's `_sat` and DXVK's NClamp do.
  void write(DxOperand d, GExpr e, {bool sat = false}) {
    var x = e;
    if (sat) {
      final c = x.type == 'f' ? x.code : convert(x.code, x.type, 'f', x.n);
      x = GExpr(prelude.call('dxSat', x.n, [c]), 'f', x.n);
    }
    switch (d.type) {
      case DxReg.nullReg:
        return;
      case DxReg.outputDepth || DxReg.outputDepthGe || DxReg.outputDepthLe:
        emit('gl_FragDepth = ${convert(x.code, x.type, 'f', 1)};');
        return;
      case DxReg.outputCoverageMask:
        emit('gl_SampleMask[0] = ${convert(x.code, x.type, 'i', 1)};');
        needs.add('sample mask output');
        return;
    }
    final lanes = maskLanes(d.mask);
    final comps = [for (final l in lanes) _xyzw[l]].join();
    var code = convert(x.code, x.type, 'u', x.n);
    if (x.n == 1 && lanes.length > 1) {
      code = '${glslType('u', lanes.length)}($code)';
    }
    emit('${regBase(d)}.$comps = $code;');
  }

  /// The lanes a destination writes.
  List<int> lanesOf(DxOperand d) => d.type == DxReg.nullReg
      ? const []
      : d.components == 1
      ? const [0]
      : maskLanes(d.mask);

  DxComponentType inputType(int reg) {
    for (final e in program.container.inputs) {
      if (e.register == reg && e.systemValue == 0) return e.componentType;
    }
    return DxComponentType.float;
  }
}
