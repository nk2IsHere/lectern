import 'dart:typed_data';

import 'dxbc_container.dart';
import 'dxbc_opcodes.dart';

/// The program types of a version token's high 16 bits.
enum DxStage { pixel, vertex, geometry, hull, domain, compute }

/// Operand types [SRC d3d11TokenizedProgramFormat.hpp] (D3D10_SB_OPERAND_TYPE).
abstract final class DxReg {
  static const temp = 0, input = 1, output = 2, indexableTemp = 3;
  static const imm32 = 4, imm64 = 5, sampler = 6, resource = 7;
  static const constantBuffer = 8, immediateConstantBuffer = 9, label = 10;
  static const inputPrimitiveId = 11, outputDepth = 12, nullReg = 13;
  static const outputCoverageMask = 15, stream = 16;
  static const uav = 30, tgsm = 31, threadId = 32, threadGroupId = 33;
  static const threadIdInGroup = 34, inputCoverageMask = 35;
  static const threadIdInGroupFlattened = 36, gsInstanceId = 37;
  static const outputDepthGe = 38, outputDepthLe = 39;
}

/// Resource dimensions (D3D10_SB_RESOURCE_DIMENSION).
abstract final class DxDim {
  static const unknown = 0, buffer = 1, tex1d = 2, tex2d = 3, tex2dms = 4;
  static const tex3d = 5, cube = 6, tex1dArray = 7, tex2dArray = 8;
  static const tex2dmsArray = 9, cubeArray = 10, rawBuffer = 11;
  static const structuredBuffer = 12;
}

/// One index of an operand: an immediate, a relative operand, or both.
class DxIndex {
  const DxIndex(this.imm, [this.rel]);
  final int imm;
  final DxOperand? rel;
}

/// One decoded operand.
class DxOperand {
  DxOperand({
    required this.type,
    required this.components,
    required this.swizzle,
    required this.mask,
    this.indices = const [],
    this.neg = false,
    this.abs = false,
    this.imm = const [],
  });
  final int type;

  /// 0, 1 or 4 components.
  final int components;

  /// Per lane the source component (selection and swizzle modes; select-1
  /// repeats one component).
  final List<int> swizzle;

  /// The write mask (mask mode; 0xf otherwise).
  final int mask;
  final List<DxIndex> indices;
  final bool neg, abs;

  /// Immediate values (1 or 4 words; 64-bit immediates keep both halves).
  final List<int> imm;

  bool get isImm => type == DxReg.imm32 || type == DxReg.imm64;
  int get reg => indices.isEmpty ? 0 : indices[0].imm;

  /// The single component a select-1 operand names.
  int get component => swizzle[0];
}

/// One instruction or declaration.
class DxInstruction {
  DxInstruction(this.op, this.token, this.operands, this.extra);
  final int op;

  /// The opcode token, for its control bits.
  final int token;
  final List<DxOperand> operands;

  /// Declaration payload words that are not operands.
  final List<int> extra;

  /// Sample offsets from an extended opcode token (u, v, w).
  List<int> offsets = const [0, 0, 0];
  int resourceDim = 0;
  int structureStride = 0;
  int returnType = 0;

  bool get saturate => token >> 13 & 1 != 0;
  bool get testNonZero => token >> 18 & 1 != 0;
  bool get hasOffsets => offsets.any((o) => o != 0);

  /// Bits 11+ of the opcode token: declaration and control fields.
  int get control => token >> 11 & 0x1fff;
}

/// A decoded shader: its stage, declarations and instructions in order.
class DxProgram {
  DxProgram(
    this.stage,
    this.major,
    this.minor,
    this.instructions,
    this.container,
  );
  final DxStage stage;
  final int major, minor;
  final List<DxInstruction> instructions;
  final DxbcContainer container;

  /// The immediate constant buffer, when the shader declares one.
  List<int> immediateConstants = const [];

  static DxProgram decode(Uint8List dxbc) {
    final c = DxbcContainer.parse(dxbc);
    final t = c.tokens;
    final version = t[0];
    final stage = DxStage.values[version >> 16];
    final length = t[1];
    final out = <DxInstruction>[];
    var icb = const <int>[];
    var i = 2;
    while (i < length) {
      final tok = t[i];
      final op = tok & 0x7ff;
      if (op == DxOp.customdata) {
        final n = t[i + 1];
        // Class 3 is the immediate constant buffer.
        if (tok >> 11 == 3) icb = List.of(t.sublist(i + 2, i + n));
        i += n;
        continue;
      }
      final n = tok >> 24 & 0x7f;
      if (n == 0) throw DxbcError('zero-length instruction at token $i');
      out.add(_Decoder(t, i, i + n).instruction());
      i += n;
    }
    return DxProgram(stage, version >> 4 & 0xf, version & 0xf, out, c)
      ..immediateConstants = icb;
  }
}

/// Declarations whose payload after the operand(s) is plain words.
const _declWords = {
  DxOp.dclTemps: 1,
  DxOp.dclIndexableTemp: 3,
  DxOp.dclThreadGroup: 3,
  DxOp.dclGlobalFlags: 0,
};

class _Decoder {
  _Decoder(this.t, this.i, this.end);
  final Uint32List t;
  int i;
  final int end;

  int take() {
    if (i >= end) throw DxbcError('instruction runs past its length');
    return t[i++];
  }

  DxInstruction instruction() {
    final tok = take();
    final op = tok & 0x7ff;
    var ext = tok >> 31 != 0;
    var offsets = const [0, 0, 0];
    var dim = 0, stride = 0, ret = 0;
    while (ext) {
      final e = take();
      switch (e & 0x3f) {
        case 1:
          offsets = [
            for (final s in [9, 13, 17]) (e >> s & 0xf).toSigned(4),
          ];
        case 2:
          dim = e >> 6 & 0x1f;
          stride = e >> 11 & 0xfff;
        case 3:
          ret = e >> 6 & 0xffff;
      }
      ext = e >> 31 != 0;
    }
    final operands = <DxOperand>[];
    final extra = <int>[];
    final words = _declWords[op];
    if (words != null) {
      for (var k = 0; k < words; k++) {
        extra.add(take());
      }
    } else if (op == DxOp.dclResource || op == DxOp.dclUavTyped) {
      operands.add(operand());
      extra.add(take()); // return types, 4 bits a component
    } else if (op == DxOp.dclInputSgv ||
        op == DxOp.dclInputSiv ||
        op == DxOp.dclInputPsSgv ||
        op == DxOp.dclInputPsSiv ||
        op == DxOp.dclOutputSgv ||
        op == DxOp.dclOutputSiv) {
      operands.add(operand());
      extra.add(take()); // system value name
    } else if (op == DxOp.dclResourceStructured ||
        op == DxOp.dclUavStructured ||
        op == DxOp.dclTgsmRaw) {
      operands.add(operand());
      extra.add(take()); // stride or byte count
    } else if (op == DxOp.dclTgsmStructured) {
      operands.add(operand());
      extra
        ..add(take())
        ..add(take()); // stride, count
    } else if (op == DxOp.dclIndexRange) {
      operands.add(operand());
      extra.add(take());
    } else if (op == DxOp.dclMaxout ||
        op == DxOp.dclInputprimitive ||
        op == DxOp.dclOutputtopology) {
      while (i < end) {
        extra.add(take());
      }
    } else if (op == DxOp.sync) {
      // Flags only, in the opcode token.
    } else {
      while (i < end) {
        operands.add(operand());
      }
    }
    return DxInstruction(op, tok, operands, extra)
      ..offsets = offsets
      ..resourceDim = dim
      ..structureStride = stride
      ..returnType = ret;
  }

  /// An operand token and what follows it [SRC d3d11TokenizedProgramFormat.hpp]:
  /// bits 0–1 component count, 2–3 selection mode, 4–11 mask/swizzle/select,
  /// 12–19 type, 20–21 index dimension, 22–30 index representations, 31 an
  /// extended token (modifiers).
  DxOperand operand() {
    final tok = take();
    final ncomp = tok & 3;
    final sel = tok >> 2 & 3;
    final type = tok >> 12 & 0xff;
    final ndim = tok >> 20 & 3;
    var neg = false, abs = false;
    if (tok >> 31 != 0) {
      final e = take();
      if (e & 0x3f == 1) {
        final m = e >> 6 & 0xff;
        neg = m & 1 != 0;
        abs = m & 2 != 0;
      }
    }
    final components = const [0, 1, 4, 4][ncomp];
    var swizzle = const [0, 1, 2, 3];
    var mask = 0xf;
    if (ncomp == 2) {
      if (sel == 0) {
        mask = tok >> 4 & 0xf;
      } else if (sel == 1) {
        swizzle = [for (var k = 0; k < 4; k++) tok >> (4 + 2 * k) & 3];
      } else {
        final c = tok >> 4 & 3;
        swizzle = [c, c, c, c];
      }
    } else if (ncomp == 1) {
      swizzle = const [0, 0, 0, 0];
      mask = 1;
    }
    if (type == DxReg.imm32 || type == DxReg.imm64) {
      final n = (ncomp == 2 ? 4 : 1) * (type == DxReg.imm64 ? 2 : 1);
      return DxOperand(
        type: type,
        components: components,
        swizzle: swizzle,
        mask: mask,
        imm: [for (var k = 0; k < n; k++) take()],
      );
    }
    final indices = <DxIndex>[];
    for (var k = 0; k < ndim; k++) {
      final rep = tok >> (22 + 3 * k) & 7;
      var v = 0;
      if (rep == 0 || rep == 3) v = take();
      if (rep == 1 || rep == 4) {
        v = take();
        take(); // high half; indices never exceed 32 bits
      }
      final rel = rep >= 2 ? operand() : null;
      indices.add(DxIndex(v, rel));
    }
    return DxOperand(
      type: type,
      components: components,
      swizzle: swizzle,
      mask: mask,
      indices: indices,
      neg: neg,
      abs: abs,
    );
  }
}
